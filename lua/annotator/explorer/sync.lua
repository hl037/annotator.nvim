local explorer = require("annotator.explorer")
local store = require("annotator.store")
local model = require("annotator.model")

local M = {}

local hl_ns = vim.api.nvim_create_namespace("annotator_explorer_highlight")
local augroup_name = "AnnotatorExplorerSync"

---@param block ExplorerBlock|nil
local function highlight_block(block)
  if not explorer.state.bufnr or not vim.api.nvim_buf_is_valid(explorer.state.bufnr) then return end
  vim.api.nvim_buf_clear_namespace(explorer.state.bufnr, hl_ns, 0, -1)
  if not block then return end
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_buf_set_extmark(explorer.state.bufnr, hl_ns, bounds.header_line, 0, {
    end_row = bounds.sep_line,
    hl_group = "Visual",
    hl_eol = true,
  })
end

---@param block ExplorerBlock|nil
local function scroll_explorer_to(block)
  if not explorer.is_open() or not block then return end
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.header_line + 1, 0 })
end

---@param annotation_bufnr integer
---@param cursor_line integer 1-indexed
---@return Annotation|nil
local function find_annotation_at(annotation_bufnr, cursor_line)
  local relpath = model.relpath(annotation_bufnr)
  for _, a in ipairs(store.global:for_file(relpath)) do
    -- an orphan's `.zone` is its last-known position, frozen at whatever
    -- it was when relocation failed — not a live position, so matching
    -- the cursor against it would misleadingly "find" it wherever it used
    -- to be, even if that code has since changed entirely
    if a.state ~= "orphan" and a.zone.start_line <= cursor_line and cursor_line <= a.zone.end_line then
      return a
    end
  end
  return nil
end

---@param bufnr integer
function M.on_main_cursor_moved(bufnr)
  if explorer.state.suppress then return end
  if not explorer.is_open() then return end
  if bufnr ~= explorer.state.target_bufnr then return end

  local cursor_line = vim.api.nvim_win_get_cursor(0)[1]
  local a = find_annotation_at(bufnr, cursor_line)
  local block = a and explorer.block_for(a.id) or nil

  explorer.state.suppress = true
  highlight_block(block)
  scroll_explorer_to(block)
  explorer.state.suppress = false
end

function M.on_explorer_cursor_moved()
  if explorer.state.suppress then return end
  local line0 = vim.api.nvim_win_get_cursor(0)[1] - 1
  local block = explorer.block_at_line(line0)
  if not block then return end
  local a = store.global:get(block.id)
  if not a then return end
  if not vim.api.nvim_win_is_valid(explorer.state.target_winid) then return end

  explorer.state.suppress = true
  vim.api.nvim_win_set_cursor(explorer.state.target_winid, { a.zone.start_line, 0 })
  highlight_block(block)
  explorer.state.suppress = false
end

-- buftypes that are clearly not "a buffer worth annotating" (as opposed to
-- e.g. "nofile", which also covers legitimate unsaved/scratch buffers a
-- user may well want to annotate)
local excluded_buftypes = { terminal = true, quickfix = true, prompt = true }

---Called on `BufEnter` for any buffer. Re-targets the explorer to `bufnr`
---(re-rendering its annotation list) whenever the *current* buffer
---changes to something other than what it's already tracking — covers
---`:e`/`:b`/`nvim_set_current_buf` and friends, not just cursor movement
---within the already-tracked buffer.
---@param bufnr integer
function M.on_any_buf_enter(bufnr)
  if not explorer.is_open() then return end
  if bufnr == explorer.state.bufnr then return end -- entering the explorer's own window, not a "main" switch
  if bufnr == explorer.state.target_bufnr then return end
  if excluded_buftypes[vim.bo[bufnr].buftype] then return end

  explorer.state.target_bufnr = bufnr
  explorer.state.target_winid = vim.api.nvim_get_current_win()
  explorer.render(bufnr)
  M.on_main_cursor_moved(bufnr)
end

function M.on_explorer_text_changed()
  if explorer.state.suppress then return end
  -- the edit is applied to the store right below: nothing is left "unsaved"
  -- in this buffer (it would make `:q` fail); `:w` exports, see explorer.ensure_buffer
  vim.bo[explorer.state.bufnr].modified = false

  -- checked before anything else: an edit that landed on a protected
  -- header/separator line (typed into it, deleted it, split it) would
  -- otherwise feed garbage or truncated content back into the store —
  -- bail out and restore the last known-good render instead
  if not explorer.is_structure_valid() then
    vim.api.nvim_echo({
      { "Annotator: a header/separator line was edited — reverting the explorer to its last valid state", "ErrorMsg" },
    }, true, {})
    explorer.render(explorer.state.target_bufnr)
    return
  end

  -- re-indent what was typed/pasted without the display indent, but never
  -- under the user's fingers while they are still typing (see InsertLeave)
  if vim.api.nvim_get_mode().mode:sub(1, 1) ~= "i" then
    explorer.normalize_indentation()
  end

  local cursor_line0 = vim.api.nvim_win_get_cursor(0)[1] - 1
  local block = explorer.block_at_line(cursor_line0)
  if not block then return end
  local a = store.global:get(block.id)
  if not a then return end

  local new_comment = explorer.read_comment(block)
  if a.comment == new_comment then return end
  store.global:update_comment(block.id, new_comment)
  explorer.update_header(block, vim.split(new_comment, "\n", { plain = true })[1] or "")

  local ok, annotator = pcall(require, "annotator")
  if ok and annotator.config then
    local ok2, persist = pcall(require, "annotator.persist")
    if ok2 then persist.schedule_save(annotator.config.store) end
  end
end

function M.attach()
  local group = vim.api.nvim_create_augroup(augroup_name, { clear = true })

  vim.api.nvim_create_autocmd("CursorMoved", {
    group = group,
    callback = function(args)
      M.on_main_cursor_moved(args.buf)
    end,
  })

  vim.api.nvim_create_autocmd("BufEnter", {
    group = group,
    callback = function(args)
      M.on_any_buf_enter(args.buf)
    end,
  })

  if explorer.state.bufnr and vim.api.nvim_buf_is_valid(explorer.state.bufnr) then
    vim.api.nvim_create_autocmd("CursorMoved", {
      group = group,
      buffer = explorer.state.bufnr,
      callback = M.on_explorer_cursor_moved,
    })
    vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
      group = group,
      buffer = explorer.state.bufnr,
      callback = M.on_explorer_text_changed,
    })
    -- the edit is over: now is the time to fix the indentation / markers
    vim.api.nvim_create_autocmd("InsertLeave", {
      group = group,
      buffer = explorer.state.bufnr,
      callback = M.on_explorer_text_changed,
    })
  end
end

function M.detach()
  pcall(vim.api.nvim_del_augroup_by_name, augroup_name)
end

return M
