local T = MiniTest.new_set()

local keymaps = require("annotator.keymaps")
local store = require("annotator.store")
local types = require("annotator.types")
local annotator = require("annotator")

local function make_buf(lines, name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  if name then
    vim.api.nvim_buf_set_name(bufnr, name)
  end
  return bufnr
end

local sample = {
  "local function foo()",
  "  local a = 1",
  "  local b = 2",
  "  local c = 3",
  "  return a + b + c",
  "end",
}

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({ anchor = { criterion_opts = { min_unique_bytes = 8 } } })
      store.global = store.Store.new()
    end,
  },
})

T["setup"]["create() with explicit type stores annotation with anchor + extmark"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_test_a.lua")
  vim.bo[bufnr].filetype = "lua"
  keymaps.create(bufnr, { type = "todo" }, { start_line = 3, end_line = 3 })

  local relpath = require("annotator.model").relpath(bufnr)
  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].type, "todo")
  MiniTest.expect.equality(list[1].zone, { start_line = 3, end_line = 3 })
  MiniTest.expect.equality(type(list[1].anchor), "table")
  MiniTest.expect.equality(list[1].anchor.content ~= nil, true)
end

T["setup"]["create() defaults to cursor line in normal mode"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_test_b.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  keymaps.create(bufnr, { type = "question" })

  local relpath = require("annotator.model").relpath(bufnr)
  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(list[1].zone, { start_line = 4, end_line = 4 })
end

T["setup"]["create_visual() with no type prompts via the configured menu style"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_test_c.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  vim.fn.setpos("'<", { bufnr, 2, 1, 0 })
  vim.fn.setpos("'>", { bufnr, 4, 1, 0 })
  local orig_style = annotator.config.type_menu_style
  annotator.config.type_menu_style = "getchar"
  vim.fn.getcharstr = function() return "t" end
  keymaps.create_visual()
  annotator.config.type_menu_style = orig_style

  local relpath = require("annotator.model").relpath(bufnr)
  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 4 })
  MiniTest.expect.equality(list[1].type, "todo")
end

T["setup"]["create_visual() with an explicit type skips the prompt entirely"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_test_c2.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  vim.fn.setpos("'<", { bufnr, 2, 1, 0 })
  vim.fn.setpos("'>", { bufnr, 4, 1, 0 })
  keymaps.create_visual("question")

  local relpath = require("annotator.model").relpath(bufnr)
  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 4 })
  MiniTest.expect.equality(list[1].type, "question")
end

T["setup"]["setup() binds a direct normal-mode keymap for types with a `keymap` field"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_test_d.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  annotator.setup({
    anchor = { criterion_opts = { min_unique_bytes = 8 } },
    types = { fixme = { hl = "AnnotatorFixmeTest", shortcut = "f", keymap = "<localleader>tf" } },
  })
  keymaps.setup(bufnr, annotator.config)

  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<localleader>tf", true, false, true), "mx", false)

  local relpath = require("annotator.model").relpath(bufnr)
  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].type, "fixme")
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 2 })
end

T["setup"]["setup() binds a direct visual-mode keymap for types with a `keymap` field"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_test_e.lua")
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  annotator.setup({
    anchor = { criterion_opts = { min_unique_bytes = 8 } },
    types = { fixme = { hl = "AnnotatorFixmeTest2", shortcut = "f", keymap = "<localleader>tf" } },
  })
  keymaps.setup(bufnr, annotator.config)

  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local keys = vim.api.nvim_replace_termcodes("V2j<localleader>tf", true, false, true)
  vim.api.nvim_feedkeys(keys, "mx", false)

  local relpath = require("annotator.model").relpath(bufnr)
  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].type, "fixme")
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 4 })
end

return T
