local T = MiniTest.new_set()

local explorer = require("annotator.explorer")
local store = require("annotator.store")
local model = require("annotator.model")
local annotator = require("annotator")

local function make_buf(name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "one", "two", "three", "four", "five", "six" })
  vim.api.nvim_buf_set_name(bufnr, name)
  vim.api.nvim_set_current_buf(bufnr)
  return bufnr
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      annotator.setup({ explorer = { auto_open = false } }) -- these tests manage the explorer window explicitly
      store.global = store.Store.new()
      require("annotator.undo").clear()
    end,
    post_case = function()
      explorer.close()
    end,
  },
})

T["setup"]["render() produces header virt text and indented body per annotation"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_a.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 2, end_line = 3 } })
  a.comment = "My title\nmore detail"
  store.global:add(a)

  explorer.open(bufnr)
  MiniTest.expect.equality(explorer.is_open(), true)

  local buflines = vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false)
  -- header line is blank in the real buffer (decorated via virtual text)
  MiniTest.expect.equality(buflines[1], "")
  MiniTest.expect.equality(buflines[2], "    My title")
  MiniTest.expect.equality(buflines[3], "    more detail")
  MiniTest.expect.equality(buflines[4], "")

  local marks = vim.api.nvim_buf_get_extmarks(explorer.state.bufnr, -1, 0, -1, { details = true })
  MiniTest.expect.equality(#marks, 1)
  local virt_text = marks[1][4].virt_text[1][1]
  MiniTest.expect.equality(virt_text, string.format("[My title] %s:2,3", relpath))
end

T["setup"]["render() lists multiple annotations in start_line order"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_b.lua")
  local relpath = model.relpath(bufnr)
  local a1 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 5, end_line = 5 } })
  a1.comment = "second"
  local a2 = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 1, end_line = 1 } })
  a2.comment = "first"
  store.global:add(a1)
  store.global:add(a2)

  explorer.open(bufnr)
  local buflines = vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false)
  MiniTest.expect.equality(buflines[2], "    first")
  MiniTest.expect.equality(buflines[5], "    second")
end

T["setup"]["render() marks an orphan annotation's header with the orphan hl and a text badge"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_orphan.lua")
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 2, end_line = 3 } })
  a.comment = "lost annotation"
  a.state = "orphan"
  store.global:add(a)

  explorer.open(bufnr)
  local marks = vim.api.nvim_buf_get_extmarks(explorer.state.bufnr, -1, 0, -1, { details = true })
  MiniTest.expect.equality(#marks, 1)
  local chunk = marks[1][4].virt_text[1]
  MiniTest.expect.equality(chunk[1]:find("[ORPHAN]", 1, true) ~= nil, true)
  MiniTest.expect.equality(chunk[1]:find("lost annotation", 1, true) ~= nil, true)
  MiniTest.expect.equality(chunk[2], annotator.config.orphan.hl)
  MiniTest.expect.equality(chunk[2] ~= "Comment", true)
end

T["setup"]["toggle() opens then closes"] = function()
  local bufnr = make_buf("/tmp/annotator_explorer_c.lua")
  explorer.toggle(bufnr)
  MiniTest.expect.equality(explorer.is_open(), true)
  explorer.toggle(bufnr)
  MiniTest.expect.equality(explorer.is_open(), false)
end

return T
