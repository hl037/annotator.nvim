local T = MiniTest.new_set()

local extmarks = require("annotator.extmarks")
local model = require("annotator.model")
local types = require("annotator.types")

local function make_buf(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  return bufnr
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      types.setup({ todo = { hl = "AnnotatorTestTodo", shortcut = "t" } })
    end,
  },
})

T["setup"]["attach() creates an extmark spanning the zone"] = function()
  local bufnr = make_buf({ "one", "two", "three", "four" })
  local a = model.new_annotation({ file = "f", type = "todo", zone = { start_line = 2, end_line = 3 } })
  extmarks.attach(bufnr, a)
  local zone = extmarks.current_zone(a.id)
  MiniTest.expect.equality(zone, { start_line = 2, end_line = 3 })
end

T["setup"]["detach() removes the extmark"] = function()
  local bufnr = make_buf({ "one", "two", "three" })
  local a = model.new_annotation({ file = "f", type = "todo", zone = { start_line = 1, end_line = 1 } })
  extmarks.attach(bufnr, a)
  extmarks.detach(a.id)
  MiniTest.expect.equality(extmarks.current_zone(a.id), nil)
end

T["setup"]["extmark shifts when lines are inserted above it"] = function()
  local bufnr = make_buf({ "one", "two", "three", "four" })
  local a = model.new_annotation({ file = "f", type = "todo", zone = { start_line = 3, end_line = 3 } })
  extmarks.attach(bufnr, a)
  vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { "NEW1", "NEW2" })
  local zone = extmarks.current_zone(a.id)
  MiniTest.expect.equality(zone, { start_line = 5, end_line = 5 })
end

T["setup"]["reattach() moves the extmark to the annotation's current zone"] = function()
  local bufnr = make_buf({ "one", "two", "three", "four", "five" })
  local a = model.new_annotation({ file = "f", type = "todo", zone = { start_line = 1, end_line = 1 } })
  extmarks.attach(bufnr, a)
  a.zone = { start_line = 3, end_line = 4 }
  extmarks.reattach(bufnr, a)
  MiniTest.expect.equality(extmarks.current_zone(a.id), { start_line = 3, end_line = 4 })
end

T["setup"]["sync_zone_from_extmark() updates annotation.zone in place"] = function()
  local bufnr = make_buf({ "one", "two", "three" })
  local a = model.new_annotation({ file = "f", type = "todo", zone = { start_line = 2, end_line = 2 } })
  extmarks.attach(bufnr, a)
  vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { "NEW" })
  extmarks.sync_zone_from_extmark(a)
  MiniTest.expect.equality(a.zone, { start_line = 3, end_line = 3 })
end

T["setup"]["survives an in-place same-line-count replace of its own line (start/end must not cross)"] = function()
  local bufnr = make_buf({ "one", "two", "three", "four" })
  local a = model.new_annotation({ file = "f", type = "todo", zone = { start_line = 2, end_line = 2 } })
  extmarks.attach(bufnr, a)
  -- replaces line 2 in place with different text, same line count: under
  -- Neovim's default extmark gravity this used to make start/end cross
  -- (a real regression this exact scenario caught)
  vim.api.nvim_buf_set_lines(bufnr, 1, 2, false, { "TWO-REPLACED" })
  local zone = extmarks.current_zone(a.id)
  MiniTest.expect.equality(zone, { start_line = 2, end_line = 2 })
  MiniTest.expect.equality(zone.start_line <= zone.end_line, true)
end

T["setup"]["survives an in-place multi-line replace within a multi-line zone"] = function()
  local bufnr = make_buf({ "one", "two", "three", "four", "five" })
  local a = model.new_annotation({ file = "f", type = "todo", zone = { start_line = 2, end_line = 4 } })
  extmarks.attach(bufnr, a)
  vim.api.nvim_buf_set_lines(bufnr, 1, 4, false, { "TWO-R", "THREE-R", "FOUR-R" })
  local zone = extmarks.current_zone(a.id)
  MiniTest.expect.equality(zone, { start_line = 2, end_line = 4 })
end

return T
