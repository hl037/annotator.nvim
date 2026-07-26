local T = MiniTest.new_set()

local unique_bytes = require("annotator.anchor.criteria.unique_bytes")

T["not satisfied below threshold"] = function()
  -- "abcdefghij" = 10 distinct bytes, well under default 40
  MiniTest.expect.equality(unique_bytes({ "abcdefghij" }, { min_unique_bytes = 40 }), false)
end

T["satisfied at exactly the threshold"] = function()
  local chars = {}
  for i = 1, 40 do
    table.insert(chars, string.char(33 + i)) -- 40 distinct printable bytes
  end
  local line = table.concat(chars)
  MiniTest.expect.equality(unique_bytes({ line }, { min_unique_bytes = 40 }), true)
end

T["not satisfied at threshold minus one"] = function()
  local chars = {}
  for i = 1, 39 do
    table.insert(chars, string.char(33 + i))
  end
  local line = table.concat(chars)
  MiniTest.expect.equality(unique_bytes({ line }, { min_unique_bytes = 40 }), false)
end

T["counts distinct bytes across multiple lines, ignores duplicates"] = function()
  MiniTest.expect.equality(unique_bytes({ "aaaa", "aaaa" }, { min_unique_bytes = 2 }), false)
  MiniTest.expect.equality(unique_bytes({ "ab", "ba" }, { min_unique_bytes = 2 }), true)
end

T["defaults min_unique_bytes to 40 when opts empty"] = function()
  MiniTest.expect.equality(unique_bytes({ "short" }, {}), false)
end

return T
