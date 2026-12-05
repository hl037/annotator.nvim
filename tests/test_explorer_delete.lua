local T = MiniTest.new_set()

local explorer = require("annotator.explorer")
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

local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "mx", false)
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({ explorer = { auto_open = false }, keymaps = { delete = "<localleader>td" } })
      annotator.activate() -- the lazy plugin: switch it on, these tests exercise its live behavior
      store.global = store.Store.new()
      require("annotator.undo").clear()
    end,
    post_case = function()
      explorer.close()
    end,
  },
})

T["setup"]["dd on the header line deletes the whole annotation"] = function()
  local bufnr = make_buf("/tmp/annotator_expdel_a.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "to be deleted"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.header_line + 1, 0 })

  feed("dd")

  MiniTest.expect.equality(store.global:get(a.id), nil)
end

T["setup"]["dd on the separator line deletes the whole annotation"] = function()
  local bufnr = make_buf("/tmp/annotator_expdel_b.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "to be deleted"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.sep_line + 1, 0 })

  feed("dd")

  MiniTest.expect.equality(store.global:get(a.id), nil)
end

T["setup"]["dd on a comment body line deletes only that text line, not the annotation"] = function()
  local bufnr = make_buf("/tmp/annotator_expdel_c.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "line one\nline two\nline three"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.body_first + 2, 0 }) -- "line two"

  feed("dd")
  -- TextChanged doesn't reliably fire via feedkeys in this headless test
  -- harness (see other explorer sync tests); the buffer edit from `dd`
  -- itself did happen synchronously above, so simulate the autocmd that
  -- would normally sync it to the store
  require("annotator.explorer.sync").on_explorer_text_changed()

  MiniTest.expect.equality(store.global:get(a.id) ~= nil, true)
  MiniTest.expect.equality(store.global:get(a.id).comment, "line one\nline three")
end

T["setup"]["dd deletes an orphan by id (no live extmark needed)"] = function()
  local bufnr = make_buf("/tmp/annotator_expdel_d.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "orphaned"
  a.state = "orphan"
  store.global:add(a) -- deliberately never attach an extmark, simulating a failed relocation

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.header_line + 1, 0 })

  feed("dd")

  MiniTest.expect.equality(store.global:get(a.id), nil)
end

T["setup"]["cfg.keymaps.delete works from anywhere in the block, including the body"] = function()
  local bufnr = make_buf("/tmp/annotator_expdel_e.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "delete me via the dedicated key"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.body_first + 1, 0 })

  feed(annotator.config.keymaps.delete)

  MiniTest.expect.equality(store.global:get(a.id), nil)
end

T["setup"]["cfg.keymaps.delete keeps working after focus leaves and re-enters the explorer"] = function()
  -- regression: the global per-buffer BufEnter handler used to bind the
  -- generic action keymaps (including this same key) onto *every* buffer
  -- it saw, the explorer's own scratch buffer included — silently
  -- overwriting its dedicated delete_by_id binding the moment focus
  -- re-entered it (e.g. clicking into the window).
  local bufnr = make_buf("/tmp/annotator_expdel_g.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "still deletable after refocus"
  store.global:add(a)

  explorer.open(bufnr)
  -- leave the explorer window and come back, like a user clicking away and back
  vim.api.nvim_set_current_win(explorer.state.target_winid)
  vim.api.nvim_set_current_win(explorer.state.winid)

  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.body_first + 1, 0 })

  feed(annotator.config.keymaps.delete)

  MiniTest.expect.equality(store.global:get(a.id), nil)
end

T["setup"]["deleting one block via the explorer leaves a sibling block intact"] = function()
  local bufnr = make_buf("/tmp/annotator_expdel_f.lua")
  local relpath = model.relpath(bufnr)
  local a1 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a1.comment = "first"
  local a2 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 6, end_line = 6 } })
  a2.comment = "second"
  store.global:add(a1)
  store.global:add(a2)

  explorer.open(bufnr)
  local block1 = explorer.block_for(a1.id)
  local bounds1 = explorer.block_bounds(block1)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds1.header_line + 1, 0 })

  feed("dd")

  MiniTest.expect.equality(store.global:get(a1.id), nil)
  MiniTest.expect.equality(store.global:get(a2.id).comment, "second")
end

return T
