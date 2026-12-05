local M = {}

function M.check()
  local health = vim.health or require("health")

  health.start("annotator.nvim")

  if vim.fn.has("nvim-0.10") == 1 then
    health.ok("Neovim version >= 0.10")
  else
    health.warn("Neovim >= 0.10 is recommended (vim.treesitter/vim.json/vim.uv APIs used)")
  end

  if vim.json and vim.json.encode and vim.json.decode then
    health.ok("vim.json available")
  else
    health.error("vim.json is not available")
  end

  if vim.uv or vim.loop then
    health.ok("vim.uv (or vim.loop) available")
  else
    health.error("vim.uv/vim.loop is not available")
  end

  local annotator = require("annotator")
  if not annotator.config then
    health.warn("require('annotator').setup() has not been called yet")
    return
  end

  if annotator.active then
    health.ok("active (store loaded, live tracking on)")
  else
    health.info("not active yet: starts at the first annotation action (see :help annotator-setup)")
  end

  local store_dir = vim.fn.fnamemodify(annotator.config.store.path, ":h")
  if vim.fn.isdirectory(store_dir) == 1 or vim.fn.filewritable(store_dir) == 2 then
    health.ok("store directory is writable: " .. store_dir)
  else
    health.info("store directory does not exist yet, will be created on first save: " .. store_dir)
  end

  local ok = pcall(vim.treesitter.get_parser, 0)
  if ok then
    health.ok("treesitter parser available for current buffer")
  else
    health.info("no treesitter parser for current buffer (anchor growth ceiling will fall back to whole-buffer, non-fatal)")
  end
end

return M
