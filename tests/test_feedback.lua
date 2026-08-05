local T = MiniTest.new_set()

local feedback = require("annotator.persist.feedback")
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
      require("annotator.undo").clear()
    end,
  },
})

T["setup"]["applies type transitions for known ids and consumes the file"] = function()
  local cfg = tmp_cfg()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  a.updated_at = 0
  store.global:add(a)

  vim.fn.writefile({ vim.json.encode({ { id = a.id, type = "handled" } }) }, cfg.feedback_path)
  local applied = feedback.apply(cfg)

  MiniTest.expect.equality(applied, 1)
  MiniTest.expect.equality(store.global:get(a.id).type, "handled")
  MiniTest.expect.equality(store.global:get(a.id).updated_at > 0, true)
  MiniTest.expect.equality(vim.fn.filereadable(cfg.feedback_path), 0)
end

T["setup"]["warns on unknown id without erroring, does not consume other results"] = function()
  local cfg = tmp_cfg()
  local a = model.new_annotation({ file = "foo.lua", type = "todo", zone = { start_line = 1, end_line = 1 } })
  store.global:add(a)

  vim.fn.writefile({ vim.json.encode({
    { id = "a_doesnotexist", type = "handled" },
    { id = a.id, type = "dismissed" },
  }) }, cfg.feedback_path)

  local notified = false
  local orig_notify = vim.notify
  vim.notify = function(...) notified = true end
  local applied = feedback.apply(cfg)
  vim.notify = orig_notify

  MiniTest.expect.equality(notified, true)
  MiniTest.expect.equality(applied, 1)
  MiniTest.expect.equality(store.global:get(a.id).type, "dismissed")
end

T["setup"]["tolerates a missing feedback file"] = function()
  local cfg = tmp_cfg()
  MiniTest.expect.equality(feedback.apply(cfg), 0)
end

T["setup"]["tolerates an invalid feedback file, warns"] = function()
  local cfg = tmp_cfg()
  vim.fn.writefile({ "not json" }, cfg.feedback_path)
  local notified = false
  local orig_notify = vim.notify
  vim.notify = function(...) notified = true end
  local applied = feedback.apply(cfg)
  vim.notify = orig_notify
  MiniTest.expect.equality(notified, true)
  MiniTest.expect.equality(applied, 0)
end

return T
