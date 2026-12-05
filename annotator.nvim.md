# annotator.nvim

Neovim plugin for annotating zones of a file (not diffs) with persistent,
re-locatable anchors, a synced exploration window, and AI-agent export/import.

## Core concepts

### Annotation

An annotation covers a zone (start/end) in a buffer, has:
- a `type` (user-defined, with predefined defaults e.g. `todo`, `question`,
  `reviewed`, `handled`), each type maps to a configurable highlight group
- a comment (free text, editable live from the side window)
- an anchor (see below) used to relocate the zone when the file changes
  outside of the current session (i.e. when extmarks can't track it, e.g.
  file edited by an external agent, or reloaded from disk)

### Anchor

The anchor is NOT just start/end line numbers. It stores enough context to
relocate the zone in a modified version of the file. The anchor is built by
growing a context window around the original zone until a **stop criterion**
is met.

## Anchor context growth

Growing algorithm (must be a pluggable/modular function, see below):

1. Start with the annotated zone content itself (verbatim lines).
2. Evaluate the stop criterion function against current content.
3. If not satisfied, grow the context by one line on each side, alternating
   (or by a configurable step), re-evaluate.
4. Hard ceiling: never grow past the boundary of the enclosing treesitter
   node (function/block/etc if available) — beyond that, stop growing and
   mark the anchor as "low confidence" rather than growing indefinitely.
5. If the criterion is never satisfied before the ceiling, anchor = full
   enclosing zone content (fallback).

### Stop criterion — pluggable interface

The stop criterion must be implemented as a swappable function/module, e.g.:

```lua
---@param context string[] -- current lines of context (grown so far)
---@return boolean satisfied
function M.criteria.some_criterion(context) ... end
```

Config should allow selecting/combining criteria, e.g.:

```lua
require("annotator").setup({
  anchor = {
    criterion = "unique_bytes", -- pluggable, see below
    criterion_opts = { min_unique_bytes = 40 },
  }
})
```

### First implementation: `unique_bytes` criterion

- Compute the set of unique bytes (distinct byte values) present in the
  current context content.
- Criterion satisfied when `#unique_bytes >= N` (N configurable, e.g. 40).
- If the enclosing-node ceiling is reached before N unique bytes are
  collected, fall back to using the whole enclosing zone as anchor content,
  regardless of whether N was reached.

This is intentionally simple/cheap (no similarity scoring, no treesitter
query beyond finding the enclosing node) and meant as the default baseline
implementation. Do not implement any other criterion for now — just make
sure the interface allows plugging a smarter one later (e.g. margin-based
distinctiveness against a full-file search, tf-idf-like token rarity
weighting, etc). Keep those out of scope for this first pass.

## Relocation (when reopening/reloading a file)

Not in scope for the very first implementation pass, but the anchor data
model must support it later:

1. Fast path: exact byte match of stored anchor content found once in file
   → relocate directly.
2. If not found or found ambiguously (multiple matches) → out of scope for
   now, mark annotation as "orphan" (needs manual re-anchoring by the user).

Do not implement fuzzy/structural relocation yet — just make sure orphan
state exists as a first-class annotation state.

## Buffer-local keymaps (configurable, sane defaults)

Four mappings, operating on the annotation under/around the cursor:

1. **Create annotation** — creates a new annotation at cursor (single line,
   or over a visual selection). If type not provided to the creation lua function, prompt for type with a menu (the shortcuts in the menu is user configurable per type).
2. **Extend foward to cursor** — extends the *previous* annotation's end
   boundary forward to the current cursor position (i.e. "this annotation
   should also cover up to here").
3. **Extend backward to cursor** — extends the *next* annotation's start
   boundary backward to the current cursor position.
4. **Edit comment** — opens comment editing for the annotation under cursor.

### Merge on overlap

When extending an annotation's boundary (mappings 2 and 3) causes it to
overlap another existing annotation, the two annotations must be
merged into one:
- resulting zone = union of both zones
- type: keep the type of the annotation being extended (i.e. the one the
  user acted from), do not silently keep the other's type
- comment: concatenate both comments (configurable separator), do not
  discard either

## Side window (annotation explorer)

- Lists all annotations in the current buffer (or project-wide, TBD later), with this format :
```
[Title] relative/path/from/cwd/to/file.ext:42,44
    Title
    This is the comment
    of the area.
```
  The first line is the title. It may be empty.

- Live-editable comment field: editing the comment in this window updates
  the annotation's stored comment immediately (no separate save step).
- Bidirectional cursor sync:
  - moving cursor in the main buffer onto/near an annotation scrolls the
    side window to select/highlight that annotation (for the file the cursor moved to)
  - moving cursor (or clicking) in the side window jumps the main buffer's
    cursor to that annotation's start

## Persistence

Two separate files per project (paths configurable):

1. **Store file** — full annotation database: zone anchors, type, comment,
   state (active/orphan/handled), timestamps. This is the source of truth,
   read/written by the plugin only. It is project wide (cwd), in a path configurable by the user. It's a json and the root object maps the file relative file path to the store for the file.
2. **Agent export file** — a derived, human/agent-readable export (e.g.
   markdown or JSON) generated from the store, meant to be handed to an AI
   coding agent as context. Regenerated on demand or on save, not hand-edited
   by the user.

### Agent feedback channel

The agent never edits the store file (format/anchors are internal). An
annotation's text is a dialogue written as plain text: the user's comment,
then blocks introduced by a marker line, `>>>` (AI) or `<<<` (user). The
agent answers inside the export file, at the end of the entry it refers to
(ids are stable and exposed in the export precisely for that): a `>>> ...`
block, and optionally a `[TYPE]: ...` line transitioning the annotation's
type to one of the configured ones (listed in the export's header). The
export is written only on an explicit export, so it is a stable snapshot
the agent can edit, and it only contains what waits for the agent:
annotations with content whose dialogue doesn't end with an AI message. The
plugin never reads it on its own: on an explicit apply command it appends
the block to the annotation's text and applies the whole batch as one undo
step with an explorer re-render.

## Explicitly out of scope for this first implementation

- Fuzzy/structural anchor relocation (LCS, treesitter-based re-matching,
  embeddings) — only the data model must anticipate it (orphan state,
  pluggable anchor criterion).
- Any diff-view functionality — this plugin is NOT a diff tool, it operates
  on a normal buffer view of the file.
- Cross-file annotation aggregation (project-wide view) — single buffer
  scope first.
