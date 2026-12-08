# The licence of the specification files

The files in this directory are test inputs of golem-markdown ([root ADR 0607](../../../../docs/adr/0607-import-markdown-as-golem-source.md)).
They are not part of the library and are not built into it.

- `spec.txt` is the CommonMark Spec 0.31.2, copied without change from
  <https://github.com/commonmark/commonmark-spec>, tag `0.31.2`
  (commit `9103e341a973013013bb1a80e13567007c5cef6f`).
  Copyright (C) 2014-16 John MacFarlane.
- `gfm-extensions.txt` is an excerpt of the GitHub Flavored Markdown Spec 0.29
  in <https://github.com/github/cmark-gfm>, file `test/spec.txt`
  (commit `7fe8904ee31fa24b772ae565c4908b1394850de6`, tag `0.29.0.gfm.14`).
  It keeps the headings of the sections "Tables (extension)",
  "Task list items (extension)", "Strikethrough (extension)" and
  "Autolinks (extension)" and their examples, and leaves out the prose and the
  other examples.

Both are released under the Creative Commons Attribution-ShareAlike 4.0
International licence (CC BY-SA 4.0):
<https://creativecommons.org/licenses/by-sa/4.0/>.
The excerpt in `gfm-extensions.txt` is released under the same licence.
