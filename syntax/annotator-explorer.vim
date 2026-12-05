" Syntax of the annotator.nvim explorer buffer.
"
" An annotation's body is a dialogue (see lua/annotator/dialogue.lua): the
" user's comment, then blocks introduced by a marker at the start of a line,
" `>>>` for an AI message and `<<<` for the user's answer. A block runs to
" the next marker or to the empty separator line of the annotation.
" The `>>>` marker is concealed and drawn as `↳` (needs 'conceallevel' >= 1,
" set by the explorer window); `<<<` stays visible.
if exists("b:current_syntax")
  finish
endif

" Markers sit at column 0 (the message text is indented, see
" lua/annotator/explorer/init.lua). A region starts on the marker line and
" ends at the line break before the next marker, or at the empty separator
" line. The marker itself is a contained match so it can carry its own
" replacement character.
syntax match AnnotatorExplorerAiTag /^>>>\ze\(\s\|$\)/ contained conceal cchar=↳
syntax match AnnotatorExplorerUserTag /^<<<\ze\(\s\|$\)/ contained
syntax region AnnotatorExplorerAi start=/^>>>\(\s\|$\)\@=/ end=/^$/ end=/\n\ze\(>>>\|<<<\)\(\s\|$\)/ keepend
      \ contains=AnnotatorExplorerAiTag
syntax region AnnotatorExplorerUser start=/^<<<\(\s\|$\)\@=/ end=/^$/ end=/\n\ze\(>>>\|<<<\)\(\s\|$\)/ keepend
      \ contains=AnnotatorExplorerUserTag

" blocks are multi-line regions and the explorer buffer is small: always
" parse from the top, so jumping straight to a late line is still right
syntax sync fromstart

highlight default link AnnotatorExplorerAi String
highlight default link AnnotatorExplorerAiTag Special
highlight default link AnnotatorExplorerUser Identifier
highlight default link AnnotatorExplorerUserTag Special

let b:current_syntax = "annotator-explorer"
