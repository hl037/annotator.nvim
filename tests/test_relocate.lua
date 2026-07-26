local T = MiniTest.new_set()

local relocate = require("annotator.relocate")
local anchor = require("annotator.anchor")
local model = require("annotator.model")
local extmarks = require("annotator.extmarks")
local types = require("annotator.types")

local function make_buf(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].filetype = "lua"
  return bufnr
end

local original_lines = {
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
      types.setup({ todo = { hl = "AnnotatorRelocateTodo", shortcut = "t" } })
    end,
  },
})

T["setup"]["relocates successfully when the buffer shifted"] = function()
  local bufnr = make_buf(original_lines)
  local zone = { start_line = 3, end_line = 3 }
  local a = model.new_annotation({ file = "f", type = "todo", zone = zone })
  a.anchor = anchor.build(bufnr, zone, { criterion = "unique_bytes", criterion_opts = { min_unique_bytes = 8 }, grow_step = 1 })
  extmarks.attach(bufnr, a)

  -- simulate an external edit: two lines inserted above, buffer content
  -- otherwise identical (as if reloaded fresh, no live extmark tracking)
  extmarks.detach(a.id)
  local shifted = vim.list_extend({ "-- header 1", "-- header 2" }, original_lines)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, shifted)

  local ok = relocate.try_relocate(bufnr, a)
  MiniTest.expect.equality(ok, true)
  MiniTest.expect.equality(a.state, "active")
  MiniTest.expect.equality(a.zone, { start_line = zone.start_line + 2, end_line = zone.end_line + 2 })
end

T["setup"]["marks orphan when anchor content is missing entirely"] = function()
  local bufnr = make_buf(original_lines)
  local zone = { start_line = 3, end_line = 3 }
  local a = model.new_annotation({ file = "f", type = "todo", zone = zone })
  a.anchor = anchor.build(bufnr, zone, { criterion = "unique_bytes", criterion_opts = { min_unique_bytes = 8 }, grow_step = 1 })

  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "completely", "different", "content", "now" })
  local ok = relocate.try_relocate(bufnr, a)
  MiniTest.expect.equality(ok, false)
  MiniTest.expect.equality(a.state, "orphan")
end

T["setup"]["marks orphan when anchor content matches ambiguously"] = function()
  local bufnr = make_buf(original_lines)
  local zone = { start_line = 3, end_line = 3 }
  local a = model.new_annotation({ file = "f", type = "todo", zone = zone })
  a.anchor = anchor.build(bufnr, zone, { criterion = "unique_bytes", criterion_opts = { min_unique_bytes = 8 }, grow_step = 1 })

  local duplicated = vim.list_extend(vim.deepcopy(original_lines), original_lines)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, duplicated)
  local ok = relocate.try_relocate(bufnr, a)
  MiniTest.expect.equality(ok, false)
  MiniTest.expect.equality(a.state, "orphan")
end

return T
