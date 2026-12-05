---
name: annotator
description: Process code annotations exported by the annotator.nvim plugin (.annotator/export.md, .annotator/store.json) — answer questions, analyse to_change requests, and answer in export.md with a `>>>` block. Use when the user mentions annotations, export.md, or asks to "traiter les questions/annotations".
---

# Annotator workflow

Each annotation is a small dialogue between the user and you, written as plain
text: the user's comment, then blocks introduced by a marker at the very start
of a line — `>>>` for an AI message (yours), `<<<` for the user's answer. A
block runs to the next marker.

## Files
- `.annotator/store.json` — owned by the plugin. READ-ONLY, never modify.
  Per annotation: `id`, `type`, `state` (`active` | `orphan`), `zone` (lines),
  `anchor.content` (anchored code), `comment` (the whole dialogue).
- `.annotator/export.md` — written ONLY when the user runs `:AnnotatorExport`
  (a snapshot, not refreshed on save, overwritten by the next export). It is
  also where you answer. Layout:
  ```
  # Annotator export

  Allowed types for `[TYPE]:` `question`, `to_change`, `handled`. ...

  ## [a_1a2b3c4d] to_change (lua/foo.lua:10-14)

  the user's message (may span several lines)
  >>> an earlier answer of yours
  <<< the user's reply to it
  ```
  One `## [id] type (file:lines)` section per annotation, holding the dialogue
  so far. Only the annotations waiting for you are there: those whose last
  message is yours are not exported.

## Procedure
1. Read export.md, then look up each id in store.json to get its state and anchored code.
2. `orphan` = the anchor no longer matches the code: check whether the remark is
   already addressed/obsolete, and say so.
3. Line numbers in export.md are fixed at export time. If they don't match the
   current code, the code changed after the export: locate the anchored code
   (`anchor.content`) in the current file instead of trusting the numbers, and
   mention in the answer if the change since export affects it.
4. Read the whole dialogue of a section: the last `<<<` block (or the initial
   comment if there is none) is what you answer; the earlier blocks are context.
5. Answer by appending, at the END of that section of export.md (after the last
   line of the dialogue), in the user's language:
   ```
   >>> your answer, free text, may span several lines
   [TYPE]: handled
   ```
   - Start your block with `>>>` at the beginning of a line. Text without it is
     refused by the plugin.
   - Never write a `<<<` block (they are the user's) and never edit or reorder
     what is above your block: a section that no longer starts with the stored
     dialogue is refused.
   - `[TYPE]:` is optional. Add it only when a type change is relevant (e.g. a
     `to_change` you actually carried out, an annotation that no longer applies),
     and only with one of the types listed in the export's header ("Allowed
     types"). Any other type is rejected by the plugin. When in doubt, omit it:
     the type is then kept.
   - Do not touch anything else in the file. No JSON, no other file.
6. Nothing is picked up by itself: the user imports your answers by running
   `:AnnotatorApplyFeedback` (shown in the explorer, one undo step). Tell them
   your answers are in export.md.
7. Unless told otherwise, do NOT modify code: answer, analyse, propose.
