Software libre que usa zotero-cite
==================================

zotero-cite es software libre, bajo la Licencia Pública General de GNU,
versión 3 o posterior (GPL-3.0-or-later).  El paquete es un solo archivo,
`zotero-cite.el`.  Ninguno de los programas siguientes está copiado en él;
cada uno se instala aparte y conserva su licencia.

| Software | Para qué se usa | Licencia |
|---|---|---|
| [GNU Emacs](https://www.gnu.org/software/emacs/) 31.1 o posterior, con sus bibliotecas (`external-completion`, de João Távora, `cl-lib`, `seq`, `subr-x`) | El editor y la búsqueda en el minibuffer | GPL-3.0-or-later |
| [Zotero](https://www.zotero.org/), de la Corporation for Digital Scholarship | Guarda las obras y da formato a las referencias | AGPL-3.0 |
| [Better BibTeX for Zotero](https://github.com/retorquere/zotero-better-bibtex), de Emiliano Heyns | Da las claves de cita, responde las búsquedas y exporta las entradas del `.bib`.  Se leyó su código para saber cómo responde su interfaz JSON-RPC; no se copió nada | MIT |

Lo que se aprendió de otros proyectos
-------------------------------------

[emacs-zotero](https://gitlab.com/fvdbeek/emacs-zotero) (el paquete
`zotero`), de Folkert van der Beek, GPL-3.0-or-later, sirve para recorrer y
editar las bibliotecas de Zotero desde Emacs.  Se leyó su código y no se copió
nada.  De él vienen tres ideas: pedir a la API de Zotero los adjuntos de una
obra (aquí, a la local), dejar elegir el programa que los abre y quitar de
los títulos las etiquetas HTML.

[zotxt-emacs](https://github.com/egh/zotxt-emacs), de Erik Hetzner,
GPL-3.0-or-later, cita desde Zotero en Markdown y lo enlaza desde Org.
También se leyó su código, sin copiar nada.  De él vienen otras tres ideas:
completar las claves en el texto, citar las obras seleccionadas en Zotero y
preguntar qué archivo abrir cuando una obra tiene varios.

Lo que puede usar
-----------------

[Tempel](https://github.com/minad/tempel), de Daniel Mendler,
GPL-3.0-or-later, inserta las plantillas.  No viene incluido, y sin él solo
faltan las plantillas.

Lo que se usa para probarlo
---------------------------

| Software | Para qué se usa | Licencia |
|---|---|---|
| ERT (parte de GNU Emacs) | Las pruebas de `test/zotero-cite-tests.el` | GPL-3.0-or-later |
| [Python](https://www.python.org/) 3.14 o posterior | Corre las pruebas en paralelo (`tools/test.py`) | PSF-2.0 |
| [package-lint](https://github.com/purcell/package-lint), de Steve Purcell | Revisa las convenciones de los paquetes de Emacs | GPL-3.0-or-later |
| [Vertico](https://github.com/minad/vertico) y [Corfu](https://github.com/minad/corfu), de Daniel Mendler | Muestran las listas en las capturas (`tools/screenshots.py`) | GPL-3.0-or-later |
| [Modus themes](https://protesilaos.com/emacs/modus-themes), de Protesilaos Stavrou (parte de GNU Emacs) | Los colores de las capturas | GPL-3.0-or-later |
| [ImageMagick](https://imagemagick.org/), [xdotool](https://github.com/jordansissel/xdotool), de Jordan Sissel, y [Xvfb](https://www.x.org/) | Hacen las capturas en una pantalla virtual | ImageMagick, BSD-3-Clause y MIT |

Con qué se hacen los manuales
-----------------------------

Los manuales y las hojas de referencia se componen con LuaLaTeX, latexmk y
makeindex, de [TeX Live](https://tug.org/texlive/) (cada paquete tiene su
propia licencia libre).  Sus PDF llevan dentro partes de estas letras:

| Letra | Dónde | Licencia |
|---|---|---|
| [Junicode](https://github.com/psb1558/Junicode-font), de Peter S. Baker | Los manuales | OFL-1.1 |
| [DejaVu Sans Mono](https://dejavu-fonts.github.io/), de los autores de DejaVu, a partir de Bitstream Vera | El código de los manuales | Bitstream Vera, y dominio público |
| [Fira Sans y Fira Mono](https://github.com/mozilla/Fira), de Erik Spiekermann, Ralph du Carrois y Carrois Apostrophe, para Mozilla | Las hojas de referencia | OFL-1.1 |
