How zotero-cite was made
========================

zotero-cite is an Emacs package that searches the libraries of Zotero from
the minibuffer and inserts the citation in the syntax of the document:
LaTeX, Org, Markdown or TEI XML.  Nicolas Vaughan made it in December 2026,
to have in Emacs what Zotero's add-in gives in LibreOffice: to look for a
work and cite it without leaving the text.  Here I explain how it was made,
in twelve stages.

zotero-cite is free software, under the GNU General Public License, version
3 or later, like Emacs itself.  It talks to Zotero (AGPL, version 3) through
its add-on Better BibTeX (MIT licence), and uses no other library.  The full
list, with the tools used to test it, is in `docs/THIRD-PARTY.md`.

Nicolas Vaughan is Associate Professor of Literature at the School of Arts
and Humanities of the Universidad de los Andes, Bogotá, Colombia.

1. Three designs
----------------

Zotero can be reached from another program in several ways, and I weighed
three.  The first was to open Zotero's own citation window from Emacs, and
insert what it gives; it is little work, but one leaves the editor for each
citation.  The second was to search from the minibuffer and leave the format
of the citations to LaTeX, Org or Pandoc.  The third was to implement the
protocol of the word processors, where Zotero itself writes the citations
and the bibliography.  This last one needs hidden fields in the document,
and a plain text has nowhere to hide them.

I chose the second, and kept the first as one more command,
`zotero-cite-pick`.

2. The search
-------------

Better BibTeX answers requests in JSON at a local port, and one of its
methods is a search.  It finds one word well, but nothing when there are
two: “nash” gave five works, and “nash 1960” none.  So the package asks
each word on its own and crosses the answers.  A work stays if every word is
in Zotero's answer for that word or in the data of the work, which also
allows to narrow a search with the title of a journal, and to forget the
accents.

The list in the minibuffer uses `external-completion`, a library of Emacs
for tables that another program filters.  The results come while one types,
with Vertico, and no package is required.  Each answer takes less than a
tenth of a second in a library of some 1400 works.  The connection is a
small HTTP client of its own, which closes cleanly when a new key interrupts
a search.

3. The citations
----------------

Each syntax has a reader and a writer, and between them there is one
structure: the works, each with its pages and the text before it.  Adding a
second work, changing the pages or removing a work is then the same
operation everywhere: read, change, write.  In LaTeX this turns
`\autocite[3]{A}` into `\autocites[3]{A}[12]{B}`.

The pages are written as numbers, and each syntax gets its form of them.
The package has to know what is a page and what is not: “12-15” takes a
“pp.” in Org and Markdown, but “1094a1”, “1.2.3” and “12r” do not.

XML has no syntax of its own for citations, so there they follow a template.
The one that comes with the package gives a TEI `<bibl>` with a `<ref>` and a
`<citedRange>`, which I validated with the schema of the TEI.  Some of my
keys, such as `Kant:1992`, are not valid as `xml:id`, and are changed.

4. The .bib file
----------------

LaTeX, Org and Pandoc need a `.bib` file, and the package makes it with the
works that the document cites.  Here the danger was to destroy a file kept by
hand.  A file made by the package says so in its first line, and only such a
file is written again; to any other, the package adds the entries it lacks,
at the end.

The other problem was that a key can exist in two libraries, for two
different editions.  The file notes the library of each entry, so that the
work chosen today is not changed for its namesake tomorrow.

5. The references
-----------------

Zotero also gives the formatted reference, in HTML and in any style that is
installed.  The package turns its italics, small capitals and superscripts
into those of each syntax.  In TEI, `zotero-cite-insert-bibliography` makes
the whole `<listBibl>`, with the `xml:id` that the citations point to.

Two commands take the work at point to Zotero, one to see it and one to open
its PDF.  Better BibTeX tells the attachments of the personal library only,
so at first both did the same for the works of a group.

6. Zotero 11
------------

Zotero 11 came out in the same days, and I tried the package with it in a
separate copy, with an empty library.  The search and the exports had not
changed, but two things were wrong.  The new dates came out badly: a range
kept only its first year, and 429 BC was “-429”.  And the citation window
gave the key under another name than I expected, so the citation was
written without it.  Both are corrected, and a work without a key is now
refused.

7. Tips from two packages
-------------------------

Before the first release I read emacs-zotero, by Folkert van der Beek, a
browser and editor of Zotero libraries for Emacs.  It does not cite, but
three ideas of it were useful.  It asks Zotero's web API for the attachments
of a work; Zotero offers the same API in the computer itself, and there the
files of the groups are too, if Zotero allows other programs to ask.  It
lets one choose where the files open, and now a PDF can open in Emacs.  And
it takes the HTML tags out of the titles, which I had left in.

Then I read zotxt-emacs, by Erik Hetzner, which cites in Markdown and Org.
From it come the completion of the keys in the text, the command that cites
what is selected in Zotero, and the question about which file to open when a
work has several.  In zotxt the completion looks only at the keys; here it
uses the same search as the rest, so a word of the title is enough.

