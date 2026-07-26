local M = {}

---@type table|nil
M.config = nil

local augroup = vim.api.nvim_create_augroup("Annotator", { clear = true })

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
  for _, a in ipairs(store.global:for_file(relpath)) do
    if not extmarks.current_zone(a.id) then
      relocate.try_relocate(bufnr, a)
    end
  end
end

---@param opts table|nil
function M.setup(opts)
  M.config = require("annotator.config").merge(opts)
  require("annotator.types").setup(M.config.types)
  require("annotator.persist").load(M.config.store)

  vim.api.nvim_clear_autocmds({ group = augroup })
  vim.api.nvim_create_autocmd({ "BufEnter" }, {
    group = augroup,
    callback = function(args)
      if not vim.api.nvim_buf_is_valid(args.buf) then return end
      require("annotator.keymaps").setup(args.buf, M.config)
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

  -- attach keymaps to already-open buffers on (re)setup
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(bufnr) then
      require("annotator.keymaps").setup(bufnr, M.config)
    end
  end
end

return M
