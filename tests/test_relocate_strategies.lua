local T = MiniTest.new_set()

local strategies = require("annotator.relocate_strategies")
local exact = strategies.get("exact")
local line_similarity = strategies.get("line_similarity")

local function make_anchor(content, zone_offset)
  return { content = content, zone_offset = zone_offset or { start = 0, ["end"] = #content - 1 } }
end

T["registry"] = MiniTest.new_set()

T["registry"]["exact and line_similarity are registered by default"] = function()
  MiniTest.expect.equality(type(exact), "function")
  MiniTest.expect.equality(type(line_similarity), "function")
end

T["registry"]["register()/get() round-trip a custom strategy"] = function()
  local called_with
  strategies.register("dummy", function(anchor, buf_lines, opts)
    called_with = { anchor = anchor, buf_lines = buf_lines, opts = opts }
    return nil
  end)
  strategies.get("dummy")(make_anchor({ "x" }), { "x" }, { foo = "bar" })
  MiniTest.expect.equality(called_with.opts.foo, "bar")
  strategies.registry["dummy"] = nil
end

T["exact"] = MiniTest.new_set()

T["exact"]["finds a unique verbatim match, applies zone_offset"] = function()
  local a = make_anchor({ "one", "two", "three" }, { start = 1, ["end"] = 1 })
  local buf = { "zero", "one", "two", "three", "four" }
  MiniTest.expect.equality(exact(a, buf, {}), { start_line = 3, end_line = 3 })
end

T["exact"]["returns nil when not found"] = function()
  local a = make_anchor({ "one", "two" })
  MiniTest.expect.equality(exact(a, { "x", "y" }, {}), nil)
end

T["exact"]["returns nil when found more than once"] = function()
  local a = make_anchor({ "one", "two" })
  MiniTest.expect.equality(exact(a, { "one", "two", "one", "two" }, {}), nil)
end

T["line_similarity"] = MiniTest.new_set()

T["line_similarity"]["matches when only one line has a small in-line edit"] = function()
  -- mirrors the real case that started this: one line gained an argument
  local a = make_anchor({
    "  }",
    "  extCfg := extensions.DefaultConfig()",
    "  fields, err = cliqueguard.FieldsWithRoleAreaMap(fields, cfg, &extCfg)",
    "  if err != nil {",
    "    return err",
    "  }",
    "",
    "  kp, err := pki.NewKeyPair(algo)",
  }, { start = 2, ["end"] = 5 })

  local buf = {
    "func foo() {",
    "  }",
    "  extCfg := extensions.DefaultConfig()",
    "  fields, err = cliqueguard.FieldsWithRoleAreaMap(fields, cfg, &extCfg)",
    "  if err != nil {",
    "    return err",
    "  }",
    "",
    "  kp, err := pki.NewKeyPair(algo, keyParams)", -- the one line that changed
  }

  local zone = line_similarity(a, buf, {})
  MiniTest.expect.equality(zone ~= nil, true)
  -- window starts at buf index 2 (1-indexed), zone_offset picks lines 3..6
  MiniTest.expect.equality(zone, { start_line = 4, end_line = 7 })
end

T["line_similarity"]["returns nil when the buffer is shorter than the anchor window"] = function()
  local a = make_anchor({ "one", "two", "three" })
  MiniTest.expect.equality(line_similarity(a, { "one", "two" }, {}), nil)
end

T["line_similarity"]["rejects a best match below min_similarity"] = function()
  local a = make_anchor({ "abcdefgh", "ijklmnop" })
  local buf = { "totally", "unrelated", "content", "here" }
  MiniTest.expect.equality(line_similarity(a, buf, { min_similarity = 0.75 }), nil)
end

T["line_similarity"]["rejects when two windows are too close to call (ambiguous)"] = function()
  local a = make_anchor({ "same", "same" })
  local buf = { "same", "same", "same", "same" } -- two perfect, equally-good windows
  MiniTest.expect.equality(line_similarity(a, buf, { min_margin = 0.1 }), nil)
end

T["line_similarity"]["picks the clearly better of two candidates"] = function()
  local a = make_anchor({ "hello world", "second line" })
  local buf = {
    "hello world", "second line", -- exact match, window 0
    "xxxxxxxxxxx", "yyyyyyyyyyy", -- unrelated, window 2
  }
  MiniTest.expect.equality(line_similarity(a, buf, {}), { start_line = 1, end_line = 2 })
end

return T