8. Templates
------------

After the first release I wanted to cite from my templates of Tempel, the
package by Daniel Mendler, which I already used for XML.  Tempel lets a package add elements of its own, so I added one,
`(zotero FIELD)`: the first one in a template asks for the work, and the
others use the same answer.  It keeps the answer in the template itself, as a
field without text, and in this way two templates never mix their works.

My first version went into an endless loop.  Tempel calls an element with one
argument, and passes the fields of the template only if that call fails;
mine accepted both forms, so it never received the fields and asked for them
again and again.

Tempel asks its questions when part of the text is already in the buffer.
The command `zotero-cite-insert-template` asks before, so that nothing is left
if one cancels.

9. Pictures
-----------

The README explained in words what is much easier to see, so I added
pictures.  I did not want my own library in them, nor to take them again by
hand after each change.  A script, `tools/screenshots.py`, opens a clean
Emacs in a virtual display, types the keys and saves each step.  The works
come from a small server that answers like Zotero, with a few books and
articles that any philosopher knows.  Only the two pictures of Zotero's own
window are made by hand, in a Zotero 11 with the same works.

10. A faster search
-------------------

With the commands settled, I measured where the time went, with an invented
library of 3000 works that all matched.  Zotero was not the slow part.  With
each key pressed the package took the accents away again from every author
and title, and this alone needed half a second.  Now each work is prepared
once in a search, and only the characters outside ASCII are decomposed, each
of them one time.  The lists of keys of the `.bib` file are compared with a
table, because comparing all with all was slow in a document with 2000
citations.

I tried also to ask Zotero for all the words of a search at the same time.
It answers them one after another anyway, so I left that part as it was.

A new test found an old mistake: the Greek iota disappeared with the accents,
since Emacs takes it for the capital of one of them, the iota subscript.

The package never changed anything in the library, but only because I had
written no call that did.  Now it has a list of the six methods of Better
BibTeX that it may use, all of them for reading, and refuses the others.

11. Documents and libraries of others
-------------------------------------

Until here I had thought of my own documents and my own library.  But a
document can come from another person, and in a group library any member can
write a title or a key.  I reviewed the code with this in mind.

A document could name a `.bib` file in another computer, and Emacs connected
to it on saving.  Now such a file is refused, and so is anything that is not
a regular file.  Some documents with thousands of brackets without their pair
took minutes, because each one was looked for until the end of the text; the
searches stop now at the next citation, or after 2000 characters.

The text of a work was escaped in LaTeX, but not inside a web address, and in
Org not at all.  Org has no escape character.  Its manual advises the zero
width space, which pdfLaTeX does not accept, so I put a zero width non-joiner
where a link, code or a macro would start.  My first attempt put it after the
colon of `elisp:`, and Org still made the link; a test that asks Org's own
parser showed it, and now it goes before.

I compared the old version with the new one in some 1700 titles and
references of my library: six results changed, by an invisible character or
an encoded sign, and none of the 1388 keys was refused.

12. A manual and a cheatsheet
-----------------------------

The README had become long, and still it did not have everything.  I wrote a
user manual of some twenty pages, in English and in Spanish, with the LaTeX
template of the manual of py-oxytempel, another program of mine: an example to
follow from the empty file to the bibliography, each command, each option, the
error messages with what to do about them, and an index.  The cheatsheet has
two pages, one to cite and one for the rest.

Before writing it I ran the examples against the false Zotero of the tests, so
that the citations in the manual are those that the package writes.  And to
keep them so, four new tests read the LaTeX files: they fail if an option or a
key is missing there, if a name does not exist, or if the version is another.

From this version on, the source of each release is deposited on Zenodo, which
keeps it and gives it a DOI, so that the package can be cited too.  The tool,
`tools/zenodo.py`, is the one of my other programs, and runs at the end of
`tools/release.py`.

Testing
-------

There are 75 tests.  They talk to a false Zotero, a small server inside the
same Emacs, that repeats the behaviour of the real one, with its searches
that fail with two words.  They check the search and the order of its
results, the round trip of the citations in LaTeX, Org and Markdown, the
insertion and the changes, the template of XML, the references, that the
manuals and the cheatsheets name every option and key, and above all what is
written in the `.bib` files and what is left alone.  One of them,
which runs only when asked, reads from the real Zotero.
`tools/test.py` runs each test in an Emacs of its own, many at once, in a few
seconds.  Another 28, in Python, check the deposit for Zenodo against a false
one, with a throwaway key.

I also used the package in a terminal with Vertico and my own library, and
passed its results to the programs that read them: Biber and LaTeX, Org's
parser, Pandoc's citeproc, and jing with the schema of the TEI.

The package is one file of some 2300 lines, `zotero-cite.el`; the tests have
some 1100; the manuals, some 1100 lines of LaTeX each.
