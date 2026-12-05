-- The plugin is lazy: setup() only wires config, types and keymaps. The
-- store load, live tracking, relocation and persistence hooks start with
-- the first annotation action (see `annotator.activate`).
local T = MiniTest.new_set()

local annotator = require("annotator")
local actions = require("annotator.actions")
local explorer = require("annotator.explorer")
local extmarks = require("annotator.extmarks")
local store = require("annotator.store")
local model = require("annotator.model")
local persist = require("annotator.persist")
local anchor = require("annotator.anchor")
local undo = require("annotator.undo")

local function make_buf(name)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "local alpha = 1", "local beta = 2", "local gamma = 3" })
  vim.api.nvim_buf_set_name(bufnr, name)
  vim.api.nvim_set_current_buf(bufnr)
  return bufnr
end

local function tmp_store()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  return { path = dir .. "/store.json", export_path = dir .. "/export.md" }
end

---Persist one annotation of `relpath`, then forget everything in memory:
---what a fresh Neovim session would start from.
local function seed_disk(cfg_store, bufnr)
  local relpath = model.relpath(bufnr)
  local a = model.new_annotation({ file = relpath, type = "todo", zone = { start_line = 2, end_line = 2 } })
  a.comment = "from a previous session"
  a.anchor = anchor.build(bufnr, a.zone, annotator.config.anchor)
  store.global = store.Store.new()
  store.global:add(a)
  persist.save_now(cfg_store)
  store.global = store.Store.new()
  extmarks.detach(a.id)
  return a
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      undo.clear()
      store.global = store.Store.new()
      -- setup() is what we test, but it leaves the plugin inactive: that is the point
      annotator.setup({
        store = tmp_store(),
        types = { todo = { shortcut = "t" }, question = { shortcut = "q" } },
        explorer = { auto_open = false },
        type_menu_style = "getchar",
      })
    end,
    post_case = function()
      explorer.close()
    end,
  },
})

T["setup"]["setup() alone is inactive: nothing is loaded, no autocmds beyond keymaps"] = function()
  MiniTest.expect.equality(annotator.active, false)
  local autocmds = vim.api.nvim_get_autocmds({ group = "Annotator" })
  local events = {}
  for _, ac in ipairs(autocmds) do events[ac.event] = true end
  MiniTest.expect.equality(events, { BufEnter = true })
end

T["setup"]["persistence is a no-op while inactive (never overwrites the file with an empty store)"] = function()
  local bufnr = make_buf("/tmp/annotator_lazy_save.lua")
  seed_disk(annotator.config.store, bufnr)
  local before = vim.fn.readfile(annotator.config.store.path)

  require("annotator.util").schedule_save()
  vim.wait(annotator.config.store.debounce_ms + 100)

  MiniTest.expect.equality(vim.fn.readfile(annotator.config.store.path), before)
end

T["setup"]["opening the type menu and cancelling it does not activate"] = function()
  local bufnr = make_buf("/tmp/annotator_lazy_cancel.lua")
  local orig = vim.fn.getcharstr
  vim.fn.getcharstr = function() return "\27" end
  actions.create(bufnr, nil, { start_line = 1, end_line = 1 })
  vim.fn.getcharstr = orig

  MiniTest.expect.equality(annotator.active, false)
end

