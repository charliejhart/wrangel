# wrangel.el

Turn any text into org-mode todos, atomic notes and a short summary, using an LLM
through [gptel](https://github.com/karthink/gptel).

wrangel is a small personal Emacs package (2025). All of its code is in wrangel.el.

## What it does

`wrangel-digest-from-buffer`, `wrangel-digest-from-region` and
`wrangel-digest-from-text` send the text to your gptel backend three times, in
sequence:

1. **TLDR**: a plain-text summary.
2. **Atomic notes**: self-contained ideas, returned as JSON. wrangel saves each
   note as its own org file in `wrangel-org-nodes-directory`, named by its org-id.
   Each note has ID, CREATED and CATEGORY properties, and FILETAGS when the model
   gives tags. The digest links to each note by its ID.
3. **Todos**: actionable items, returned as JSON. wrangel appends them to
   `inbox.org` in `wrangel-todo-directory`. The model is asked to pick a category
   from the names of the .org files already in that directory. The category
   becomes a tag (`* TODO Call the client :ai:work:`).

wrangel then appends a digest entry to `wrangel-digest-file`. The entry holds a
timestamp, the TLDR, the original text, links to the new notes, and how many
todos went to inbox.org.

`wrangel-todo-from-text`, `wrangel-ideas-from-text` and `wrangel-tldr-from-text`
each run one step and show the result in the echo area. They write no files.

## Install

Requires Emacs 27.1+ and gptel 0.9.0+, configured with a backend.

```elisp
(use-package wrangel
  :load-path "/path/to/wrangel"
  :commands (wrangel-digest-from-buffer
             wrangel-digest-from-region
             wrangel-digest-from-text))
```

## Settings

```elisp
(setq wrangel-todo-directory "~/org/")              ; directory of inbox.org
(setq wrangel-org-nodes-directory "~/org/zettel/")  ; one file per note
(setq wrangel-digest-file "~/org/wrangel-digest.org")
```

The prompts are in wrangel.el (`wrangel--todo-system-prompt`,
`wrangel-ideas-system-prompt`, `wrangel-tldr-system-prompt`).

## Licence

GPL-3.0 or later. See LICENSE.
