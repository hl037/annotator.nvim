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
  a.comment, b.comment = "do it", "why?"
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
  a.comment, b.comment = "do it", "why?"
  store.global:add(a)
  store.global:add(b)

  export.regenerate(cfg, { types = { "question" } })
  local content = table.concat(vim.fn.readfile(cfg.export_path), "\n")
  MiniTest.expect.equality(content:find(a.id, 1, true), nil)
  MiniTest.expect.equality(content:find(b.id, 1, true) ~= nil, true)
end

T["setup"]["the header lists the allowed types (the configured ones)"] = function()
  local cfg = tmp_cfg()
  require("annotator.types").setup({ question = {}, handled = {} })
  export.regenerate(cfg)
  local lines = vim.fn.readfile(cfg.export_path)
  MiniTest.expect.equality(lines[1], "# Annotator export")
  MiniTest.expect.equality(lines[3]:find("`handled`, `question`", 1, true) ~= nil, true)
  require("annotator.types").setup({})
  export.regenerate(cfg)
  MiniTest.expect.equality(vim.fn.readfile(cfg.export_path)[3]:find("(none)", 1, true) ~= nil, true)
end

T["setup"]["only annotations with content, and not ending with an AI message, are exported"] = function()
  local cfg = tmp_cfg()
  local function add(comment, line)
    local a = model.new_annotation({ file = "foo.lua", type = "question", zone = { start_line = line, end_line = line } })
    a.comment = comment
    return store.global:add(a)
  end
  local empty = add("", 1)
  local blank = add("  \n ", 2)
  local asked = add("a question", 3)
  local answered = add("a question\n>>> an answer", 4)
  local replied = add("a question\n>>> an answer\n<<< and why?", 5)
  local reanswered = add("q\n>>> a\n<<< b\n>>> c", 6)

  export.regenerate(cfg)
  local content = table.concat(vim.fn.readfile(cfg.export_path), "\n")
  local function has(a) return content:find(a.id, 1, true) ~= nil end
  MiniTest.expect.equality(
    { has(empty), has(blank), has(asked), has(answered), has(replied), has(reanswered) },
    { false, false, true, false, true, false })
end

T["setup"]["the json export applies the same filter"] = function()
  local cfg = tmp_cfg({ export_format = "json" })
  local a = model.new_annotation({ file = "foo.lua", type = "question", zone = { start_line = 1, end_line = 1 } })
  a.comment = "q"
  local b = model.new_annotation({ file = "foo.lua", type = "question", zone = { start_line = 2, end_line = 2 } })
  b.comment = "q\n>>> a"
  store.global:add(a)
  store.global:add(b)

  export.regenerate(cfg)
  local lines = vim.fn.readfile(cfg.export_path)
  MiniTest.expect.equality(#lines, 1)
  MiniTest.expect.equality(vim.json.decode(lines[1]).id, a.id)
end

T["setup"]["a multi-line dialogue is exported verbatim, one line per item"] = function()
  local cfg = tmp_cfg()
  local a = model.new_annotation({ file = "foo.lua", type = "question", zone = { start_line = 1, end_line = 1 } })
  a.comment = "line one\nline two\n>>> answer one\nanswer two\n<<< and then?"
  store.global:add(a)

  export.regenerate(cfg)
  local lines = vim.fn.readfile(cfg.export_path)
  MiniTest.expect.equality(vim.list_slice(lines, 7), {
    string.format("## [%s] question (foo.lua:1-1)", a.id),
    "",
    "line one",
    "line two",
    ">>> answer one",
    "answer two",
    "<<< and then?",
    "",
  })
end

return T
