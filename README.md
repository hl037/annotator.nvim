# annotator.nvim

Annotate zones of a file with persistent, re-locatable anchors. Browse your
annotations in a synced side window, and hand them off to an AI coding
agent — then let it report back what it handled.

Annotations track a zone of the file using a grown-context anchor, so they
can survive edits made outside your session (e.g. by an external agent or
after a `:e!`), not just live extmark tracking.

## Features

- Create annotations on a line or a visual selection, tagged with a type
  (`todo`, `question`, `reviewed`, `handled`, or your own).
- Extend an annotation's boundary to the cursor; overlapping annotations
  merge automatically (union zone, concatenated comments, kept type).
- A side window lists annotations for the current buffer, with live,
  bidirectional cursor sync and inline comment editing.
- Annotations persist to a per-project JSON store and survive reloads via
  exact-match relocation (falls back to an `orphan` state if ambiguous).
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

`setup({})` accepts overrides for keymaps, annotation types, anchor
behavior, and store paths — see `:help annotator-config` for the full
reference.

## Usage

Buffer-local keymaps (defaults, override via `opts.keymaps`):

| Keymap        | Action                                                |
|---------------|--------------------------------------------------------|
| `<leader>aa`  | Create annotation at cursor / over visual selection    |
| `<leader>af`  | Extend the previous annotation forward to the cursor    |
| `<leader>ab`  | Extend the next annotation backward to the cursor       |
| `<leader>ac`  | Edit the comment of the annotation under the cursor      |

Creating an annotation prompts for a type (via `vim.ui.select` by default).
Extending an annotation into another merges them into one.

Toggle the explorer side window with `:AnnotatorExplorerToggle` — it lists
every annotation in the current buffer; editing a comment there writes back
immediately, and moving the cursor in either window syncs the other.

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
