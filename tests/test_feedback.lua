local T = MiniTest.new_set()

local feedback = require("annotator.persist.feedback")
local export = require("annotator.persist.export")
local store = require("annotator.store")
local model = require("annotator.model")
local undo = require("annotator.undo")

local function tmp_cfg()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  return {
    path = dir .. "/store.json",
    export_path = dir .. "/export.md",
    export_format = "markdown",
    export_types = nil,
    debounce_ms = 300,
  }
end

local function add(type_, comment, line)
  local a = model.new_annotation({ file = "foo.lua", type = type_ or "question",
    zone = { start_line = line or 1, end_line = line or 1 } })
  a.comment = comment or "why?"
  a.updated_at = 0
  return store.global:add(a)
end

---Export, then let "the agent" append `extra` lines at the end of the file.
local function export_and_append(cfg, extra)
  export.regenerate(cfg)
  local lines = vim.fn.readfile(cfg.export_path)
  vim.list_extend(lines, extra)
  vim.fn.writefile(lines, cfg.export_path)
end

---Run `fn` collecting the WARN notifications it emits.
local function warnings(fn)
  local warned = {}
  local orig_notify = vim.notify
  vim.notify = function(msg, level) if level == vim.log.levels.WARN then table.insert(warned, msg) end end
  local ok, err = pcall(fn)
  vim.notify = orig_notify
  assert(ok, err)
  return warned
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      store.global = store.Store.new()
      undo.clear()
      require("annotator.types").setup({ question = {}, to_change = {}, handled = {}, dismissed = {} })
    end,
  },
})

T["setup"]["appends the agent's >>> block to the dialogue and keeps the type"] = function()
  local cfg = tmp_cfg()
  local a = add("question")
  export_and_append(cfg, { ">>> because", "of reasons", "" })

  MiniTest.expect.equality(feedback.apply(cfg), 1)
  MiniTest.expect.equality(store.global:get(a.id).comment, "why?\n>>> because\nof reasons")
  MiniTest.expect.equality(store.global:get(a.id).type, "question")
  MiniTest.expect.equality(store.global:get(a.id).updated_at > 0, true)
end

T["setup"]["a dialogue continues: the answer lands after the user's <<< block"] = function()
  local cfg = tmp_cfg()
  local a = add("question", "why?\n>>> because\n<<< and then?")
  export_and_append(cfg, { ">>> then this" })

  MiniTest.expect.equality(feedback.apply(cfg), 1)
  MiniTest.expect.equality(store.global:get(a.id).comment, "why?\n>>> because\n<<< and then?\n>>> then this")
end

T["setup"]["[TYPE] transitions the type, with or without a message"] = function()
  local cfg = tmp_cfg()
  local a = add("to_change")
  export_and_append(cfg, { ">>> done", "[TYPE]: handled" })
  MiniTest.expect.equality(feedback.apply(cfg), 1)
  MiniTest.expect.equality(store.global:get(a.id).type, "handled")
  MiniTest.expect.equality(store.global:get(a.id).comment, "why?\n>>> done")

  local b = add("to_change", "other", 4)
  export_and_append(cfg, { "[TYPE]: dismissed" })
  feedback.apply(cfg)
  MiniTest.expect.equality(store.global:get(b.id).type, "dismissed")
  MiniTest.expect.equality(store.global:get(b.id).comment, "other")
end

