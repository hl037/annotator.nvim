local M = {}

---A relocate strategy proposes a new zone for an orphaned/stale
---annotation given its anchor and the current buffer content, or returns
---`nil` if it isn't confident enough. Pluggable so a smarter (or, per the
---roadmap, externally-delegated — e.g. a dedicated matching service) one
---can be registered later without touching `annotator.relocate`.
---@alias RelocateStrategy fun(anchor: Anchor, buf_lines: string[], opts: table): ({ start_line: integer, end_line: integer }|nil)

---@type table<string, RelocateStrategy>
M.registry = {}

---@param name string
---@param fn RelocateStrategy
function M.register(name, fn)
  M.registry[name] = fn
end

---@param name string
---@return RelocateStrategy|nil
function M.get(name)
  return M.registry[name]
end

M.register("exact", require("annotator.relocate_strategies.exact"))
M.register("line_similarity", require("annotator.relocate_strategies.line_similarity"))

return M
