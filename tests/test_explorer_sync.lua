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
  local bounds = explorer.block_bounds(expected_block)
  MiniTest.expect.equality(vim.api.nvim_win_get_cursor(explorer.state.winid)[1], bounds.header_line + 1)
end

T["setup"]["main cursor move does not highlight an orphan even within its stale zone"] = function()
  local bufnr = make_buf("/tmp/annotator_sync_orphan.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 6, end_line = 6 } })
  a.comment = "orphaned"
  a.state = "orphan"
  store.global:add(a)

  explorer.open(bufnr)
  vim.api.nvim_set_current_win(explorer.state.target_winid)
  vim.api.nvim_win_set_cursor(explorer.state.target_winid, { 6, 0 })
  sync.on_main_cursor_moved(bufnr)

  -- no highlight should have been applied (nothing "found" at that line)
  local hl_ns = vim.api.nvim_create_namespace("annotator_explorer_highlight")
  local marks = vim.api.nvim_buf_get_extmarks(explorer.state.bufnr, hl_ns, 0, -1, {})
  MiniTest.expect.equality(#marks, 0)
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
  local bounds2 = explorer.block_bounds(block2)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds2.header_line + 1, 0 })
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
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_buf_set_lines(explorer.state.bufnr, bounds.body_first, bounds.body_first + 1, false, { "    edited text" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.body_first + 1, 0 })
  sync.on_explorer_text_changed()

  MiniTest.expect.equality(store.global:get(a.id).comment, "edited text")
end

T["setup"]["editing the title line (first line) updates the header's displayed title"] = function()
  local bufnr = make_buf("/tmp/annotator_sync_title.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "original title"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)
  vim.api.nvim_buf_set_lines(explorer.state.bufnr, bounds.body_first, bounds.body_first + 1, false, { "    NEW TITLE" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.body_first + 1, 0 })
  sync.on_explorer_text_changed()

  local marks = vim.api.nvim_buf_get_extmarks(explorer.state.bufnr, -1, 0, -1, { details = true })
  local virt_text
  for _, m in ipairs(marks) do
    if m[4].virt_text then virt_text = m[4].virt_text[1][1] end
  end
  MiniTest.expect.equality(virt_text, string.format("[NEW TITLE] %s:1,1", relpath))
end

T["setup"]["adding extra lines to a multi-line comment is not dropped"] = function()
  local bufnr = make_buf("/tmp/annotator_sync_multiline.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "line one"
  store.global:add(a)

  explorer.open(bufnr)
  local block = explorer.block_for(a.id)
  local bounds = explorer.block_bounds(block)
  vim.api.nvim_set_current_win(explorer.state.winid)
  -- insert two brand-new body lines after the single existing body line,
  -- growing the block beyond its originally-rendered extent
  vim.api.nvim_buf_set_lines(explorer.state.bufnr, bounds.body_first + 1, bounds.body_first + 1, false,
    { "    line two", "    line three" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds.body_first + 3, 0 })
  sync.on_explorer_text_changed()

  MiniTest.expect.equality(store.global:get(a.id).comment, "line one\nline two\nline three")
end

T["setup"]["growing one block's comment does not corrupt a later block"] = function()
  local bufnr = make_buf("/tmp/annotator_sync_multiblock.lua")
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
  vim.api.nvim_buf_set_lines(explorer.state.bufnr, bounds1.body_first + 1, bounds1.body_first + 1, false,
    { "    extra line for first" })
  vim.api.nvim_win_set_cursor(explorer.state.winid, { bounds1.body_first + 2, 0 })
  sync.on_explorer_text_changed()

  MiniTest.expect.equality(store.global:get(a1.id).comment, "first\nextra line for first")
  -- block2's body must still resolve correctly even though block1 grew by a line
  local block2 = explorer.block_for(a2.id)
  MiniTest.expect.equality(explorer.read_comment(block2), "second")
end

T["setup"]["switching to a different buffer retargets the explorer to it"] = function()
  local buf_a = make_buf("/tmp/annotator_sync_d1.lua")
  local relpath_a = model.relpath(buf_a)
  local a = model.new_annotation({ file = relpath_a, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "in buffer A"
  store.global:add(a)
  explorer.open(buf_a)
  MiniTest.expect.equality(explorer.state.target_bufnr, buf_a)

  local buf_b = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf_b, 0, -1, false, { "x", "y", "z" })
  vim.api.nvim_buf_set_name(buf_b, "/tmp/annotator_sync_d2.lua")
  local relpath_b = model.relpath(buf_b)
  local b = model.new_annotation({ file = relpath_b, type = "todo", zone = { start_line = 2, end_line = 2 } })
  b.comment = "in buffer B"
  store.global:add(b)

  vim.api.nvim_set_current_buf(buf_b)
  sync.on_any_buf_enter(buf_b)

  MiniTest.expect.equality(explorer.state.target_bufnr, buf_b)
  MiniTest.expect.equality(explorer.block_for(a.id), nil) -- no longer showing buffer A's annotations
  MiniTest.expect.equality(explorer.block_for(b.id) ~= nil, true)
end

T["setup"]["entering the explorer's own buffer does not retarget it"] = function()
  local bufnr = make_buf("/tmp/annotator_sync_e.lua")
  explorer.open(bufnr)
  local explorer_bufnr = explorer.state.bufnr

  sync.on_any_buf_enter(explorer_bufnr)

  MiniTest.expect.equality(explorer.state.target_bufnr, bufnr)
end

return T
