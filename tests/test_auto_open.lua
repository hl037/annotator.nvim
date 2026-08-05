local T = MiniTest.new_set()

local actions = require("annotator.actions")
local explorer = require("annotator.explorer")
local undo = require("annotator.undo")
local store = require("annotator.store")
local annotator = require("annotator")

local sample = { "one", "two", "three", "four", "five" }

local function make_buf(name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, sample)
  vim.api.nvim_buf_set_name(bufnr, name)
  vim.api.nvim_set_current_buf(bufnr)
  return bufnr
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      explorer.close() -- guard against explorer state left open by another test file
      store.global = store.Store.new()
      undo.clear()
    end,
    post_case = function()
      explorer.close()
    end,
  },
})

T["setup"]["auto_open defaults to true: a mutating action opens the explorer"] = function()
  annotator.setup({})
  local bufnr = make_buf("/tmp/annotator_auto_open_a.lua")
  actions.create(bufnr, { type = "todo" }, { start_line = 1, end_line = 1 })
  MiniTest.expect.equality(explorer.is_open(), true)
  MiniTest.expect.equality(explorer.state.target_bufnr, bufnr)
end

T["setup"]["auto_open = false: a mutating action does not open the explorer"] = function()
  annotator.setup({ explorer = { auto_open = false } })
  local bufnr = make_buf("/tmp/annotator_auto_open_a2.lua")
  actions.create(bufnr, { type = "todo" }, { start_line = 1, end_line = 1 })
  MiniTest.expect.equality(explorer.is_open(), false)
end

T["setup"]["auto_open = true: create() opens the explorer for that buffer"] = function()
  annotator.setup({ explorer = { auto_open = true } })
  local bufnr = make_buf("/tmp/annotator_auto_open_b.lua")
  actions.create(bufnr, { type = "todo" }, { start_line = 1, end_line = 1 })
  MiniTest.expect.equality(explorer.is_open(), true)
  MiniTest.expect.equality(explorer.state.target_bufnr, bufnr)
end

T["setup"]["auto_open = true: does not reopen (or steal window) if already open"] = function()
  annotator.setup({ explorer = { auto_open = true } })
  local bufnr = make_buf("/tmp/annotator_auto_open_c.lua")
  explorer.open(bufnr)
  local winid_before = explorer.state.winid

  actions.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })

  MiniTest.expect.equality(explorer.state.winid, winid_before)
end

T["setup"]["auto_open = true: extend/shrink/delete also open it"] = function()
  annotator.setup({ explorer = { auto_open = true } })
  local bufnr = make_buf("/tmp/annotator_auto_open_d.lua")
  actions.create(bufnr, { type = "todo" }, { start_line = 1, end_line = 1 })
  explorer.close()
  MiniTest.expect.equality(explorer.is_open(), false)

  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  actions.extend_forward(bufnr)

  MiniTest.expect.equality(explorer.is_open(), true)
end

T["setup"]["auto_open = true: undo() opens it if it had been closed"] = function()
  annotator.setup({ explorer = { auto_open = true } })
  local bufnr = make_buf("/tmp/annotator_auto_open_e.lua")
  actions.create(bufnr, { type = "todo" }, { start_line = 1, end_line = 1 })
  explorer.close()

  undo.undo()

  MiniTest.expect.equality(explorer.is_open(), true)
end

return T
