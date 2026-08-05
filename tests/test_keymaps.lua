local T = MiniTest.new_set()

local keymaps = require("annotator.keymaps")
local store = require("annotator.store")
local model = require("annotator.model")
local annotator = require("annotator")

local function make_buf(lines, name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.api.nvim_buf_set_name(bufnr, name)
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_set_current_buf(bufnr)
  return bufnr
end

local sample = {
  "local function foo()",
  "  local a = 1",
  "  local b = 2",
  "  local c = 3",
  "  local d = 4",
  "  return a + b + c + d",
  "end",
}

local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "mx", false)
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({
        anchor = { criterion_opts = { min_unique_bytes = 8 } },
        types = {
          todo = { hl = "AnnotatorKeymapsTodo", shortcut = "t" },
          question = { hl = "AnnotatorKeymapsQuestion", shortcut = "q" },
          fixme = { hl = "AnnotatorKeymapsFixme", shortcut = "f", keymap = "<localleader>tf" },
        },
        keymaps = {
          create = "<localleader>ta",
          extend_forward = "<localleader>tk",
          extend_backward = "<localleader>tj",
          shrink_forward = "<localleader>tK",
          shrink_backward = "<localleader>tJ",
          edit_comment = "<localleader>tc",
          delete = "<localleader>td",
        },
        explorer = { auto_open = false }, -- these tests don't exercise the explorer
      })
      store.global = store.Store.new()
      require("annotator.undo").clear()
    end,
  },
})

T["setup"]["binds the generic create keymap in normal mode (prompts for type)"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_keymaps_a.lua")
  keymaps.setup(bufnr, annotator.config)

  local orig_style = annotator.config.type_menu_style
  annotator.config.type_menu_style = "getchar"
  vim.fn.getcharstr = function() return "t" end
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  feed(annotator.config.keymaps.create)
  annotator.config.type_menu_style = orig_style

  local list = store.global:for_file(model.relpath(bufnr))
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].type, "todo")
  MiniTest.expect.equality(list[1].zone, { start_line = 3, end_line = 3 })
end

T["setup"]["binds the per-type create keymap in normal mode, skipping the prompt"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_keymaps_b.lua")
  keymaps.setup(bufnr, annotator.config)

  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  feed("<localleader>tf")

  local list = store.global:for_file(model.relpath(bufnr))
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].type, "fixme")
  MiniTest.expect.equality(list[1].zone, { start_line = 3, end_line = 3 })
end

T["setup"]["binds the per-type create keymap in visual mode, skipping the prompt"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_keymaps_c.lua")
  keymaps.setup(bufnr, annotator.config)

  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  feed("V2j<localleader>tf")

  local list = store.global:for_file(model.relpath(bufnr))
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].type, "fixme")
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 4 })
end

T["setup"]["types without a keymap field get no dedicated binding"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_keymaps_d.lua")
  keymaps.setup(bufnr, annotator.config)
  local found = false
  for _, m in ipairs(vim.api.nvim_buf_get_keymap(bufnr, "n")) do
    if m.desc == "Annotator: create question" then found = true end
  end
  MiniTest.expect.equality(found, false)
end

T["setup"]["binds extend_forward from cfg.keymaps"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_keymaps_e.lua")
  keymaps.setup(bufnr, annotator.config)

  local relpath = model.relpath(bufnr)
  require("annotator.actions").create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  feed(annotator.config.keymaps.extend_forward)

  MiniTest.expect.equality(store.global:for_file(relpath)[1].zone, { start_line = 2, end_line = 4 })
end

T["setup"]["binds delete from cfg.keymaps"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_keymaps_f.lua")
  keymaps.setup(bufnr, annotator.config)

  local relpath = model.relpath(bufnr)
  local a = require("annotator.actions").create(bufnr, { type = "todo" }, { start_line = 3, end_line = 3 })
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  feed(annotator.config.keymaps.delete)

  MiniTest.expect.equality(store.global:get(a.id), nil)
  MiniTest.expect.equality(#store.global:for_file(relpath), 0)
end

T["setup"]["binds shrink_forward/shrink_backward from cfg.keymaps"] = function()
  local bufnr = make_buf(sample, "/tmp/annotator_keymaps_g.lua")
  keymaps.setup(bufnr, annotator.config)

  local relpath = model.relpath(bufnr)
  require("annotator.actions").create(bufnr, { type = "todo" }, { start_line = 2, end_line = 6 })

  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  feed(annotator.config.keymaps.shrink_forward)
  MiniTest.expect.equality(store.global:for_file(relpath)[1].zone, { start_line = 3, end_line = 6 })

  vim.api.nvim_win_set_cursor(0, { 5, 0 })
  feed(annotator.config.keymaps.shrink_backward)
  MiniTest.expect.equality(store.global:for_file(relpath)[1].zone, { start_line = 3, end_line = 5 })
end

return T