T["setup"]["choosing a type activates: stored annotations are loaded, the new one is persisted"] = function()
  local bufnr = make_buf("/tmp/annotator_lazy_create.lua")
  local old = seed_disk(annotator.config.store, bufnr)

  local orig = vim.fn.getcharstr
  vim.fn.getcharstr = function() return "q" end
  actions.create(bufnr, nil, { start_line = 3, end_line = 3 })
  vim.fn.getcharstr = orig

  MiniTest.expect.equality(annotator.active, true)
  MiniTest.expect.equality(store.global:get(old.id) ~= nil, true)
  MiniTest.expect.equality(#store.global:for_file(model.relpath(bufnr)), 2)

  persist.save_now(annotator.config.store) -- what the debounce / BufWritePost would do
  local on_disk = vim.json.decode(table.concat(vim.fn.readfile(annotator.config.store.path), "\n"))
  MiniTest.expect.equality(#on_disk.files[model.relpath(bufnr)].annotations, 2)
end

T["setup"]["a typed keymap action (explicit type) activates"] = function()
  local bufnr = make_buf("/tmp/annotator_lazy_typed.lua")
  actions.create(bufnr, { type = "todo" }, { start_line = 1, end_line = 1 })
  MiniTest.expect.equality(annotator.active, true)
end

T["setup"]["<CR> in the type menu activates and opens the explorer"] = function()
  local bufnr = make_buf("/tmp/annotator_lazy_cr.lua")
  local orig = vim.fn.getcharstr
  vim.fn.getcharstr = function() return "\r" end
  actions.create(bufnr, nil, { start_line = 1, end_line = 1 })
  vim.fn.getcharstr = orig

  MiniTest.expect.equality(annotator.active, true)
  MiniTest.expect.equality(explorer.is_open(), true)
end

T["setup"]["activation catches up on buffers loaded before it: extmark + live tracking"] = function()
  local bufnr = make_buf("/tmp/annotator_lazy_catchup.lua")
  local old = seed_disk(annotator.config.store, bufnr)
  MiniTest.expect.equality(extmarks.current_zone(old.id), nil)

  annotator.activate()

  MiniTest.expect.equality(store.global:get(old.id).state, "active")
  MiniTest.expect.equality(extmarks.current_zone(old.id), { start_line = 2, end_line = 2 })
  -- live tracking: a line inserted above moves the zone
  vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { "-- new first line" })
  MiniTest.expect.equality(extmarks.current_zone(old.id), { start_line = 3, end_line = 3 })
end

T["setup"]["other entry points activate: commands, explorer, actions on existing annotations"] = function()
  local bufnr = make_buf("/tmp/annotator_lazy_entry.lua")
  vim.cmd("runtime plugin/annotator.lua") -- the suite runs with --noplugin

  vim.cmd("AnnotatorExport")
  MiniTest.expect.equality(annotator.active, true)

  annotator.setup({ store = tmp_store(), explorer = { auto_open = false } })
  MiniTest.expect.equality(annotator.active, false)
  explorer.open(bufnr)
  MiniTest.expect.equality(annotator.active, true)
  explorer.close()

  annotator.setup({ store = tmp_store(), explorer = { auto_open = false } })
  actions.delete(bufnr)
  MiniTest.expect.equality(annotator.active, true)

  annotator.setup({ store = tmp_store(), explorer = { auto_open = false } })
  vim.cmd("AnnotatorApplyFeedback")
  MiniTest.expect.equality(annotator.active, true)

  annotator.setup({ store = tmp_store(), explorer = { auto_open = false } })
  vim.cmd("AnnotatorExplorerToggle")
  MiniTest.expect.equality(annotator.active, true)
end

T["setup"]["AnnotatorApplyFeedback is never silent when there is nothing new"] = function()
  vim.cmd("runtime plugin/annotator.lua")
  annotator.activate()
  local msgs = {}
  local orig_notify = vim.notify
  vim.notify = function(msg) table.insert(msgs, msg) end

  vim.cmd("AnnotatorApplyFeedback") -- no export file yet
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "a question"
  store.global:add(a)
  require("annotator.persist.export").regenerate(annotator.config.store)
  vim.cmd("AnnotatorApplyFeedback") -- file without any answer
  local lines = vim.fn.readfile(annotator.config.store.export_path)
  table.insert(lines, ">>> hi")
  vim.fn.writefile(lines, annotator.config.store.export_path)
  vim.cmd("AnnotatorApplyFeedback") -- applies
  vim.cmd("AnnotatorApplyFeedback") -- already applied
  vim.notify = orig_notify

  MiniTest.expect.equality(#msgs, 4)
  MiniTest.expect.equality(msgs[1]:find("no export file", 1, true) ~= nil, true)
  MiniTest.expect.equality(msgs[2]:find("no answer", 1, true) ~= nil, true)
  MiniTest.expect.equality(msgs[3]:find("1 feedback applied", 1, true) ~= nil, true)
  MiniTest.expect.equality(msgs[4]:find("already applied", 1, true) ~= nil, true)
end

T["setup"]["activate() is idempotent: a second call does not reload the store"] = function()
  local bufnr = make_buf("/tmp/annotator_lazy_idem.lua")
  actions.create(bufnr, { type = "todo" }, { start_line = 1, end_line = 1 })
  local n = #store.global:for_file(model.relpath(bufnr))
  annotator.activate()
  MiniTest.expect.equality(#store.global:for_file(model.relpath(bufnr)), n)
end

return T
