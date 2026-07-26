local T = MiniTest.new_set()

T["merge() returns a copy of defaults when given nil"] = function()
  local config = require("annotator.config")
  local merged = config.merge(nil)
  MiniTest.expect.equality(merged.anchor.criterion, "unique_bytes")
  MiniTest.expect.equality(merged.store.debounce_ms, 300)
end

T["merge() deep-merges without clobbering sibling keys"] = function()
  local config = require("annotator.config")
  local merged = config.merge({ types = { todo = { hl = "MyTodo" } } })
  -- overridden field
  MiniTest.expect.equality(merged.types.todo.hl, "MyTodo")
  -- sibling field on the same type survives (shortcut not overridden)
  MiniTest.expect.equality(merged.types.todo.shortcut, "t")
  -- sibling type entirely untouched
  MiniTest.expect.equality(merged.types.question.hl, "AnnotatorQuestion")
end

T["merge() does not mutate M.defaults"] = function()
  local config = require("annotator.config")
  config.merge({ store = { debounce_ms = 9999 } })
  MiniTest.expect.equality(config.defaults.store.debounce_ms, 300)
end

return T
