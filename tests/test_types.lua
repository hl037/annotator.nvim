local T = MiniTest.new_set()

local types = require("annotator.types")

T["no name, no def: no highlight group at all"] = function()
  types.setup({ foo = {} })
  MiniTest.expect.equality(types.get("foo").hl, nil)
end

T["name only (string), no def: used as-is, not declared"] = function()
  -- reference a group we know is NOT defined; if types.lua declared it,
  -- nvim_get_hl would return a non-empty table
  local group = "AnnotatorTestUndeclaredGroupXYZ"
  types.setup({ foo = { hl = group } })
  MiniTest.expect.equality(types.get("foo").hl, group)
  MiniTest.expect.equality(vim.tbl_isempty(vim.api.nvim_get_hl(0, { name = group })), true)
end

T["def only (table, no name): group name auto-generated from the type key"] = function()
  types.setup({ reviewed = { hl = { bg = "#003300" } } })
  local hl = types.get("reviewed").hl
  MiniTest.expect.equality(hl, "AnnotatorReviewed")
  local def = vim.api.nvim_get_hl(0, { name = hl })
  MiniTest.expect.equality(def.bg, tonumber("003300", 16))
end

T["def only: auto-generated name is PascalCase from a snake_case key"] = function()
  types.setup({ to_change = { hl = { bg = "#550000" } } })
  MiniTest.expect.equality(types.get("to_change").hl, "AnnotatorToChange")
end

T["name and def (table with `name`): declares that exact group"] = function()
  types.setup({ foo = { hl = { name = "MyCustomGroup", bg = "#112233" } } })
  MiniTest.expect.equality(types.get("foo").hl, "MyCustomGroup")
  local def = vim.api.nvim_get_hl(0, { name = "MyCustomGroup" })
  MiniTest.expect.equality(def.bg, tonumber("112233", 16))
end

T["shortcut and keymap are carried through into the registry"] = function()
  types.setup({ foo = { shortcut = "f", keymap = "<leader>af" } })
  local def = types.get("foo")
  MiniTest.expect.equality(def.shortcut, "f")
  MiniTest.expect.equality(def.keymap, "<leader>af")
end

T["setup() replaces the registry wholesale (no leftovers from a previous setup)"] = function()
  types.setup({ a = { shortcut = "a" } })
  types.setup({ b = { shortcut = "b" } })
  MiniTest.expect.equality(types.get("a"), nil)
  MiniTest.expect.equality(types.get("b").shortcut, "b")
end

T["list() returns registered types sorted by name"] = function()
  types.setup({ zeta = {}, alpha = {}, mid = {} })
  local names = {}
  for _, t in ipairs(types.list()) do
    table.insert(names, t.name)
  end
  MiniTest.expect.equality(names, { "alpha", "mid", "zeta" })
end

return T
