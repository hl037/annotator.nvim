local M = {}

---@type table|nil
M.config = nil

local augroup = vim.api.nvim_create_augroup("Annotator", { clear = true })

---The explorer's own scratch buffer has its own dedicated bindings
---(delete, dd, undo/redo — see `lua/annotator/explorer/init.lua`); it must
---never get the generic per-buffer action keymaps or live-tracking meant
---for regular file buffers, or re-entering it (e.g. clicking into the
---window) would silently overwrite those with the wrong ones.
---@param bufnr integer
---@return boolean
local function is_explorer_buffer(bufnr)
  return vim.bo[bufnr].filetype == "annotator-explorer"
end

---Relocate any annotations of `bufnr`'s file that don't already have a live
---extmark (i.e. a fresh buffer load in a new session, not a live-tracked
---buffer that was merely re-entered).
---@param bufnr integer
local function relocate_stale_annotations(bufnr)
  local store = require("annotator.store")
  local model = require("annotator.model")
  local extmarks = require("annotator.extmarks")
  local relocate = require("annotator.relocate")

  local relpath = model.relpath(bufnr)
  local changed = false
  for _, a in ipairs(store.global:for_file(relpath)) do
    if not extmarks.current_zone(a.id) then
      relocate.try_relocate(bufnr, a)
      changed = true
    end
  end

  -- try_relocate mutates annotation.state (e.g. to "orphan") directly,
  -- bypassing the undo.record pipeline that normally triggers an explorer
  -- re-render on any mutation — without this, an explorer already open
  -- when the buffer gets (re)loaded would keep showing stale content
  if changed then
    local ok, explorer = pcall(require, "annotator.explorer")
    if ok and explorer.is_open() and explorer.state.target_bufnr == bufnr then
      explorer.render(bufnr)
    end
  end
end

---@param opts table|nil
function M.setup(opts)
  M.config = require("annotator.config").merge(opts)
  require("annotator.types").setup(M.config.types)
  M.config.orphan.hl = require("annotator.util").resolve_hl("orphan", M.config.orphan.hl)
  require("annotator.persist").load(M.config.store)

  vim.api.nvim_clear_autocmds({ group = augroup })
  vim.api.nvim_create_autocmd({ "BufEnter" }, {
    group = augroup,
    callback = function(args)
      if not vim.api.nvim_buf_is_valid(args.buf) then return end
      if is_explorer_buffer(args.buf) then return end
      require("annotator.keymaps").setup(args.buf, M.config)
      require("annotator.tracker").attach(args.buf)
    end,
  })
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = augroup,
    callback = function(args)
      relocate_stale_annotations(args.buf)
    end,
  })
  vim.api.nvim_create_autocmd({ "VimLeavePre", "BufWritePost" }, {
    group = augroup,
    callback = function()
      require("annotator.persist").save_now(M.config.store)
    end,
  })
  vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter" }, {
    group = augroup,
    callback = function()
      local uv = vim.uv or vim.loop
      if uv.fs_stat(M.config.store.feedback_path) then
        local ok, feedback = pcall(require, "annotator.persist.feedback")
        if ok then feedback.apply(M.config.store) end
      end
    end,
  })

  -- attach keymaps + live tracking to already-open buffers on (re)setup
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) and not is_explorer_buffer(bufnr) then
      require("annotator.keymaps").setup(bufnr, M.config)
      require("annotator.tracker").attach(bufnr)
    end
  end
end

return M
