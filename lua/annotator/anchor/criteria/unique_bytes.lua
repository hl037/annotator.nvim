---@param context string[]
---@param opts table
---@return boolean
return function(context, opts)
  local min = (opts and opts.min_unique_bytes) or 40
  local seen = {}
  local count = 0
  for _, line in ipairs(context) do
    for i = 1, #line do
      local b = line:byte(i)
      if not seen[b] then
        seen[b] = true
        count = count + 1
        if count >= min then
          return true
        end
      end
    end
  end
  return count >= min
end
