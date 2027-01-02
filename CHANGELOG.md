# Changelog

All notable changes to zotero-cite. The releases are on
[GitHub](https://github.com/nivaca/zotero-cite/releases).

## 0.2.7 — 2027-01-01

- The documentation was revised, in English and in Spanish: plainer wording,
  no contractions, and curly quotes in the Spanish.
- Each version is also deposited on Zenodo, with a DOI (`tools/zenodo.py`,
  called at the end by `tools/release.py`; `--no-zenodo` leaves it out). 0.2.6
  is the first one there: 10.5281/zenodo.25813354 always leads to the newest.

## 0.2.6 — 2026-12-30

- A user manual, `docs/MANUAL_en.pdf`, with every command, option and error
  message, and an index.
- A cheatsheet of two pages, `docs/cheatsheet/zotero-cite-cheatsheet.pdf`.
- Both are also in Spanish (`docs/MANUAL_es.pdf`,
  `docs/cheatsheet/zotero-cite-cheatsheet_es.pdf`), and the four are attached
  to the release. The package itself works as before.

## 0.2.5 — 2026-12-30

- A document can no longer make Emacs connect to another computer: a `.bib`
  file or a master file declared there is refused, unless the document is in
  that same computer. Set `zotero-cite-bib-file` to use one.
- Only regular files that end in `.bib` are read on saving. A document that
  declared a device, such as `/dev/zero`, filled the memory.
- `zotero-cite-open` opens in Emacs only regular files of this computer.
- Documents with thousands of citations in a line, or of brackets that are
  not closed, no longer stop Emacs for seconds or minutes on saving. A note of
  more than 2000 characters is not read as part of a citation.
- The text that comes from a library is escaped better, since in a group any
  member can write it. In LaTeX and Markdown a web address cannot end early;
  in Markdown `<`, `$` and `@` are escaped; in Org, what would be a link,
  code or a macro is cut with an invisible character.
- A citation key with characters that would end the citation is refused.
- The READMEs say what to know on a computer shared by several users.

## 0.2.4 — 2026-12-30

- The search answers faster when many works match: each work is prepared
  once, and not again with every key pressed.
- `zotero-cite-update-bib` and the update on saving are faster with long
  documents, and `zotero-cite-insert-bibliography` asks Zotero for the
  libraries once, not with each reference.
- The Zotero library is only read, and now the code makes sure of it: any
  call that is not in a short list of reading ones is refused before it
  reaches Zotero.
- The search no longer drops the Greek letter iota when it takes the accents
  away.

## 0.2.3 — 2026-12-30

- The README in Spanish, `README_es.md`, with the same pictures.
- Both READMEs show Zotero's own citation window (`zotero-cite-pick`).

## 0.2.2 — 2026-12-30

- Pictures in the README: the search, the pages, the completion of the keys
  and the templates. `tools/screenshots.py` takes them again; it needs no
  Zotero. The package itself does not change.

## 0.2.1 — 2026-12-30

- New citations in LaTeX use `\cite` instead of `\autocite`; with natbib,
  still `\citep`. To have the old one, set `zotero-cite-latex-command` to
  `"autocite"`.

## 0.2.0 — 2026-12-30

- **Templates**, with [Tempel](https://github.com/minad/tempel), which is
  optional: a template can cite with the element `(zotero FIELD)`, and
  `zotero-cite-insert-template` (`t`) offers those that do. There are ready
  ones for citations in the text, footnotes and quotations
  (`zotero-cite-templates`), and `zotero-cite-insert-with` makes
  `zotero-cite-insert` use one of them.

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
