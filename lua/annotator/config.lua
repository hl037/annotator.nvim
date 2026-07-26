local M = {}

---@type table
M.defaults = {
  anchor = {
    criterion = "unique_bytes",
    criterion_opts = { min_unique_bytes = 40 },
    -- lines grown per side, per growth iteration
    grow_step = 1,
    -- optional set of treesitter node type names to walk up to when
    -- computing the growth ceiling; nil = use the immediate enclosing node
    ceiling_node_types = nil,
  },
  -- Each type's `keymap` (optional) binds a dedicated normal+visual mode
  -- mapping that creates an annotation of that type directly, bypassing
  -- the type-selection prompt entirely.
  types = {
    todo = { hl = "AnnotatorTodo", shortcut = "t" },
    question = { hl = "AnnotatorQuestion", shortcut = "q" },
    reviewed = { hl = "AnnotatorReviewed", shortcut = "r" },
    handled = { hl = "AnnotatorHandled", shortcut = "h" },
  },
  -- "select" uses vim.ui.select (default, compatible with dressing.nvim /
  -- telescope-ui-select overrides); "getchar" reads a single raw keystroke
  -- matched against each type's `shortcut` for faster selection.
  type_menu_style = "select",
  merge = {
    comment_separator = "\n---\n",
  },
  keymaps = {
    create = "<leader>aa",
    extend_forward = "<leader>af",
    extend_backward = "<leader>ab",
    edit_comment = "<leader>ac",
  },
  store = {
    path = vim.fn.getcwd() .. "/.annotator/store.json",
    export_path = vim.fn.getcwd() .. "/.annotator/export.md",
    export_format = "markdown", -- "markdown" | "json"
    -- nil/absent = export all types; otherwise a list of type names to include
    export_types = nil,
    feedback_path = vim.fn.getcwd() .. "/.annotator/feedback.json",
    debounce_ms = 300,
  },
  explorer = {
    width = 42,
    position = "right", -- "left" | "right"
  },
}

---@param user_opts table|nil
---@return table
function M.merge(user_opts)
  return vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), user_opts or {})
end

return M
