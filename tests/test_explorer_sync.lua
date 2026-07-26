local T = MiniTest.new_set()

local explorer = require("annotator.explorer")
local sync = require("annotator.explorer.sync")
local store = require("annotator.store")
local model = require("annotator.model")
local annotator = require("annotator")

local function make_buf(name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "one", "two", "three", "four", "five", "six", "seven", "eight" })
  vim.api.nvim_buf_set_name(bufnr, name)
  vim.api.nvim_set_current_buf(bufnr)
  return bufnr
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({})
      store.global = store.Store.new()
    end,
    post_case = function()
      explorer.close()
    end,
  },
})

T["setup"]["main cursor move highlights and scrolls explorer to the matching block"] = function()
  local bufnr = make_buf("/tmp/annotator_sync_a.lua")
  local relpath = model.relpath(bufnr)
  local a1 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a1.comment = "first"
  local a2 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 6, end_line = 6 } })
  a2.comment = "second"
  store.global:add(a1)
  store.global:add(a2)

  explorer.open(bufnr)
  vim.api.nvim_set_current_win(explorer.state.target_winid)
  vim.api.nvim_win_set_cursor(explorer.state.target_winid, { 6, 0 })
  sync.on_main_cursor_moved(bufnr)

  local expected_block = explorer.block_for(a2.id)
  MiniTest.expect.equality(vim.api.nvim_win_get_cursor(explorer.state.winid)[1], expected_block.header_line + 1)
end

T["setup"]["explorer cursor move jumps main window to annotation start"] = function()
  local bufnr = make_buf("/tmp/annotator_sync_b.lua")
  local relpath = model.relpath(bufnr)
  local a1 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a1.comment = "first"
  local a2 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 6, end_line = 6 } })
  a2.comment = "second"
  store.global:add(a1)
  store.global:add(a2)

  explorer.open(bufnr)
  local block2 = explorer.block_for(a2.id)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { block2.header_line + 1, 0 })
  sync.on_explorer_cursor_moved()

  MiniTest.expect.equality(vim.api.nvim_win_get_cursor(explorer.state.target_winid)[1], 6)
end

T["setup"]["editing a comment line in explorer writes back to the store immediately"] = function()
  local bufnr = make_buf("/tmp/annotator_sync_c.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "original text"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_buf_set_lines(explorer.state.bufnr, block.body_first, block.body_first + 1, false, { "    edited text" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { block.body_first + 1, 0 })
  sync.on_explorer_text_changed()

  MiniTest.expect.equality(store.global:get(a.id).comment, "edited text")
end

return T
