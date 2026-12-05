-- "Monkey persona" tests: a user chaotically editing lines they aren't
-- supposed to touch (the header/separator lines, which only carry
-- decorative virt_text) rather than the indented comment body. Each of
-- these must be detected as structural corruption, surfaced as an error,
-- and reverted to the last valid rendered state without corrupting the
-- store.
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

---Capture whatever nvim_echo prints during `fn()`, restoring it after.
---@param fn fun()
---@return string[] messages
local function capture_echo(fn)
  local messages = {}
  local orig_echo = vim.api.nvim_echo
  vim.api.nvim_echo = function(chunks, ...)
    table.insert(messages, chunks[1][1])
  end
  local ok, err = pcall(fn)
  vim.api.nvim_echo = orig_echo
  if not ok then error(err) end
  return messages
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({ explorer = { auto_open = false } }) -- these tests manage the explorer window explicitly
      annotator.activate() -- the lazy plugin: switch it on, these tests exercise its live behavior
      store.global = store.Store.new()
      require("annotator.undo").clear()
    end,
    post_case = function()
      explorer.close()
    end,
  },
})

T["setup"]["typing into the header line is rejected and reverted"] = function()
  local bufnr = make_buf("/tmp/annotator_monkey_a.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "untouched comment"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)

  -- monkey mashes text directly onto the (supposedly blank) header line
  vim.api.nvim_buf_set_lines(explorer.state.bufnr, bounds.header_line, bounds.header_line + 1, false, { "asdkjfh garbage" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.header_line + 1, 0 })

  local messages = capture_echo(function()
    sync.on_explorer_text_changed()
  end)

  MiniTest.expect.equality(#messages > 0, true)
  MiniTest.expect.equality(messages[1]:find("reverting", 1, true) ~= nil, true)
  MiniTest.expect.equality(store.global:get(a.id).comment, "untouched comment")
  -- the explorer was re-rendered: header line is blank again
  MiniTest.expect.equality(vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, 1, false)[1], "")
end

T["setup"]["typing into the separator line is rejected and reverted"] = function()
  local bufnr = make_buf("/tmp/annotator_monkey_b.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "untouched comment"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)

  vim.api.nvim_buf_set_lines(explorer.state.bufnr, bounds.sep_line, bounds.sep_line + 1, false, { "monkey typed here too" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.sep_line + 1, 0 })

  local messages = capture_echo(function()
    sync.on_explorer_text_changed()
  end)

  MiniTest.expect.equality(#messages > 0, true)
  MiniTest.expect.equality(store.global:get(a.id).comment, "untouched comment")
end

T["setup"]["deleting the header line entirely is rejected and reverted"] = function()
  local bufnr = make_buf("/tmp/annotator_monkey_c.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "untouched comment"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)

  -- `dd`-style: remove the header line outright, shifting everything up
  vim.api.nvim_buf_set_lines(explorer.state.bufnr, bounds.header_line, bounds.header_line + 1, false, {})
  vim.api.nvim_win_set_cursor(explorer.state.winid, { 1, 0 })

  local messages = capture_echo(function()
    sync.on_explorer_text_changed()
  end)

  MiniTest.expect.equality(#messages > 0, true)
  MiniTest.expect.equality(store.global:get(a.id).comment, "untouched comment")
end

T["setup"]["deleting the separator line entirely is rejected and reverted"] = function()
  local bufnr = make_buf("/tmp/annotator_monkey_d.lua")
  local relpath = model.relpath(bufnr)
  local a1 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a1.comment = "first untouched"
  local a2 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 6, end_line = 6 } })
  a2.comment = "second untouched"
  store.global:add(a1)
  store.global:add(a2)

  explorer.open(bufnr)
  local block1 = explorer.block_for(a1.id)
  local bounds1 = explorer.block_bounds(block1)
  vim.api.nvim_set_current_win(explorer.state.winid)

  vim.api.nvim_buf_set_lines(explorer.state.bufnr, bounds1.sep_line, bounds1.sep_line + 1, false, {})
  vim.api.nvim_win_set_cursor(explorer.state.winid, { 1, 0 })

  local messages = capture_echo(function()
    sync.on_explorer_text_changed()
  end)

  MiniTest.expect.equality(#messages > 0, true)
  -- neither annotation's comment was corrupted by the chaos
  MiniTest.expect.equality(store.global:get(a1.id).comment, "first untouched")
  MiniTest.expect.equality(store.global:get(a2.id).comment, "second untouched")
end

T["setup"]["corrupting one block's header does not leak into a sibling block's comment"] = function()
  local bufnr = make_buf("/tmp/annotator_monkey_e.lua")
  local relpath = model.relpath(bufnr)
  local a1 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a1.comment = "first"
  local a2 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 6, end_line = 6 } })
  a2.comment = "second"
  store.global:add(a1)
  store.global:add(a2)

  explorer.open(bufnr)
  local block2 = explorer.block_for(a2.id)
  local bounds2 = explorer.block_bounds(block2)
  vim.api.nvim_set_current_win(explorer.state.winid)

  vim.api.nvim_buf_set_lines(explorer.state.bufnr, bounds2.header_line, bounds2.header_line + 1, false, { "chaos" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds2.header_line + 1, 0 })

  capture_echo(function()
    sync.on_explorer_text_changed()
  end)

  MiniTest.expect.equality(store.global:get(a1.id).comment, "first")
  MiniTest.expect.equality(store.global:get(a2.id).comment, "second")
end

T["setup"]["a legitimate body edit still works normally (monkey behavior is the exception, not the rule)"] = function()
  local bufnr = make_buf("/tmp/annotator_monkey_f.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "original"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)

  vim.api.nvim_buf_set_lines(explorer.state.bufnr, bounds.body_first, bounds.body_first + 1, false, { "    edited normally" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.body_first + 1, 0 })

  local messages = capture_echo(function()
    sync.on_explorer_text_changed()
  end)

  MiniTest.expect.equality(#messages, 0) -- no error for a legitimate edit
  MiniTest.expect.equality(store.global:get(a.id).comment, "edited normally")
end

return T
