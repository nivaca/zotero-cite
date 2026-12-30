# Changelog

All notable changes to zotero-cite. The releases are on
[GitHub](https://github.com/nivaca/zotero-cite/releases).

## 0.1.0 — 2026-12-30

- First version: search in Zotero from the minibuffer, through Better
  BibTeX; citations in LaTeX, Org, Markdown and XML (`zotero-cite-insert`,
  `-edit`, `-remove`, and `-pick` with Zotero's own window); formatted
  references (`-insert-reference`, `-insert-bibliography`); the `.bib` file
  of the document (`-update-bib`, and `zotero-cite-mode` on saving); and the
  works opened in Zotero (`-open`, `-show`). Tested with Zotero 10 and 11,
  with the date ranges, approximate dates and BC dates of the latter. PDFs
  open in Zotero or in Emacs (`zotero-cite-open-in`). `zotero-cite-mode`
  completes the keys inside a citation, and `zotero-cite-insert-selected`
  cites what is selected in Zotero.
