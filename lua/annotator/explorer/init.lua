local store = require("annotator.store")
local model = require("annotator.model")
local dialogue = require("annotator.dialogue")

local M = {}

---@class ExplorerBlock
---@field id string
---@field header_mark integer extmark id decorating the (blank) header line with virt_text
---@field title string last-known title (comment's first line), kept for display only
---@field relpath string

M.state = {
  bufnr = nil,
  winid = nil,
  target_bufnr = nil,
  target_winid = nil,
  ---@type ExplorerBlock[]
  blocks = {},
  suppress = false,
}

local ns = vim.api.nvim_create_namespace("annotator_explorer")

-- Indentation is a DISPLAY layer, never part of the stored text:
--  * the user's text lines are shown indented by BODY_INDENT;
--  * dialogue marker lines (`>>> ` / `<<< `, see dialogue.lua) are shown at
--    column 0, so the structure of the conversation stands out;
--  * reading the buffer back removes that display indent, so nothing of it
--    reaches the store (or the export).
-- Lines typed or pasted without the indent are put back in shape by
-- `normalize_indentation` once the edit is done.
local BODY_INDENT = "    "

---How a stored dialogue line is shown.
---@param line string
---@return string
local function display_line(line)
  if dialogue.marker(line) then
    -- a marker alone keeps a trailing space, so typing after it just works
    return (line == dialogue.AI or line == dialogue.USER) and (line .. " ") or line
  end
  return BODY_INDENT .. line
end

---Inverse of `display_line`: the stored text of a buffer line. Removes the
---display indent when the line has it (a line without it is content as
---typed); a marker alone loses its trailing spaces.
---@param line string
---@return string
local function stored_line(line)
  if line:sub(1, #BODY_INDENT) == BODY_INDENT then line = line:sub(#BODY_INDENT + 1) end
  local tag = line:match("^(%S+)%s+$")
  if tag == dialogue.AI or tag == dialogue.USER then return tag end
  return line
end

---Put one body line in shape (the display form of what the user typed):
---  - a marker (`>>>`/`<<<`, typed with at most the display indent before
---    it) goes to column 0 and is followed by a space, added if missing
---    (`<<<text` -> `<<< text`; not for `<<<<`, nor for text indented more
---    than the display indent, which is not a marker);
---  - a blank line becomes exactly the display indent;
---  - any other line without the display indent gets it.
---@param line string
---@return string
local function normalized_line(line)
  local lead = line:match("^ *")
  if #lead <= #BODY_INDENT then
    local rest_of_line = line:sub(#lead + 1)
    for _, tag in ipairs({ dialogue.AI, dialogue.USER }) do
      if rest_of_line:sub(1, #tag) == tag then
        local rest = rest_of_line:sub(#tag + 1)
        if rest == "" then return tag .. " " end
        if rest:match("^%s") then return tag .. rest end
        if #lead == 0 and not rest:match("^[<>]") then return tag .. " " .. rest end
      end
    end
  end
  if not line:match("%S") then return BODY_INDENT end
  if line:sub(1, #BODY_INDENT) ~= BODY_INDENT then return BODY_INDENT .. line end
  return line
end

---Delete the annotation whose block the cursor is currently in (works for
---orphans too: this looks it up by id, not by a live extmark).
local function delete_block_under_cursor()
  local line0 = vim.api.nvim_win_get_cursor(0)[1] - 1
  local block = M.block_at_line(line0)
  if not block then return end
  require("annotator.actions").delete_by_id(block.id, M.state.target_bufnr)
end

local function ensure_buffer()
  if M.state.bufnr and vim.api.nvim_buf_is_valid(M.state.bufnr) then
    return M.state.bufnr
  end
  local buf = vim.api.nvim_create_buf(false, true)
  -- "acwrite": `:w` is allowed and handled by us (BufWriteCmd below, on this
  -- buffer only) instead of failing on a "nofile" buffer. It needs a name.
  vim.bo[buf].buftype = "acwrite"
  pcall(vim.api.nvim_buf_set_name, buf, "annotator://explorer")
  vim.bo[buf].swapfile = false
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].filetype = "annotator-explorer"

  -- `u`/`<C-r>` in the explorer window undo/redo annotation actions (create,
  -- extend, shrink, delete, merge) rather than editing the scratch buffer's
  -- own (largely meaningless here) text-undo history.
  vim.keymap.set("n", "u", function()
    require("annotator.undo").undo()
  end, { buffer = buf, desc = "Annotator: undo" })
  vim.keymap.set("n", "<C-r>", function()
    require("annotator.undo").redo()
  end, { buffer = buf, desc = "Annotator: redo" })

  -- `dd` on a header/separator line deletes the whole annotation (they're
  -- the "identity" of the block, and not meant to be edited as text
  -- anyway — see `is_block_structurally_valid`); anywhere else in the
  -- block it's a plain `dd`, deleting that one comment line as normal.
  vim.keymap.set("n", "dd", function()
    local line0 = vim.api.nvim_win_get_cursor(0)[1] - 1
    local block = M.block_at_line(line0)
    if not block then
      vim.cmd("normal! dd")
      return
    end
    local bounds = M.block_bounds(block)
    if line0 == bounds.header_line or line0 == bounds.sep_line then
      delete_block_under_cursor()
    else
      vim.cmd("normal! dd")
    end
  end, { buffer = buf, desc = "Annotator: delete annotation (header/separator) or comment line" })

  -- `o` on the last line of an AI message (`>>>` block) opens the user's
  -- answer: the new line starts with the `<<< ` marker, ready to type after.
  -- Anywhere else (or with a count) it is a plain `o`.
  vim.keymap.set("n", "o", function()
    local function plain() vim.api.nvim_feedkeys(vim.v.count1 > 1 and (vim.v.count1 .. "o") or "o", "n", false) end
    if vim.v.count > 0 then return plain() end
    local line0 = vim.api.nvim_win_get_cursor(0)[1] - 1
    local block = M.block_at_line(line0)
    if not block then return plain() end
    local bounds = M.block_bounds(block)
    if line0 < bounds.body_first or line0 > bounds.body_last then return plain() end

    local body = vim.api.nvim_buf_get_lines(buf, bounds.body_first, bounds.body_last + 1, false)
    local idx = line0 - bounds.body_first + 1
    local role = "user"
    for i = 1, idx do
      role = dialogue.marker(stored_line(body[i])) or role
    end
    local next_line = body[idx + 1]
    if role == "ai" and (next_line == nil or dialogue.marker(stored_line(next_line))) then
      local answer = dialogue.USER .. " "
      vim.api.nvim_buf_set_lines(buf, line0 + 1, line0 + 1, false, { answer })
      vim.api.nvim_win_set_cursor(0, { line0 + 2, #answer })
      vim.cmd("startinsert!")
    else
      plain()
    end
  end, { buffer = buf, desc = "Annotator: open a line (a <<< answer after an AI message)" })

  -- `:w` in the explorer exports the annotations for the agent (the same as
  -- `:AnnotatorExport`). Edits made here already go straight to the store, so
  -- there is nothing else to write; the buffer never counts as modified (see
  -- `render` and `sync.on_explorer_text_changed`), so `:q` never complains.
  vim.api.nvim_create_autocmd("BufWriteCmd", {
    buffer = buf,
    callback = function()
      local cfg = require("annotator").config.store
      require("annotator.persist.export").regenerate(cfg)
      vim.bo[buf].modified = false
      vim.notify("annotator: exported to " .. cfg.export_path)
    end,
  })

  M.state.bufnr = buf
  return buf
end

---@return boolean
function M.is_open()
  return M.state.winid ~= nil and vim.api.nvim_win_is_valid(M.state.winid)
end

---@param target_bufnr integer
function M.open(target_bufnr)
  if M.is_open() then return end
  local annotator = require("annotator")
  annotator.activate()
  local cfg = annotator.config.explorer
  M.state.target_bufnr = target_bufnr or vim.api.nvim_get_current_buf()
  M.state.target_winid = vim.api.nvim_get_current_win()

  local buf = ensure_buffer()
  local side = cfg.position == "left" and "leftabove" or "rightbelow"
  vim.cmd(side .. " vertical " .. cfg.width .. "split")
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(win, buf)
  M.state.winid = win
  -- the `>>>` marker of an AI message is concealed and drawn as one
  -- character (see syntax/annotator-explorer.vim); it is shown raw on the
  -- cursor line in insert mode so it stays editable
  vim.wo[win].conceallevel = 2
  vim.wo[win].concealcursor = "nc"
  -- a concealed character is drawn with the `Conceal` group, not with the
  -- syntax group of the text it replaces: remap it, for this window only,
  -- to the marker's own group so the `↳` is coloured like the marker
  vim.api.nvim_set_hl(0, "AnnotatorExplorerAiTag", { default = true, link = "Special" })
  vim.wo[win].winhighlight = "Conceal:AnnotatorExplorerAiTag"
  vim.wo[win].wrap = true

  -- the same keymap the main buffer uses to delete an annotation also
  -- deletes the one under the cursor here, from anywhere in its block;
  -- (re)bound on every open() so config changes are picked up, unlike the
  -- static keys in ensure_buffer() which only run once for the buffer's lifetime
  local delete_key = annotator.config.keymaps.delete
  if delete_key and delete_key ~= "dd" then
    vim.keymap.set("n", delete_key, delete_block_under_cursor,
      { buffer = buf, desc = "Annotator: delete annotation" })
  end

  M.render(M.state.target_bufnr)
  require("annotator.explorer.sync").attach()

  if vim.api.nvim_win_is_valid(M.state.target_winid) then
    vim.api.nvim_set_current_win(M.state.target_winid)
  end
end

function M.close()
  require("annotator.explorer.sync").detach()
  if M.is_open() then
    vim.api.nvim_win_close(M.state.winid, true)
  end
  M.state.winid = nil
end

---@param target_bufnr integer|nil
function M.toggle(target_bufnr)
  if M.is_open() then
    M.close()
  else
    M.open(target_bufnr)
  end
end

---@param a Annotation
---@param title string
---@return { [1]: string, [2]: string }[] a single virt_text chunk, `{ {text, hl_group} }`
local function header_virt_text(a, title)
  local text = string.format("[%s] %s:%d,%d", title, a.file, a.zone.start_line, a.zone.end_line)
  if a.state == "orphan" then
    local ok, annotator = pcall(require, "annotator")
    local orphan_hl = ok and annotator.config and annotator.config.orphan.hl or nil
    return { { "[ORPHAN] " .. text, orphan_hl or "Comment" } }
  end
  return { { text, "Comment" } }
end

---Render all annotations of `target_bufnr` into the explorer buffer.
---@param target_bufnr integer
function M.render(target_bufnr)
  local buf = ensure_buffer()
  local relpath = model.relpath(target_bufnr)
  local annotations = store.global:for_file(relpath)

  local lines = {}
  local blocks = {}

  for _, a in ipairs(annotations) do
    local comment_lines = a.comment ~= "" and vim.split(a.comment, "\n", { plain = true }) or { "" }
    local title = comment_lines[1] or ""

    local header_line = #lines -- 0-indexed, used only to place the extmark below
    table.insert(lines, "")

    for _, cline in ipairs(comment_lines) do
      table.insert(lines, display_line(cline))
    end

    table.insert(lines, "") -- separator

    table.insert(blocks, {
      id = a.id,
      header_line = header_line,
      title = title,
      relpath = relpath,
    })
  end

  M.state.suppress = true
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, b in ipairs(blocks) do
    b.header_mark = vim.api.nvim_buf_set_extmark(buf, ns, b.header_line, 0, {
      virt_text = header_virt_text(store.global:get(b.id), b.title),
      virt_text_pos = "overlay",
    })
    b.header_line = nil -- stale the instant the buffer changes; use live_header_line() instead

  end
  M.state.blocks = blocks
  vim.bo[buf].modified = false
  M.state.suppress = false
end

---@param annotation_id string
---@return ExplorerBlock|nil
function M.block_for(annotation_id)
  for _, b in ipairs(M.state.blocks) do
    if b.id == annotation_id then return b end
  end
  return nil
end

---Live (0-indexed) row of `block`'s header, tracked automatically by its
---extmark as the buffer is edited — including edits in *other*, earlier
---blocks that grow or shrink the buffer above it.
---@param block ExplorerBlock
---@return integer
function M.live_header_line(block)
  local pos = vim.api.nvim_buf_get_extmark_by_id(M.state.bufnr, ns, block.header_mark, {})
  return pos[1]
end

---@class ExplorerBlockBounds
---@field header_line integer 0-indexed
---@field body_first integer 0-indexed, first line of the editable comment body
---@field body_last integer 0-indexed, last line of the editable comment body (may be < body_first if empty)
---@field sep_line integer 0-indexed blank separator line after the block

---Resolve `block`'s current line bounds by reading its own header extmark
---and (if any) the next block's, rather than trusting anything computed
---at the last `render()` — safe to call any time after edits, including
---edits that added/removed lines in this or any earlier block.
---@param block ExplorerBlock
---@return ExplorerBlockBounds
function M.block_bounds(block)
  local idx
  for i, b in ipairs(M.state.blocks) do
    if b.id == block.id then
      idx = i
      break
    end
  end
  local header_line = M.live_header_line(block)
  local next_block = idx and M.state.blocks[idx + 1]
  local sep_line = next_block and (M.live_header_line(next_block) - 1) or (vim.api.nvim_buf_line_count(M.state.bufnr) - 1)
  return {
    header_line = header_line,
    body_first = header_line + 1,
    body_last = sep_line - 1,
    sep_line = sep_line,
  }
end

---@param line0 integer 0-indexed explorer buffer line
---@return ExplorerBlock|nil
function M.block_at_line(line0)
  for _, b in ipairs(M.state.blocks) do
    local bounds = M.block_bounds(b)
    if line0 >= bounds.header_line and line0 <= bounds.sep_line then
      return b
    end
  end
  return nil
end

---Whether `block`'s header and separator lines are still exactly what
---`render()` put there (blank, decorative-only). A user editing directly
---on one of those protected lines — typing into it, or deleting/splitting
---it — leaves it non-blank or shifts it out of place, which this catches.
---@param block ExplorerBlock
---@return boolean
function M.is_block_structurally_valid(block)
  if not M.state.bufnr then return false end
  local bounds = M.block_bounds(block)
  local line_count = vim.api.nvim_buf_line_count(M.state.bufnr)
  if bounds.header_line < 0 or bounds.sep_line < bounds.header_line then return false end
  if bounds.header_line >= line_count or bounds.sep_line >= line_count then return false end
  local header_text = vim.api.nvim_buf_get_lines(M.state.bufnr, bounds.header_line, bounds.header_line + 1, false)[1]
  local sep_text = vim.api.nvim_buf_get_lines(M.state.bufnr, bounds.sep_line, bounds.sep_line + 1, false)[1]
  return header_text == "" and sep_text == ""
end

---Whether every currently-known block's header/separator lines are still
---intact. Checked before applying any live comment edit; see
---`is_block_structurally_valid`.
---@return boolean
function M.is_structure_valid()
  for _, b in ipairs(M.state.blocks) do
    if not M.is_block_structurally_valid(b) then
      return false
    end
  end
  return true
end

---Reconstruct the full (possibly multi-line) comment text for `block`
---from its current body lines. This is the whole dialogue (user comment,
---`>>>` AI messages, `<<<` user answers), edited as plain text.
---@param block ExplorerBlock
---@return string
function M.read_comment(block)
  if not M.state.bufnr then return "" end
  local bounds = M.block_bounds(block)
  if bounds.body_last < bounds.body_first then return "" end
  local body_lines = vim.api.nvim_buf_get_lines(M.state.bufnr, bounds.body_first, bounds.body_last + 1, false)
  for i, l in ipairs(body_lines) do
    body_lines[i] = stored_line(l)
  end
  return table.concat(body_lines, "\n")
end

---Re-indent what the user typed or pasted without the display indent (see
---`normalized_line`), in every block, keeping the cursor on its text. Called
---once an edit is done (leaving Insert mode, normal-mode changes), never
---while typing. Only touches lines of block bodies.
function M.normalize_indentation()
  local buf = M.state.bufnr
  if not buf or not vim.api.nvim_buf_is_valid(buf) then return end
  local cur_row, cur_col
  if vim.api.nvim_get_current_buf() == buf then
    local pos = vim.api.nvim_win_get_cursor(0)
    cur_row, cur_col = pos[1] - 1, pos[2]
  end

  local was_suppressed = M.state.suppress
  M.state.suppress = true
  for _, block in ipairs(M.state.blocks) do
    local bounds = M.block_bounds(block)
    if bounds.body_last >= bounds.body_first then
      local lines = vim.api.nvim_buf_get_lines(buf, bounds.body_first, bounds.body_last + 1, false)
      for i, l in ipairs(lines) do
        local fixed = normalized_line(l)
        if fixed ~= l then
          local row = bounds.body_first + i - 1
          vim.api.nvim_buf_set_lines(buf, row, row + 1, false, { fixed })
          if row == cur_row then
            vim.api.nvim_win_set_cursor(0, { row + 1, math.max(0, math.min(cur_col + #fixed - #l, #fixed)) })
          end
        end
      end
    end
  end
  vim.bo[buf].modified = false
  M.state.suppress = was_suppressed
end

---Refresh `block`'s header virt_text (the `[title] relpath:start,end`
---overlay) in place, without touching any other block or the cursor.
---@param block ExplorerBlock
---@param title string
function M.update_header(block, title)
  if not M.state.bufnr then return end
  local a = store.global:get(block.id)
  if not a then return end
  block.title = title
  local header_line = M.live_header_line(block)
  vim.api.nvim_buf_set_extmark(M.state.bufnr, ns, header_line, 0, {
    id = block.header_mark,
    virt_text = header_virt_text(a, title),
    virt_text_pos = "overlay",
  })
end

return M
