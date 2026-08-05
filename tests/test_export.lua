local T = MiniTest.new_set()

local export = require("annotator.persist.export")
local store = require("annotator.store")
local model = require("annotator.model")

local function tmp_cfg(overrides)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  return vim.tbl_extend("force", {
    export_path = dir .. "/export.md",
    export_format = "markdown",
    export_types = nil,
  }, overrides or {})
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      store.global = store.Store.new()
      require("annotator.undo").clear()
    end,
  },
})

T["setup"]["exports all types by default, ids are referenceable"] = function()
  local cfg = tmp_cfg()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "fix this"
  local b = model.new_annotation({ file = "foo.lua", type = "question", zone = { start_line = 3, end_line = 3 } })
  b.comment = "why?"
  store.global:add(a)
  store.global:add(b)

  export.regenerate(cfg)
  local content = table.concat(vim.fn.readfile(cfg.export_path), "\n")
  MiniTest.expect.equality(content:find(a.id, 1, true) ~= nil, true)
  MiniTest.expect.equality(content:find(b.id, 1, true) ~= nil, true)
end

T["setup"]["config.export_types filters which annotations are exported"] = function()
  local cfg = tmp_cfg({ export_types = { "todo" } })
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  local b = model.new_annotation({ file = "foo.lua", type = "question", zone = { start_line = 3, end_line = 3 } })
  store.global:add(a)
  store.global:add(b)

  export.regenerate(cfg)
  local content = table.concat(vim.fn.readfile(cfg.export_path), "\n")
  MiniTest.expect.equality(content:find(a.id, 1, true) ~= nil, true)
  MiniTest.expect.equality(content:find(b.id, 1, true), nil)
end

T["setup"]["opts.types overrides config.export_types for a single call"] = function()
  local cfg = tmp_cfg({ export_types = { "todo" } })
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  local b = model.new_annotation({ file = "foo.lua", type = "question", zone = { start_line = 3, end_line = 3 } })
  store.global:add(a)
  store.global:add(b)

  export.regenerate(cfg, { types = { "question" } })
  local content = table.concat(vim.fn.readfile(cfg.export_path), "\n")
  MiniTest.expect.equality(content:find(a.id, 1, true), nil)
  MiniTest.expect.equality(content:find(b.id, 1, true) ~= nil, true)
end

return T
