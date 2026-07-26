local M = {}

---@alias Criterion fun(context: string[], opts: table): boolean

---@type table<string, Criterion>
M.registry = {}

---@param name string
---@param fn Criterion
function M.register(name, fn)
  M.registry[name] = fn
end

---@param name string
---@return Criterion|nil
function M.get(name)
  return M.registry[name]
end

M.register("unique_bytes", require("annotator.anchor.criteria.unique_bytes"))

return M
