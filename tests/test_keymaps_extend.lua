local T = MiniTest.new_set()

local keymaps = require("annotator.keymaps")
local store = require("annotator.store")
local extmarks = require("annotator.extmarks")
local annotator = require("annotator")
local model = require("annotator.model")

local sample = {
  "local function foo()", -- 1
  "  local a = 1", -- 2
  "  local b = 2", -- 3
  "  local c = 3", -- 4
  "  local d = 4", -- 5
  "  local e = 5", -- 6
  "  return a + b + c + d + e", -- 7
  "end", -- 8
}

local function make_buf(name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, sample)
  vim.bo[bufnr].filetype = "lua"
  vim.api.nvim_buf_set_name(bufnr, name)
  vim.api.nvim_set_current_buf(bufnr)
  return bufnr
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({ anchor = { criterion_opts = { min_unique_bytes = 8 } } })
      store.global = store.Store.new()
    end,
  },
})

T["setup"]["extend_forward extends the previous annotation without merging when no overlap"] = function()
  local bufnr = make_buf("/tmp/annotator_ext_a.lua")
  local relpath = model.relpath(bufnr)
  keymaps.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })
  vim.api.nvim_win_set_cursor(0, { 4, 0 })
  keymaps.extend_forward(bufnr)

  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 4 })
end

T["setup"]["extend_forward into an overlap merges the two annotations"] = function()
  local bufnr = make_buf("/tmp/annotator_ext_b.lua")
  local relpath = model.relpath(bufnr)
  keymaps.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 2 })
  keymaps.create(bufnr, { type = "question" }, { start_line = 5, end_line = 6 })
  local first_id = store.global:for_file(relpath)[1].id
  local second_id = store.global:for_file(relpath)[2].id

  vim.api.nvim_win_set_cursor(0, { 5, 0 })
  keymaps.extend_forward(bufnr)

  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 6 })
  MiniTest.expect.equality(list[1].type, "todo") -- acted-from annotation's type retained
  MiniTest.expect.equality(store.global:get(second_id), nil)
  -- merged-away extmark is gone
  MiniTest.expect.equality(extmarks.current_zone(second_id), nil)
  MiniTest.expect.equality(extmarks.current_zone(first_id), { start_line = 2, end_line = 6 })
end

T["setup"]["extend_backward extends the next annotation and merges on overlap"] = function()
  local bufnr = make_buf("/tmp/annotator_ext_c.lua")
  local relpath = model.relpath(bufnr)
  keymaps.create(bufnr, { type = "todo" }, { start_line = 2, end_line = 3 })
  keymaps.create(bufnr, { type = "reviewed" }, { start_line = 6, end_line = 6 })
  local second_id = store.global:for_file(relpath)[2].id

  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  keymaps.extend_backward(bufnr)

  local list = store.global:for_file(relpath)
  MiniTest.expect.equality(#list, 1)
  MiniTest.expect.equality(list[1].zone, { start_line = 2, end_line = 6 })
  MiniTest.expect.equality(list[1].type, "reviewed") -- acted-from (the "next" one) keeps its type
  MiniTest.expect.equality(store.global:get(second_id) ~= nil, true) -- acted-from survives (it's `second_id`)
end

return T
