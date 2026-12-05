# Spec: Anchor Relocation via Semantic Embeddings (UniXcoder-style)

## Problem

An "anchor" is a logical pointer to a specific line in a source file at time T (e.g. a
breakpoint, a comment linked to a line, a reference from an external tool). When the
file is modified (manual edit, refactor, reformatting), the original line number may
no longer be valid. Goal: automatically recover the new position of that line in the
modified version of the file, even if its textual content has changed significantly,
based on semantic similarity rather than plain text diffing.

## Model

Use a pre-trained, text-only code embedding model trained for semantic similarity
(e.g. UniXcoder, CodeT5p-embedding, jina-embeddings-code). The model takes raw text as
input (no AST required) and produces a fixed-size vector (e.g. 256-768 dims).

## Adaptive context window

For any target line (anchor or candidate), build a context window using a
density-based heuristic instead of a fixed line count:

- **Relevant character**: a character belonging to a defined alphabet (letters,
  digits, meaningful syntax punctuation) — excludes whitespace, tabs, and purely
  decorative characters depending on config.
- **C**: target threshold of relevant characters, applied independently on the
  preceding side and the following side.

Algorithm:

```
function relevant_char_count(line: str) -> int:
  return count of characters in line matching RELEVANT_CHARSET

function expand_side(lines: list[str], start_idx: int, direction: int, C: int) -> int:
  # direction = -1 (backward) or +1 (forward)
  # returns N = number of lines included on this side
  accumulated = 0
  n = 0
  idx = start_idx + direction
  while accumulated < C and 0 <= idx < len(lines):
    accumulated += relevant_char_count(lines[idx])
    n += 1
    idx += direction
  return n  # may end below C if file boundary is hit, no compensation

function build_adaptive_context(lines: list[str], target_idx: int, C: int) -> (Np: int, Nn: int, context: str):
  Np = expand_side(lines, target_idx, direction=-1, C=C)
  Nn = expand_side(lines, target_idx, direction=+1, C=C)
  context = join(lines[target_idx - Np : target_idx + Nn + 1])
  return Np, Nn, context
```

Each side expands independently until it reaches C relevant characters. If the file
boundary is hit first, expansion on that side just stops (no compensation on the
other side). This normalizes the amount of signal in the context regardless of code
density (dense lines need fewer context lines; sparse/indented code needs more).

The target line must remain identifiable inside the context text before tokenization,
e.g. via delimiters:

```
...preceding context lines...
>>> target_line <<<
...following context lines...
```

## Pipeline

### 1. Anchor snapshot (at creation time T)

- Build the adaptive context around the anchored line (`build_adaptive_context`).
- Mark the target line with `>>> <<<` delimiters.
- Pass the resulting text to the model → `anchor_embedding`.
- Persist `anchor_embedding` (or the source text, for later recomputation) as anchor
  metadata.

### 2. Full-file indexing (at each relocalization, on the modified file)

- Every line of the modified file is a candidate. No search-zone restriction: the
  entire file is indexed, line by line.
- For each candidate line, build its adaptive context using the same function and the
  same C as for the anchor, with the line marked by `>>> <<<`.
- Pass each candidate text to the model, in batch → `candidate_embedding`, associated
  with its line number as metadata.

### 3. Matching

- Compute cosine similarity between `anchor_embedding` and every `candidate_embedding`
  in the file.
- Select the candidate with the maximum score (argmax).
- Apply a minimum confidence threshold (e.g. cosine > 0.85, to calibrate empirically):
  - Above threshold → the anchor is relocated to the winning candidate's line.
  - Below threshold for all candidates → the anchor is marked "orphaned" (uncertain
    relocalization, requires manual intervention) instead of forcing a bad match.

### 4. Output

- Relocalization result: line number, or "orphaned" status.
- The result includes the confidence score, so the calling tool (e.g. a Vim plugin)
  can decide whether to apply the result directly or ask the user for confirmation.

## Implementation notes

- **Computational cost**: a file of N lines generates N candidate embeddings. Batch
  model calls to limit latency.
- **Index cache**: if multiple anchors need relocalization on the same modified file,
  compute the candidate index once and reuse it for all anchors.
- **Anchor cache**: if an anchor is relocalized multiple times without the source-side
  file changing, reuse the already-computed `anchor_embedding`.
- **Multiple ambiguity**: if several candidates score very close to the best one
  (margin to define, e.g. gap < 0.02), flag the ambiguity instead of silently picking
  the first one.
- **Block merge/split case** (e.g. a multi-line `if` rewritten as a one-liner): since
  each candidate remains a single physical line, this case may yield a lower-than-usual
  confidence score without necessarily falling below threshold — the adaptive context
  around the merged line captures part of the surrounding block's meaning, which helps
  matching without guaranteeing it. To validate empirically depending on C.
