local T = MiniTest.new_set()

local anchor = require("annotator.anchor")
local criteria = require("annotator.anchor.criteria")

local function make_buf(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].filetype = "lua"
  return bufnr
end

local sample_lines = {
  "local function foo()",
  "  local a = 1",
  "  local b = 2",
  "  local c = 3",
  "  local d = 4",
  "  local e = 5",
  "  return a + b + c + d + e",
  "end",
  "",
  "local function bar()",
  "  local x = 9",
  "end",
}

T["grows until criterion satisfied, stays normal confidence"] = function()
  local bufnr = make_buf(sample_lines)
  local a = anchor.build(bufnr, { start_line = 3, end_line = 3 }, {
    criterion = "unique_bytes",
    criterion_opts = { min_unique_bytes = 12 },
    grow_step = 1,
  })
  MiniTest.expect.equality(a.confidence, "normal")
  MiniTest.expect.equality(#a.content < 6, true) -- didn't grow to the whole enclosing block (6 lines)
  local ub = criteria.get("unique_bytes")
  MiniTest.expect.equality(ub(a.content, { min_unique_bytes = 12 }), true)
end

T["zone_offset marks the original zone inside grown content"] = function()
  local bufnr = make_buf(sample_lines)
  local a = anchor.build(bufnr, { start_line = 3, end_line = 3 }, {
    criterion = "unique_bytes",
    criterion_opts = { min_unique_bytes = 12 },
    grow_step = 1,
  })
  local idx = a.zone_offset.start + 1 -- back to 1-indexed
  MiniTest.expect.equality(a.content[idx], "  local b = 2")
  MiniTest.expect.equality(a.zone_offset.start, a.zone_offset["end"])
end

T["stops at treesitter ceiling and marks low confidence when criterion never met"] = function()
  local bufnr = make_buf(sample_lines)
  local a = anchor.build(bufnr, { start_line = 11, end_line = 11 }, {
    criterion = "unique_bytes",
    criterion_opts = { min_unique_bytes = 1000 },
    grow_step = 1,
  })
  MiniTest.expect.equality(a.confidence, "low")
  -- falls back to the whole enclosing `bar` function (lines 10-12)
  MiniTest.expect.equality(a.content, { "local function bar()", "  local x = 9", "end" })
end

T["multi-line zone grows symmetrically by grow_step"] = function()
  local bufnr = make_buf(sample_lines)
  local a = anchor.build(bufnr, { start_line = 3, end_line = 4 }, {
    criterion = "unique_bytes",
    criterion_opts = { min_unique_bytes = 1 }, -- satisfied immediately, no growth needed
    grow_step = 1,
  })
  MiniTest.expect.equality(a.content, { "  local b = 2", "  local c = 3" })
  MiniTest.expect.equality(a.zone_offset, { start = 0, ["end"] = 1 })
end

T["custom criterion can be plugged in via the registry"] = function()
  criteria.register("always_true", function() return true end)
  local bufnr = make_buf(sample_lines)
  local a = anchor.build(bufnr, { start_line = 3, end_line = 3 }, {
    criterion = "always_true",
    criterion_opts = {},
    grow_step = 1,
  })
  MiniTest.expect.equality(a.content, { "  local b = 2" })
  MiniTest.expect.equality(a.confidence, "normal")
  criteria.registry["always_true"] = nil
end

return T
