# annotator.nvim

Annotate zones of a file with persistent, re-locatable anchors. Browse your
annotations in a synced side window, and hand them off to an AI coding
agent — then let it report back what it handled.

Annotations track a zone of the file using a grown-context anchor, so they
can survive edits made outside your session (e.g. by an external agent or
after a `:e!`). Within a session, edits are tracked live too: inserting or
deleting lines anywhere in the buffer keeps every annotation's position
accurate, and editing text inside an annotation's own lines refreshes its
anchor after a short debounce.

## Features

- No built-in types or keymaps — everything is opt-in via `setup({})`, see
  Usage below for a copy-pasteable starting config.
- Create annotations on a line or a visual selection, tagged with a type
  you define (colored highlight, keymap, or both — your choice).
- Extend an annotation's boundary to the cursor; overlapping annotations
  merge automatically (union zone, concatenated comments, kept type).
- A side window lists annotations for the current buffer, with live,
  bidirectional cursor sync and inline comment editing.
- Annotations persist to a per-project JSON store and survive reloads via
  exact-match relocation (falls back to a highlighted `orphan` state if
  ambiguous — recover it with `keymaps.relocate`'s picker, or delete it
  straight from the explorer, no live buffer position needed for either).
- Export annotations to a markdown/JSON file for an AI agent, and apply the
  agent's feedback (which annotations it handled) back into the store.

## Install

**lazy.nvim**
```lua
{
  "you/annotator.nvim",
  opts = {},
}
```

**vim-plug**
```vim
Plug 'you/annotator.nvim'
```
then, after `plug#end()`:
```lua
require("annotator").setup({})
```

`setup({})` with no arguments enables the plugin with **no types and no
keymaps bound** — nothing to highlight, nothing to press. Everything below
is opt-in config. A reasonable starting point:
```lua
require("annotator").setup({
  types = {
    todo     = { hl = { bg = "#3b2f00" }, shortcut = "t", keymap = "<leader>at" },
    question = { hl = { bg = "#1f2937" }, shortcut = "q", keymap = "<leader>aq" },
    reviewed = { hl = { bg = "#123a1f" }, shortcut = "r", keymap = "<leader>ar" },
    handled  = { hl = { bg = "#333333" }, shortcut = "h", keymap = "<leader>ah" },
  },
  keymaps = {
    create          = "<leader>aa",
    extend_forward  = "<leader>ak",
    extend_backward = "<leader>aj",
    shrink_forward  = "<leader>aK",
    shrink_backward = "<leader>aJ",
    edit_comment    = "<leader>ac",
    delete          = "<leader>ad",
    relocate        = "<leader>am",
  },
})
```

## Usage

`opts.types.<name>.keymap` creates an annotation of that type directly
(cursor line in normal mode, selection in visual mode) — with the config
above:

| Keymap        | Action                                                |
|---------------|--------------------------------------------------------|
| `<leader>at`  | Create a `todo` annotation                             |
| `<leader>aq`  | Create a `question` annotation                         |
| `<leader>ar`  | Create a `reviewed` annotation                         |
| `<leader>ah`  | Create a `handled` annotation                          |

`opts.keymaps` acts on an existing annotation and (for `create`) falls
back to a `vim.ui.select` type prompt when no per-type keymap matches:

| Keymap        | Action                                                |
|---------------|--------------------------------------------------------|
| `<leader>aa`  | Create annotation at cursor / over visual selection, prompting for a type |
| `<leader>ak`  | Extend the previous annotation forward to the cursor    |
| `<leader>aj`  | Extend the next annotation backward to the cursor       |
| `<leader>aK`  | Shrink the current annotation from the start             |
| `<leader>aJ`  | Shrink the current annotation from the end               |
| `<leader>ac`  | Edit the comment of the annotation under the cursor      |
| `<leader>ad`  | Delete the annotation under the cursor                   |
| `<leader>am`  | Relocate an existing annotation to the cursor/selection  |

Extending an annotation into another merges them into one. A type's `hl`
can be a plain group name (used as-is), an attribute table (a group is
auto-declared, named after the type), or `{ name = "X", ...attrs }` to
declare a specific group name — see `:help annotator-config`. `opts.orphan.hl`
follows the same shape, for the explorer's `[ORPHAN]` badge (defaults to
linking `DiagnosticError`).

`keymaps.relocate` (cursor line in normal mode, selection in visual) opens
a picker of the current file's annotations — orphaned or not — with a live
comment preview as you move through the list, and moves whichever one you
pick there. It's a built-in floating list+preview by default, or
[Telescope](https://github.com/nvim-telescope/telescope.nvim) automatically
if you have it installed — no extra config needed either way.

The explorer side window (`:AnnotatorExplorerToggle` to toggle it by hand)
lists every annotation in the current buffer, orphans included (marked
`[ORPHAN]`); editing the indented comment body there writes back
immediately (the `[title] path:start,end` header and blank separator
lines are decorative only — editing one of those directly is rejected
with an error and reverts the window, without touching the store; `dd`
on a header/separator deletes the whole annotation instead, `keymaps.delete`
does the same from anywhere in its block — both work on orphans too, since
neither needs a live buffer position), and moving the cursor in either
window syncs the other. It also follows you: switching to a different
buffer (`:e`, `:b`, or programmatically) re-targets it there automatically,
not just cursor movement within the buffer it's already showing. By default
(`explorer.auto_open = true`) it opens itself the first time you
create/extend/shrink/delete/edit an annotation in a buffer — set it to
`false` if you'd rather only ever open it manually. With
the explorer focused, `u`/`<C-r>` undo/redo create/extend/shrink/delete and
`<leader>ac` comment edits (independent of any buffer's own undo history).
Undo tracking is incremental — each action only records what actually
changed (a line-number move or a text edit), not a full snapshot — and
line-number changes are applied relative to the annotation's current live
position, so they correctly ride along with any buffer edits made in the
meantime. A change is silently skipped, rather than erroring, if it still
wouldn't fit the buffer after that.

When you want to hand annotations to an AI agent, run `:AnnotatorExport` to
(re)generate the export file (`.annotator/export.md` by default). Once the
agent has done its work, have it write a small feedback file listing which
annotation ids it handled, then run `:AnnotatorApplyFeedback` to apply those
transitions back into the store.

## Documentation

For the full configuration reference, anchor/relocation details, and the
agent export/feedback file formats, see `:help annotator` (`doc/annotator.txt`).

## Tests

```sh
./scripts/test.sh
```

Runs the [mini.test](https://github.com/echasnovski/mini.nvim) suite
headless (dev-only dependency, cloned automatically into `deps/` on first
run — not required at runtime).
