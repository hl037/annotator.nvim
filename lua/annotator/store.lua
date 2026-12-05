local model = require("annotator.model")

local M = {}

---@class AnnotatorStore
---@field by_file table<string, Annotation[]>
---@field by_id table<string, Annotation>
local Store = {}
Store.__index = Store

---@return AnnotatorStore
function Store.new()
  return setmetatable({ by_file = {}, by_id = {} }, Store)
end

local function sort_by_start(list)
  table.sort(list, function(a, b) return a.zone.start_line < b.zone.start_line end)
end

---@param annotation Annotation
---@return Annotation
function Store:add(annotation)
  if not annotation.id then
    annotation.id = model.new_id()
  end
  while self.by_id[annotation.id] do
    annotation.id = model.new_id()
  end
  self.by_id[annotation.id] = annotation
  local list = self.by_file[annotation.file]
  if not list then
    list = {}
    self.by_file[annotation.file] = list
  end
  table.insert(list, annotation)
  sort_by_start(list)
  return annotation
end

---@param id string
function Store:remove(id)
  local annotation = self.by_id[id]
  if not annotation then return end
  self.by_id[id] = nil
  local list = self.by_file[annotation.file]
  if list then
    for i, a in ipairs(list) do
      if a.id == id then
        table.remove(list, i)
        break
      end
    end
    if #list == 0 then
      self.by_file[annotation.file] = nil
    end
  end
end

---@param id string
---@return Annotation|nil
function Store:get(id)
  return self.by_id[id]
end

---@param relpath string
---@return Annotation[]
function Store:for_file(relpath)
  return self.by_file[relpath] or {}
end

---@return table<string, Annotation[]>
function Store:all_by_file()
  return self.by_file
end

---@param id string
---@param comment string
function Store:update_comment(id, comment)
  local annotation = self.by_id[id]
  if not annotation then return end
  annotation.comment = comment
  annotation.updated_at = os.time()
end

---Set an annotation's `type` and/or `comment` (the two things an agent's
---feedback can change). A nil field is left untouched.
---@param id string
---@param fields { type: string|nil, comment: string|nil }
function Store:update_feedback(id, fields)
  local annotation = self.by_id[id]
  if not annotation then return end
  if fields.type ~= nil then annotation.type = fields.type end
  if fields.comment ~= nil then annotation.comment = fields.comment end
  annotation.updated_at = os.time()
end

---@param id string
---@param state string
function Store:set_state(id, state)
  local annotation = self.by_id[id]
  if not annotation then return end
  annotation.state = state
  annotation.updated_at = os.time()
end

---@return table
function Store:to_json()
  local files = {}
  for relpath, list in pairs(self.by_file) do
    files[relpath] = { annotations = list }
  end
  return { version = 1, files = files }
end

---@param decoded table
function Store:load_from_json(decoded)
  self.by_file = {}
  self.by_id = {}
  if not decoded or not decoded.files then return end
  for relpath, filedata in pairs(decoded.files) do
    for _, a in ipairs(filedata.annotations or {}) do
      -- stores written before the dialogue format kept the agent's answer
      -- in a separate `reply`: fold it into the dialogue as a `>>>` block
      if a.reply ~= nil then
        if a.reply ~= "" then
          a.comment = (a.comment or "") .. ((a.comment or "") ~= "" and "\n" or "") .. ">>> " .. a.reply
        end
        a.reply = nil
      end
      self.by_id[a.id] = a
      local list = self.by_file[relpath]
      if not list then
        list = {}
        self.by_file[relpath] = list
      end
      table.insert(list, a)
    end
    if self.by_file[relpath] then
      sort_by_start(self.by_file[relpath])
    end
  end
end

M.Store = Store
M.global = Store.new()

return M
