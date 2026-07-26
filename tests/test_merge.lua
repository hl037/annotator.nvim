local T = MiniTest.new_set()

local merge = require("annotator.merge")
local store_mod = require("annotator.store")
local model = require("annotator.model")

local function make(file, start_line, end_line, extra)
  local a = model.new_annotation({ file = file, type = "todo", zone = { start_line = start_line, end_line = end_line } })
  for k, v in pairs(extra or {}) do
    a[k] = v
  end
  return a
end

T["find_previous() picks nearest annotation ending at or before cursor"] = function()
  local store = store_mod.Store.new()
  store:add(make("f", 1, 2))
  local mid = store:add(make("f", 5, 6))
  store:add(make("f", 20, 22))
  local found = merge.find_previous(store, "f", 10)
  MiniTest.expect.equality(found.id, mid.id)
end

T["find_previous() returns nil when nothing qualifies"] = function()
  local store = store_mod.Store.new()
  store:add(make("f", 5, 6))
  MiniTest.expect.equality(merge.find_previous(store, "f", 2), nil)
end

T["find_next() picks nearest annotation starting at or after cursor"] = function()
  local store = store_mod.Store.new()
  store:add(make("f", 1, 2))
  local next_one = store:add(make("f", 8, 9))
  store:add(make("f", 30, 31))
  local found = merge.find_next(store, "f", 5)
  MiniTest.expect.equality(found.id, next_one.id)
end

T["find_next() returns nil when nothing qualifies"] = function()
  local store = store_mod.Store.new()
  store:add(make("f", 1, 2))
  MiniTest.expect.equality(merge.find_next(store, "f", 5), nil)
end

T["find_previous()/find_next() handle cursor exactly on a boundary"] = function()
  local store = store_mod.Store.new()
  local a = store:add(make("f", 3, 5))
  MiniTest.expect.equality(merge.find_previous(store, "f", 5).id, a.id)
  MiniTest.expect.equality(merge.find_next(store, "f", 3).id, a.id)
end

T["merge() unions zones"] = function()
  local acted = make("f", 5, 8, { type = "todo" })
  local other = make("f", 1, 6, { type = "question" })
  merge.merge(acted, other, "\n---\n")
  MiniTest.expect.equality(acted.zone, { start_line = 1, end_line = 8 })
end

T["merge() keeps acted's type"] = function()
  local acted = make("f", 5, 8, { type = "todo" })
  local other = make("f", 1, 6, { type = "question" })
  merge.merge(acted, other, "\n---\n")
  MiniTest.expect.equality(acted.type, "todo")
end

T["merge() concatenates comments with separator when both non-empty"] = function()
  local acted = make("f", 5, 8, { comment = "acted comment" })
  local other = make("f", 1, 6, { comment = "other comment" })
  merge.merge(acted, other, "\n---\n")
  MiniTest.expect.equality(acted.comment, "acted comment\n---\nother comment")
end

T["merge() does not discard either comment when one is empty"] = function()
  local acted = make("f", 5, 8, { comment = "" })
  local other = make("f", 1, 6, { comment = "only this" })
  merge.merge(acted, other, "\n---\n")
  MiniTest.expect.equality(acted.comment, "only this")

  local acted2 = make("f", 5, 8, { comment = "keep me" })
  local other2 = make("f", 1, 6, { comment = "" })
  merge.merge(acted2, other2, "\n---\n")
  MiniTest.expect.equality(acted2.comment, "keep me")
end

T["find_overlapping() detects intersecting zones, excludes self"] = function()
  local store = store_mod.Store.new()
  local a = store:add(make("f", 5, 10))
  local b = store:add(make("f", 8, 12))
  local found = merge.find_overlapping(store, "f", a.zone, a.id)
  MiniTest.expect.equality(found.id, b.id)
  MiniTest.expect.equality(merge.find_overlapping(store, "f", a.zone, a.id), b)
  MiniTest.expect.equality(merge.find_overlapping(store, "f", { start_line = 100, end_line = 101 }, a.id), nil)
end

return T
