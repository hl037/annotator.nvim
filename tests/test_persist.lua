local T = MiniTest.new_set()

local persist = require("annotator.persist")
local store = require("annotator.store")
local model = require("annotator.model")

local function tmp_cfg()
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  return {
    path = dir .. "/store.json",
    export_path = dir .. "/export.md",
    export_format = "markdown",
    export_types = nil,
    feedback_path = dir .. "/feedback.json",
    debounce_ms = 300,
  }
end

T["setup"] = MiniTest.new_set({
  hooks = {
    pre_case = function()
      store.global = store.Store.new()
    end,
  },
})

T["setup"]["save_now()/load() round-trips a store through JSON"] = function()
  local cfg = tmp_cfg()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 3, end_line = 5 } })
  a.comment = "hello"
  a.anchor = { content = { "x", "y" }, zone_offset = { start = 0, ["end"] = 1 }, confidence = "normal", criterion = "unique_bytes", criterion_opts = { min_unique_bytes = 40 }, built_at = 123 }
  store.global:add(a)

  persist.save_now(cfg)

  store.global = store.Store.new()
  persist.load(cfg)

  local loaded = store.global:get(a.id)
  MiniTest.expect.equality(loaded ~= nil, true)
  MiniTest.expect.equality(loaded.comment, "hello")
  MiniTest.expect.equality(loaded.zone, { start_line = 3, end_line = 5 })
  MiniTest.expect.equality(loaded.anchor.content, { "x", "y" })
end

T["setup"]["load() tolerates a missing store file"] = function()
  local cfg = tmp_cfg()
  persist.load(cfg) -- no error
  MiniTest.expect.equality(vim.tbl_count(store.global.by_id), 0)
end

T["setup"]["load() tolerates a corrupt store file, warns and leaves store empty"] = function()
  local cfg = tmp_cfg()
  vim.fn.writefile({ "{not valid json" }, cfg.path)
  local notified = false
  local orig_notify = vim.notify
  vim.notify = function(...) notified = true end
  persist.load(cfg)
  vim.notify = orig_notify
  MiniTest.expect.equality(notified, true)
  MiniTest.expect.equality(vim.tbl_count(store.global.by_id), 0)
end

T["setup"]["save_now() also regenerates the export file"] = function()
  local cfg = tmp_cfg()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.comment = "export me"
  store.global:add(a)
  persist.save_now(cfg)
  MiniTest.expect.equality(vim.fn.filereadable(cfg.export_path), 1)
  local content = table.concat(vim.fn.readfile(cfg.export_path), "\n")
  MiniTest.expect.equality(content:find(a.id, 1, true) ~= nil, true)
end

return T
