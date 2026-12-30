Open-source software used by zotero-cite
========================================

zotero-cite is free software, under the GNU General Public License,
version 3 or later (GPL-3.0-or-later).  The package is a single file,
`zotero-cite.el`.  None of the programs below is copied into it; each is
installed separately and keeps its own licence.

| Software | What it is used for | Licence |
|---|---|---|
| [GNU Emacs](https://www.gnu.org/software/emacs/) 31.1 or later, with its libraries (`external-completion`, by João Távora, `cl-lib`, `seq`, `subr-x`) | The editor, and the search in the minibuffer | GPL-3.0-or-later |
| [Zotero](https://www.zotero.org/), by the Corporation for Digital Scholarship | Keeps the works, and formats the references | AGPL-3.0 |
| [Better BibTeX for Zotero](https://github.com/retorquere/zotero-better-bibtex), by Emiliano Heyns | Gives the citation keys, answers the searches and exports the `.bib` entries.  Its source was read to learn how its JSON-RPC interface answers; no code was copied | MIT |

What was learnt from other projects
-----------------------------------

[emacs-zotero](https://gitlab.com/fvdbeek/emacs-zotero) (the package
`zotero`), by Folkert van der Beek, GPL-3.0-or-later, is a browser and editor
of Zotero libraries for Emacs.  Its source was read, and no code was copied.
Three ideas come from it: to ask Zotero's API for the attachments of a work
(here, the local one), to let one choose the program that opens them, and to
take the HTML tags out of the titles.

[zotxt-emacs](https://github.com/egh/zotxt-emacs), by Erik Hetzner,
GPL-3.0-or-later, cites from Zotero in Markdown and links to it from Org.
Its source was read too, and no code was copied.  Three more ideas come from
it: to complete the citation keys in the text, to cite the works selected in
Zotero, and to ask which file to open when a work has several.

What it can use
---------------

[Tempel](https://github.com/minad/tempel), by Daniel Mendler,
GPL-3.0-or-later, inserts the templates.  It is not included, and without it
only the templates are missing.

What is used to test it
-----------------------

| Software | What it is used for | Licence |
|---|---|---|
| ERT (part of GNU Emacs) | The tests in `test/zotero-cite-tests.el` | GPL-3.0-or-later |
| [Python](https://www.python.org/) 3.14 or later | Runs the tests in parallel (`tools/test.py`) | PSF-2.0 |
| [package-lint](https://github.com/purcell/package-lint), by Steve Purcell | Checks the conventions of Emacs packages | GPL-3.0-or-later |
| [Vertico](https://github.com/minad/vertico) and [Corfu](https://github.com/minad/corfu), by Daniel Mendler | Show the lists in the pictures (`tools/screenshots.py`) | GPL-3.0-or-later |
| [Modus themes](https://protesilaos.com/emacs/modus-themes), by Protesilaos Stavrou (part of GNU Emacs) | The colours of the pictures | GPL-3.0-or-later |
| [ImageMagick](https://imagemagick.org/), [xdotool](https://github.com/jordansissel/xdotool), by Jordan Sissel, and [Xvfb](https://www.x.org/) | Take the pictures in a virtual display | ImageMagick, BSD-3-Clause and MIT |

What the manuals are made with
------------------------------

The manuals and the cheatsheets are composed with LuaLaTeX, latexmk and
makeindex, of [TeX Live](https://tug.org/texlive/) (each package has its own
free licence).  Their PDF files carry parts of these typefaces:

| Typeface | Where | Licence |
|---|---|---|
| [Junicode](https://github.com/psb1558/Junicode-font), by Peter S. Baker | The manuals | OFL-1.1 |
| [DejaVu Sans Mono](https://dejavu-fonts.github.io/), by the DejaVu authors, from Bitstream Vera | The code in the manuals | Bitstream Vera, and public domain |
| [Fira Sans and Fira Mono](https://github.com/mozilla/Fira), by Erik Spiekermann, Ralph du Carrois and Carrois Apostrophe, for Mozilla | The cheatsheets | OFL-1.1 |
