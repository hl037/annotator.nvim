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
    -- debounce (ms) before rebuilding an annotation's anchor after a live
    -- edit touches its zone, so rapid typing doesn't rebuild on every keystroke
    live_rebuild_debounce_ms = 250,
  },
  -- No types are defined by default — annotator ships with none. Add your
  -- own under `opts.types`. Each entry:
  --   - `hl` (optional): highlight for this type's zone. One of:
  --       nil                    -> no highlight
  --       "ExistingGroupName"    -> use that group as-is, don't declare it
  --       { ...attrs }           -> declare a group (name auto-generated
  --                                 from the type's key, e.g. "reviewed"
  --                                 -> "AnnotatorReviewed") with these
  --                                 attributes (passed to nvim_set_hl)
  --       { name = "X", ...attrs } -> declare group `X` with these attributes
  --   - `keymap` (optional): dedicated normal+visual mode mapping that
  --     creates an annotation of this type directly, bypassing the
  --     type-selection prompt entirely.
  --   - `shortcut` (optional): single character shown in / matched by the
  --     type-selection prompt (see `type_menu_style` below).
  --   - `comment_at_creation` (optional, default false): open the comment
  --     editor immediately after creating an annotation of this type.
  types = {},
  -- "select" uses vim.ui.select (default, compatible with dressing.nvim /
  -- telescope-ui-select overrides); "getchar" reads a single raw keystroke
  -- matched against each type's `shortcut` for faster selection.
  type_menu_style = "select",
  merge = {
    comment_separator = "\n---\n",
  },
  -- No keymaps are bound by default. Add the ones you want under
  -- `opts.keymaps` (all operate on the annotation under/around the
  -- cursor, except `create`/`relocate` which use the cursor line/visual
  -- selection):
  --   create, extend_forward, extend_backward, shrink_forward,
  --   shrink_backward, edit_comment, delete, relocate
  keymaps = {},
  -- Highlight for annotations whose relocation failed on load (see
  -- |annotator-anchors|): shown on their explorer entry (they have no
  -- live buffer position to highlight). Same shape as a type's `hl`:
  -- nil/string/{...attrs}/{name=..., ...attrs}.
  orphan = {
    hl = { link = "DiagnosticError" },
  },
  -- Relocation strategies tried in order (on BufReadPost, for annotations
  -- without a live extmark) — the first one to propose a zone wins.
  -- Pluggable: `require("annotator.relocate_strategies").register(name, fn)`
  -- then add `name` here. Built-in:
  --   "exact"           byte-exact match, must be unambiguous
  --   "line_similarity" per-line edit-distance similarity over a sliding
  --                     window (tolerates small in-line edits, e.g. an
  --                     added argument, that break an exact match)
  -- NOTE: this is a Lua *list*, and config merging is index-by-index, not
  -- a wholesale replace — to disable a strategy, set the whole list
  -- rather than expecting a shorter one to drop entries from the default.
  relocate = {
    strategies = { "exact", "line_similarity" },
    strategy_opts = {
      line_similarity = { min_similarity = 0.75, min_margin = 0.1 },
    },
  },
  store = {
    path = vim.fn.getcwd() .. "/.annotator/store.json",
    export_path = vim.fn.getcwd() .. "/.annotator/export.md",
    export_format = "markdown", -- "markdown" | "json"
    -- nil/absent = export all types; otherwise a list of type names to include
    export_types = nil,
    debounce_ms = 300,
  },
  explorer = {
    width = 42,
    position = "right", -- "left" | "right"
    -- open the explorer window automatically on the first mutating
    -- annotator operation (create/extend/shrink/delete/comment edit/undo/
    -- redo) in a buffer, if it isn't open yet
    auto_open = true,
  },
}

---@param user_opts table|nil
---@return table
function M.merge(user_opts)
  return vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), user_opts or {})
end

return M