T["setup"]["a type that is not allowed is rejected with a warning, the message is kept"] = function()
  local cfg = tmp_cfg()
  local a = add("question")
  export_and_append(cfg, { ">>> hmm", "[TYPE]: bogus" })

  local applied
  local warned = warnings(function() applied = feedback.apply(cfg) end)

  MiniTest.expect.equality(#warned, 1)
  MiniTest.expect.equality(applied, 1)
  MiniTest.expect.equality(store.global:get(a.id).type, "question")
  MiniTest.expect.equality(store.global:get(a.id).comment, "why?\n>>> hmm")
end

T["setup"]["text added without a >>> marker is refused loudly"] = function()
  local cfg = tmp_cfg()
  local a = add("question")
  export_and_append(cfg, { "just some words" })

  local applied
  local warned = warnings(function() applied = feedback.apply(cfg) end)

  MiniTest.expect.equality(applied, 0)
  MiniTest.expect.equality(#warned, 1)
  MiniTest.expect.equality(warned[1]:find(">>>", 1, true) ~= nil, true)
  MiniTest.expect.equality(store.global:get(a.id).comment, "why?")
end

T["setup"]["the agent can't write the user's <<< blocks"] = function()
  local cfg = tmp_cfg()
  local a = add("question")
  export_and_append(cfg, { ">>> fine", "<<< faking the user" })

  local warned = warnings(function() feedback.apply(cfg) end)
  MiniTest.expect.equality(#warned, 1)
  MiniTest.expect.equality(store.global:get(a.id).comment, "why?")
end

T["setup"]["a dialogue edited since the export is refused loudly; one the user merely extended is not"] = function()
  local cfg = tmp_cfg()
  local a = add("question", "original")
  export_and_append(cfg, { ">>> answer" })

  store.global:update_comment(a.id, "edited meanwhile")
  local warned = warnings(function() MiniTest.expect.equality(feedback.apply(cfg), 0) end)
  MiniTest.expect.equality(#warned, 1)
  MiniTest.expect.equality(store.global:get(a.id).comment, "edited meanwhile")

  -- the export file is older than the dialogue (already imported, user went on): silent no-op
  store.global:update_comment(a.id, "original\n>>> answer\n<<< and?")
  warned = warnings(function() MiniTest.expect.equality(feedback.apply(cfg), 0) end)
  MiniTest.expect.equality(#warned, 0)
end

T["setup"]["only the section it is written in is changed"] = function()
  local cfg = tmp_cfg()
  local a = add("question", "first")
  local b = add("question", "second", 5)
  export.regenerate(cfg)
  local lines = vim.fn.readfile(cfg.export_path)
  -- insert an answer right under a's comment, before b's header
  for i, l in ipairs(lines) do
    if l:find(b.id, 1, true) then
      table.insert(lines, i, ">>> for a only")
      table.insert(lines, i + 1, "")
      break
    end
  end
  vim.fn.writefile(lines, cfg.export_path)

  MiniTest.expect.equality(feedback.apply(cfg), 1)
  MiniTest.expect.equality(store.global:get(a.id).comment, "first\n>>> for a only")
  MiniTest.expect.equality(store.global:get(b.id).comment, "second")
end

T["setup"]["is idempotent and leaves the file in place"] = function()
  local cfg = tmp_cfg()
  add("question")
  export_and_append(cfg, { ">>> once" })

  MiniTest.expect.equality(feedback.apply(cfg), 1)
  MiniTest.expect.equality(vim.fn.filereadable(cfg.export_path), 1)
  MiniTest.expect.equality(feedback.apply(cfg), 0)
  MiniTest.expect.equality(#undo._undo_stack, 1)
end

T["setup"]["apply also reports how many answers it found, applied or already up to date"] = function()
  local cfg = tmp_cfg()
  add("question")
  export_and_append(cfg, { ">>> x" })
  local applied, found = feedback.apply(cfg)
  MiniTest.expect.equality({ applied, found }, { 1, 1 })
  applied, found = feedback.apply(cfg)
  MiniTest.expect.equality({ applied, found }, { 0, 1 })
end

T["setup"]["unknown id warns without erroring and does not block the others"] = function()
  local cfg = tmp_cfg()
  local a = add("question")
  export_and_append(cfg, { ">>> ok" })
  local lines = vim.fn.readfile(cfg.export_path)
  table.insert(lines, 1, "## [a_doesnotexist] question (foo.lua:9-9)")
  table.insert(lines, 2, "")
  vim.fn.writefile(lines, cfg.export_path)

  local applied
  local warned = warnings(function() applied = feedback.apply(cfg) end)

  MiniTest.expect.equality(#warned, 1)
  MiniTest.expect.equality(applied, 1)
  MiniTest.expect.equality(store.global:get(a.id).comment, "why?\n>>> ok")
end

T["setup"]["tolerates a missing export file; refuses a non-markdown export"] = function()
  local cfg = tmp_cfg()
  MiniTest.expect.equality(feedback.apply(cfg), 0)

  cfg.export_format = "json"
  local warned = warnings(function() MiniTest.expect.equality(feedback.apply(cfg), 0) end)
  MiniTest.expect.equality(#warned, 1)
end

T["setup"]["the whole batch is a single undo step, redo re-applies it"] = function()
  local cfg = tmp_cfg()
  local a = add("to_change", "one")
  local b = add("to_change", "two", 4)
  export.regenerate(cfg)
  local lines = vim.fn.readfile(cfg.export_path)
  for i, l in ipairs(lines) do
    if l:find(b.id, 1, true) then
      table.insert(lines, i, ">>> ra")
      table.insert(lines, i + 1, "[TYPE]: handled")
      break
    end
  end
  vim.list_extend(lines, { ">>> rb", "[TYPE]: dismissed" })
  vim.fn.writefile(lines, cfg.export_path)

  MiniTest.expect.equality(feedback.apply(cfg), 2)
  MiniTest.expect.equality(#undo._undo_stack, 1)

  undo.undo()
  MiniTest.expect.equality(store.global:get(a.id).type, "to_change")
  MiniTest.expect.equality(store.global:get(a.id).comment, "one")
  MiniTest.expect.equality(store.global:get(b.id).type, "to_change")
  MiniTest.expect.equality(store.global:get(b.id).comment, "two")

  undo.redo()
  MiniTest.expect.equality(store.global:get(a.id).type, "handled")
  MiniTest.expect.equality(store.global:get(a.id).comment, "one\n>>> ra")
  MiniTest.expect.equality(store.global:get(b.id).type, "dismissed")
  MiniTest.expect.equality(store.global:get(b.id).comment, "two\n>>> rb")
end

T["setup"]["a full dialogue round: answered ones leave the next export, a user reply brings them back"] = function()
  local cfg = tmp_cfg()
  local a = add("question", "why?")
  local function in_export()
    export.regenerate(cfg)
    return table.concat(vim.fn.readfile(cfg.export_path), "\n"):find(a.id, 1, true) ~= nil
  end

  MiniTest.expect.equality(in_export(), true)
  local lines = vim.fn.readfile(cfg.export_path)
  vim.list_extend(lines, { ">>> because" })
  vim.fn.writefile(lines, cfg.export_path)
  feedback.apply(cfg)

  MiniTest.expect.equality(in_export(), false) -- the AI has the last word

  store.global:update_comment(a.id, store.global:get(a.id).comment .. "\n<<< but what about X?")
  MiniTest.expect.equality(in_export(), true)
  local text = table.concat(vim.fn.readfile(cfg.export_path), "\n")
  MiniTest.expect.equality(text:find("why?\n>>> because\n<<< but what about X?", 1, true) ~= nil, true)

  lines = vim.fn.readfile(cfg.export_path)
  vim.list_extend(lines, { ">>> X is fine" })
  vim.fn.writefile(lines, cfg.export_path)
  feedback.apply(cfg)
  MiniTest.expect.equality(store.global:get(a.id).comment, "why?\n>>> because\n<<< but what about X?\n>>> X is fine")
end

T["setup"]["nothing applies feedback on its own: no autocmd, not even on activation"] = function()
  local cfg = tmp_cfg()
  local annotator = require("annotator")
  annotator.setup({ explorer = { auto_open = false }, store = cfg })
  local a = add("question")
  store.global = store.Store.new()
  vim.fn.writefile({ vim.json.encode(store.global:to_json()) }, cfg.path)
  -- an export file with an answer is already there when the plugin starts
  store.global:add(a)
  export_and_append(cfg, { ">>> not applied until asked" })
  store.global = store.Store.new()
  vim.fn.writefile({ vim.json.encode({ version = 1, files = { ["foo.lua"] = { annotations = { a } } } }) }, cfg.path)

  annotator.activate()
  vim.api.nvim_exec_autocmds({ "FocusGained", "BufEnter" }, {})

  MiniTest.expect.equality(store.global:get(a.id).comment, "why?")
  for _, ac in ipairs(vim.api.nvim_get_autocmds({ group = "Annotator" })) do
    MiniTest.expect.equality(ac.event ~= "FocusGained", true)
  end
  MiniTest.expect.equality(feedback.apply(cfg), 1) -- only the explicit call does
  MiniTest.expect.equality(store.global:get(a.id).comment, "why?\n>>> not applied until asked")
end

T["setup"]["an open explorer really shows the answer right after apply (no mocks), also when focused"] = function()
  local cfg = tmp_cfg()
  local explorer = require("annotator.explorer")
  local annotator = require("annotator")
  annotator.setup({ explorer = { auto_open = false }, store = cfg })
  annotator.activate()
  store.global = store.Store.new()

  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, vim.fn.getcwd() .. "/foo.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "a", "b" })
  vim.api.nvim_set_current_buf(buf)
  local a = add("question", "the question")
  explorer.open(buf)
  local function explorer_lines() return vim.api.nvim_buf_get_lines(explorer.state.bufnr, 0, -1, false) end
  MiniTest.expect.equality(explorer_lines(), { "", "    the question", "" })

  vim.api.nvim_set_current_win(explorer.state.winid) -- the user works from the explorer itself
  export_and_append(cfg, { ">>> shown at once" })
  MiniTest.expect.equality(feedback.apply(cfg), 1)

  MiniTest.expect.equality(explorer_lines(), { "", "    the question", ">>> shown at once", "" })
  MiniTest.expect.equality(store.global:get(a.id).comment, "the question\n>>> shown at once")
  explorer.close()
  vim.api.nvim_buf_delete(buf, { force = true }) -- other tests reuse the "foo.lua" buffer name
end

T["setup"]["a failing action cannot wedge undo.record for the following ones"] = function()
  MiniTest.expect.equality(pcall(undo.record, function() error("boom") end), false)
  local cfg = tmp_cfg()
  add("question")
  export_and_append(cfg, { ">>> still recorded" })
  MiniTest.expect.equality(feedback.apply(cfg), 1)
  MiniTest.expect.equality(#undo._undo_stack, 1)
end

T["setup"]["refreshes the live highlight when the type changes"] = function()
  local cfg = tmp_cfg()
  local extmarks = require("annotator.extmarks")
  local types = require("annotator.types")
  types.setup({ question = { hl = "Question" }, handled = { hl = "Comment" } })

  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, vim.fn.getcwd() .. "/foo.lua")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "a", "b" })
  local a = add("question")
  extmarks.attach(buf, a)
  local function hl()
    return vim.api.nvim_buf_get_extmark_by_id(buf, extmarks.ns, extmarks._by_id[a.id].mark_id, { details = true })[3].hl_group
  end
  MiniTest.expect.equality(hl(), "Question")

  export_and_append(cfg, { ">>> x", "[TYPE]: handled" })
  feedback.apply(cfg)

  MiniTest.expect.equality(hl(), "Comment")
  extmarks.detach(a.id)
  vim.api.nvim_buf_delete(buf, { force = true })
end

T["setup"]["a store written before the dialogue format keeps its replies, folded into the comment"] = function()
  local s = store.Store.new()
  s:load_from_json({ version = 1, files = { ["foo.lua"] = { annotations = {
    { id = "a_1", file = "foo.lua", type = "question", state = "active", comment = "why?", reply = "because",
      zone = { start_line = 1, end_line = 1 } },
    { id = "a_2", file = "foo.lua", type = "question", state = "active", comment = "no reply", reply = "",
      zone = { start_line = 2, end_line = 2 } },
    { id = "a_3", file = "foo.lua", type = "question", state = "active", comment = "",
      reply = "only", zone = { start_line = 3, end_line = 3 } },
  } } } })
  MiniTest.expect.equality(s:get("a_1").comment, "why?\n>>> because")
  MiniTest.expect.equality(s:get("a_2").comment, "no reply")
  MiniTest.expect.equality(s:get("a_3").comment, ">>> only")
  MiniTest.expect.equality(s:get("a_1").reply, nil)
end

return T
