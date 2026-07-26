local T = MiniTest.new_set()

T["new_id() produces unique ids across many calls"] = function()
  local model = require("annotator.model")
  local seen = {}
  for _ = 1, 500 do
    local id = model.new_id()
    MiniTest.expect.equality(seen[id], nil)
    seen[id] = true
  end
end

T["new_annotation() fills defaults"] = function()
  local model = require("annotator.model")
  local a = model.new_annotation({
    file = "foo.lua",
    type = "todo",
    zone = { start_line = 1, end_line = 3 },
  })
  MiniTest.expect.equality(a.state, "active")
  MiniTest.expect.equality(a.comment, "")
  MiniTest.expect.equality(a.zone.start_line, 1)
  MiniTest.expect.equality(a.zone.end_line, 3)
  MiniTest.expect.equality(a.anchor, nil)
  MiniTest.expect.equality(type(a.id), "string")
  MiniTest.expect.equality(a.created_at, a.updated_at)
end

return T
