# zotero-cite

*(Español: [README_es.md](README_es.md))*

Searches your Zotero libraries from Emacs, as you type, and inserts the
citation in the syntax of the document: LaTeX (biblatex or natbib), Org,
Markdown (Pandoc) or XML (TEI). It also inserts formatted references, keeps
the `.bib` file of the document up to date, and opens the works cited in
Zotero.

![Emacs with a LaTeX document; below, the works found for “quine”, with their
keys, journals and libraries](docs/img/search.png)

There is a [user manual](docs/MANUAL_en.pdf), with everything and an index,
and a [cheatsheet](docs/cheatsheet/zotero-cite-cheatsheet.pdf) of two pages.

## What it needs

- Emacs 31.1 or later. It depends on no other package; with Vertico the
  results appear while you type, and with the standard minibuffer, on `TAB`.
- [Tempel](https://github.com/minad/tempel), only for the templates.
- Zotero, running in the same computer, with the
  [Better BibTeX](https://retorque.re/zotero-better-bibtex/) add-on, which
  gives each work its citation key and answers the searches. It was tested
  with Zotero 10 and 11 and Better BibTeX 9.0.

The package only talks to Zotero, at `127.0.0.1`. It never changes anything
in your libraries.

On a computer that several people use at the same time, any of them can
listen on that port before Zotero starts, and would then get your searches
and answer them. Zotero has no password there, so open it before searching;
`C-c b ?` says whether Zotero and Better BibTeX answer.

## Installation

With `use-package` and straight.el:

```elisp
(use-package zotero-cite
  :straight (:host github :repo "nivaca/zotero-cite")
  :bind-keymap ("C-c b" . zotero-cite-map)
  :hook ((LaTeX-mode org-mode markdown-mode nxml-mode) . zotero-cite-mode))
```

Without a package manager, from a folder with the source:

```elisp
(add-to-list 'load-path "~/path/to/zotero-cite")
(require 'zotero-cite)
(keymap-global-set "C-c b" zotero-cite-map)
(add-hook 'LaTeX-mode-hook #'zotero-cite-mode)
```

`M-x zotero-cite-check` says whether Zotero and Better BibTeX answer, which
libraries there are, and which `.bib` file the document uses.

## Commands

The keys are those of `zotero-cite-map`, after the prefix you chose.

| Key | Command | What it does |
|---|---|---|
| `i` | `zotero-cite-insert` | Search a work and cite it |
| `e` | `zotero-cite-edit` | Change the pages, or the text before, of the citation at point |
| `k` | `zotero-cite-remove` | Take the work at point out of its citation |
| `p` | `zotero-cite-pick` | Cite with Zotero's own citation window |
| `s` | `zotero-cite-insert-selected` | Cite what is selected in Zotero's window |
| `t` | `zotero-cite-insert-template` | Cite with a Tempel template |
| `r` | `zotero-cite-insert-reference` | Insert the formatted reference of a work |
| `l` | `zotero-cite-insert-bibliography` | Insert the references of all the works cited |
| `b` | `zotero-cite-update-bib` | Bring the works cited into the `.bib` file |
| `o` | `zotero-cite-open` | Open the PDF of the work at point, in Zotero or in Emacs |
| `z` | `zotero-cite-show` | Show the work at point in Zotero |
| `?` | `zotero-cite-check` | Check the connection |

### Citing

Type any words of the author, the title or the year, in any order and
without accents if you like, or the citation key. Before you type anything,
the last works cited are offered.

Then come the pages. Write only the numbers, `12` or `12-15`, and each syntax
gets what it expects: `[12--15]` in LaTeX, `pp. 12-15` in Org and Markdown.
Any other text goes as it is: `chap. 3`, `fol. 12r`, `1094a1`, or
`12, my italics`.

![The question about the pages, answered with 20-23](docs/img/pages.png)

![The citation in the document, a cite command with its pages and key](docs/img/cited.png)

If point is on a citation, or just after it, the new work is added to it:
`\cite[3]{A}` becomes `\cites[3]{A}[12]{B}`.

With `C-u`, the command also asks for the text before (“see”), goes on
asking for works until you finish, and in LaTeX asks for the command.

| Syntax | Example |
|---|---|
| LaTeX | `\cite[see][12--15]{Nash1960}` |
| Org | `[cite:see @Nash1960 pp. 12-15]` |
| Markdown | `[see @Nash1960, pp. 12-15]` |
| XML | `<bibl>see <ref target="#Nash1960">Nash 1960</ref>, <citedRange unit="page" from="12" to="15">12-15</citedRange></bibl>` |

The dates of Zotero 11 are written whole in the list and in XML: `1995–1996`,
`ca. 1995`, `429 BC`, or the exact text of a date between quotation marks.

In LaTeX the command is `\cite`, or `\citep` if the document loads natbib.
`zotero-cite-latex-command` sets another, such as `"autocite"`, for all
documents or, as a local variable, for one. In XML the citation follows a
template, `zotero-cite-xml-template`, whose fields are explained in its
documentation (`C-h v`). A citation in XML is edited by hand, in the text itself.

### With Zotero's own window

If you prefer the citation window that Zotero shows in a word processor,
`zotero-cite-pick` (`p`) opens it. Search there, and choose a work with Enter:

![Zotero's citation window, with two works found for “quine”](docs/img/pick-search.png)

Then type the pages, and look for more works if you want. Enter, with nothing
left to choose, accepts the citation:

![The same window, with the work chosen and its pages](docs/img/pick-pages.png)

The citation is inserted in the syntax of the document, as with
`zotero-cite-insert`: here, `\cite[20--23]{Quine1951}`. The formatted text
below the works is only Zotero's preview.

### Completing the keys

With `zotero-cite-mode` on, `completion-at-point` (`C-M-i`, or as you type
with Corfu) completes the key inside a citation: after `\cite{`, `[cite:@`
or `@`. What you type is searched as above, so `\cite{aquinas` also
offers the works with that word in the title. With Zotero closed it offers
nothing, and the other completions of the buffer go on.

![Inside \cite{aquinas}, a list with the two works that have that word in the
title](docs/img/complete.png)

### Templates

With [Tempel](https://github.com/minad/tempel) installed and
`zotero-cite-mode` on, a template can cite: it has the element
`(zotero FIELD)`. In your own templates file, for example:

```elisp
latex-mode

(see "\\footnote{See " (zotero authors) ", " (zotero title) (zotero pages ", ") ".}")

nxml-mode

(mybibl "<bibl><ref target=\"#" (zotero id) "\"/>" (zotero range) "</bibl>")
```

The work is asked once in each template, and then its pages, if some element
needs them. The fields are:

| Field | What it puts |
|---|---|
| `cite` | The whole citation, as `zotero-cite-insert` writes it |
| `key` | The citation key |
| `pages` | The pages, or the text given in their place |
| `authors`, `year`, `title` | The short authors, the year, the title |
| `reference` | The formatted reference |
| `id`, `range` | In XML, the key as an `xml:id`, and the pages in a `<citedRange>` |
| `link` | The `zotero://` link of the work |

Any other name is looked for among the data of the work: `publisher`, `DOI`,
`container-title`. With two strings after it, as in `(zotero pages "[" "]")`,
these go around the field, and disappear with it when it is empty. What the
syntax reserves (`&` in LaTeX or XML) is escaped.

`zotero-cite-insert-template` (`t`) offers all the templates that cite, yours
and these ones, which can be changed in `zotero-cite-templates`:

| Template | Syntaxes | What it writes |
|---|---|---|
| `ztext` | LaTeX, Org, Markdown | A citation in the text: `\textcite`, `[cite/t:…]`, `@key` |
| `zfoot` | LaTeX, XML | A citation in a footnote |
| `zname` | LaTeX | Only the author, `\citeauthor` |
| `zquote` | All | A quotation, with the region in it, and its citation |

![The four templates offered in a LaTeX document](docs/img/templates.png)

With `zquote`, a quotation selected in a TEI file…

![A phrase selected inside a paragraph in TEI](docs/img/region.png)

…goes inside a `<cit>`, with its citation:

![The same phrase inside cit and quote, followed by the bibl](docs/img/quote.png)

They also expand by name, as any other template of Tempel. That way the
questions come when part of the text is already written: if you cancel, undo
to remove it. `zotero-cite-insert-template` asks first.

To write every new citation with a template of yours, name it in
`zotero-cite-insert-with`:

```elisp
(setopt zotero-cite-insert-with '((xml . mybibl)))
```

### The `.bib` file

`zotero-cite-update-bib` looks for the file that the document declares
(`\addbibresource`, `\bibliography`, `#+bibliography:` or `bibliography:` in
the YAML header; in a chapter, through AUCTeX's `TeX-master`) and brings into
it the works cited. If the document declares none, it asks for one; you
must then add the declaration to the document.

What happens with the file depends on who made it:

- **A file made by this command** has a first line that says so. It is
  written again each time with fresh entries from Zotero, and keeps those
  that other chapters may cite. With `C-u` it keeps only what this document
  cites. When `zotero-cite-mode` is on, saving the document adds the works
  cited since the last time.
- **Any other `.bib` file** is never rewritten. The entries it lacks are
  added at its end, and only when you use the command.

The same key can exist in two libraries. The one you chose the work from is
noted in the file, so that it is not mistaken later.

### Formatted references

`zotero-cite-insert-reference` and `zotero-cite-insert-bibliography` ask
Zotero for the references in the CSL style of `zotero-cite-style`
(`chicago-author-date` by default), with their italics in the syntax of the
document. In XML, the bibliography is a `<listBibl>` where each `<bibl>` has
the `xml:id` that the citations point to. A key that is not a valid `xml:id`
is changed: `Kant:1992` gives `Kant_1992`.

Zotero writes the references in its own language; set `zotero-cite-locale`
to `"en-US"`, for example, for another one. Each reference is formatted on its
own, so numeric styles lose their numbers.

## Options

`M-x customize-group RET zotero-cite` shows them all. The main ones:

| Option | Meaning |
|---|---|
| `zotero-cite-libraries` | Libraries to use, the preferred one first; all by default |
| `zotero-cite-ask-pages` | Whether to ask for the pages |
| `zotero-cite-latex-command` | LaTeX command of new citations |
| `zotero-cite-xml-template` | How a citation is written in XML |
| `zotero-cite-templates` | The ready templates, for each syntax |
| `zotero-cite-insert-with` | Template that `zotero-cite-insert` uses, for each syntax |
| `zotero-cite-style`, `zotero-cite-locale` | Style and language of the references |
| `zotero-cite-syntax` | Syntax to use, whatever the mode (it can be set per file) |
| `zotero-cite-open-in` | Whether PDFs open in Zotero or in Emacs |
| `zotero-cite-program` | Program that opens `zotero://` links |

## Limits

- Zotero is searched by author, title, year and key. The title of the
  journal or the book helps to narrow a search, but not on its own.
- To open the PDFs of a group library, Zotero must allow it: in its settings,
  under Advanced, “Allow other applications on this computer to communicate
  with Zotero”. Without it, `zotero-cite-open` shows the work in Zotero
  instead. The PDFs of your own library open either way.
- The citations are not linked to Zotero as those of a word processor are:
  LaTeX, Org or Pandoc format them when the document is exported.

## Tests

```sh
python3 tools/test.py
```

It runs each test in an Emacs of its own, several at once, with Python 3.14
or later. Those of the templates are skipped if Tempel is not in
`$TEMPEL_DIR` nor in the folder of straight.el. The tests bring a false
Zotero; with `ZOTERO_CITE_LIVE=1` they also ask the real one (at the port
`ZOTERO_CITE_PORT`, if given), without changing anything.

`tools/screenshots.py` takes the pictures of this page again, in a virtual
display and with a few sample works in place of Zotero. The two of Zotero's
window are not among them: they were taken by hand in Zotero 11.

`tools/release.py` makes, signs and publishes a version.

Since 0.2.6 the source of each version is also kept on Zenodo, signed:
[10.5281/zenodo.25813354](https://doi.org/10.5281/zenodo.25813354) (this DOI
always leads to the newest version).

## License

Copyright (C) 2026 Nicolas Vaughan <nicolasvaughan@proton.me>

This program is free software: you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See the [GNU General Public License](LICENSE) for more
details.
