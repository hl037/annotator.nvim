local T = MiniTest.new_set()

T["merge() returns a copy of defaults when given nil"] = function()
  local config = require("annotator.config")
  local merged = config.merge(nil)
  MiniTest.expect.equality(merged.anchor.criterion, "unique_bytes")
  MiniTest.expect.equality(merged.store.debounce_ms, 300)
end

T["merge() ships no default types or keymaps"] = function()
  local config = require("annotator.config")
  local merged = config.merge(nil)
  MiniTest.expect.equality(merged.types, {})
  MiniTest.expect.equality(merged.keymaps, {})
end

T["merge() deep-merges without clobbering sibling keys"] = function()
  local config = require("annotator.config")
  local merged = config.merge({ store = { debounce_ms = 9999 } })
  -- overridden field
  MiniTest.expect.equality(merged.store.debounce_ms, 9999)
  -- sibling field on the same sub-table survives untouched
  MiniTest.expect.equality(merged.store.export_format, "markdown")
  -- sibling top-level table entirely untouched
  MiniTest.expect.equality(merged.anchor.criterion, "unique_bytes")
end

T["merge() lets a user add their own type without any defaults to merge against"] = function()
  local config = require("annotator.config")
  local merged = config.merge({ types = { fixme = { hl = "MyFixme", shortcut = "f" } } })
  MiniTest.expect.equality(merged.types.fixme.hl, "MyFixme")
  MiniTest.expect.equality(merged.types.fixme.shortcut, "f")
end

T["merge() does not mutate M.defaults"] = function()
  local config = require("annotator.config")
  config.merge({ store = { debounce_ms = 9999 } })
  MiniTest.expect.equality(config.defaults.store.debounce_ms, 300)
end

return T
