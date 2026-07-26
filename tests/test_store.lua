local T = MiniTest.new_set()

local function make(file, start_line, end_line, type_)
  local model = require("annotator.model")
  return model.new_annotation({ file = file, type = type_ or "todo", zone = { start_line = start_line, end_line = end_line } })
end

T["add()/get()/for_file() basic flow"] = function()
  local store = require("annotator.store").Store.new()
  local a = make("foo.lua", 10, 12)
  store:add(a)
  MiniTest.expect.equality(store:get(a.id), a)
  MiniTest.expect.equality(#store:for_file("foo.lua"), 1)
  MiniTest.expect.equality(store:for_file("bar.lua"), {})
end

T["for_file() is sorted by start_line"] = function()
  local store = require("annotator.store").Store.new()
  store:add(make("foo.lua", 20, 22))
  store:add(make("foo.lua", 5, 7))
  store:add(make("foo.lua", 12, 14))
  local list = store:for_file("foo.lua")
  MiniTest.expect.equality(list[1].zone.start_line, 5)
  MiniTest.expect.equality(list[2].zone.start_line, 12)
  MiniTest.expect.equality(list[3].zone.start_line, 20)
end

T["remove() cleans up both indices"] = function()
  local store = require("annotator.store").Store.new()
  local a = store:add(make("foo.lua", 1, 2))
  local b = store:add(make("foo.lua", 5, 6))
  store:remove(a.id)
  MiniTest.expect.equality(store:get(a.id), nil)
  MiniTest.expect.equality(#store:for_file("foo.lua"), 1)
  MiniTest.expect.equality(store:for_file("foo.lua")[1].id, b.id)
end

T["remove() drops the file entry once empty"] = function()
  local store = require("annotator.store").Store.new()
  local a = store:add(make("foo.lua", 1, 2))
  store:remove(a.id)
  MiniTest.expect.equality(store:all_by_file()["foo.lua"], nil)
end

T["update_comment() and set_state() bump updated_at"] = function()
  local store = require("annotator.store").Store.new()
  local a = store:add(make("foo.lua", 1, 2))
  a.updated_at = 0
  store:update_comment(a.id, "hello")
  MiniTest.expect.equality(a.comment, "hello")
  MiniTest.expect.equality(a.updated_at > 0, true)

  a.updated_at = 0
  store:set_state(a.id, "handled")
  MiniTest.expect.equality(a.state, "handled")
  MiniTest.expect.equality(a.updated_at > 0, true)
end

T["add() regenerates id on collision"] = function()
  local model = require("annotator.model")
  local store = require("annotator.store").Store.new()
  local a = make("foo.lua", 1, 2)
  local b = make("foo.lua", 5, 6)
  b.id = a.id -- force collision
  store:add(a)
  store:add(b)
  MiniTest.expect.equality(a.id ~= b.id, true)
  MiniTest.expect.equality(store:get(a.id), a)
  MiniTest.expect.equality(store:get(b.id), b)
end

return T
