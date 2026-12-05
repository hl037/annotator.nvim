-- Headless bootstrap for running the mini.test suite.
-- mini.nvim is a dev-only dependency (test framework), never required at runtime.
local root = vim.fn.fnamemodify(vim.env.MYVIMRC or debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local deps_dir = root .. "/deps"
local mini_path = deps_dir .. "/mini.nvim"

if vim.fn.isdirectory(mini_path) == 0 then
  vim.fn.mkdir(deps_dir, "p")
  vim.fn.system({
    "git", "clone", "--filter=blob:none",
    "https://github.com/echasnovski/mini.nvim", mini_path,
  })
end

vim.opt.runtimepath:append(mini_path)
vim.opt.runtimepath:append(root)

require("mini.test").setup()

-- Hermetic store/export: the defaults point at <cwd>/.annotator/, i.e. the
-- repo's own files, which activation would load and the suite would rewrite.
local scratch = vim.fn.tempname()
vim.fn.mkdir(scratch, "p")
local defaults = require("annotator.config").defaults
defaults.store.path = scratch .. "/store.json"
defaults.store.export_path = scratch .. "/export.md"
