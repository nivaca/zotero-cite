# zotero-cite

*(English: [README.md](README.md))*

Busca en las bibliotecas de Zotero desde Emacs, mientras se escribe, e inserta
la cita en la sintaxis del documento: LaTeX (biblatex o natbib), Org,
Markdown (Pandoc) o XML (TEI). También inserta referencias con formato,
mantiene al día el archivo `.bib` del documento y abre en Zotero las obras
citadas.

![Emacs con un documento de LaTeX; abajo, las obras encontradas con “quine”,
con sus claves, revistas y bibliotecas](docs/img/search.png)

Hay un [manual del usuario](docs/MANUAL_es.pdf), completo y con índice
alfabético, y una [hoja de
referencia](docs/cheatsheet/zotero-cite-cheatsheet_es.pdf) de dos páginas.

## Qué necesita

- Emacs 31.1 o posterior. No depende de ningún otro paquete; con Vertico los
  resultados aparecen mientras se escribe, y con el minibuffer normal, al
  pulsar `TAB`.
- [Tempel](https://github.com/minad/tempel), solo para las plantillas.
- Zotero, abierto en el mismo computador, con el complemento
  [Better BibTeX](https://retorque.re/zotero-better-bibtex/), que le da a
  cada obra su clave de cita y responde a las búsquedas. Está probado con
  Zotero 10 y 11 y Better BibTeX 9.0.

El paquete solo habla con Zotero, en `127.0.0.1`, y nunca cambia nada en las
bibliotecas. Sus mensajes están en inglés.

En un computador que varias personas usan a la vez, cualquiera de ellas
puede ocupar ese puerto antes de que arranque Zotero; recibiría entonces las
búsquedas y las respondería. Zotero no pide ahí ninguna contraseña, así que
conviene abrirlo antes de buscar; `C-c b ?` dice si Zotero y Better BibTeX
responden.

## Instalación

Con `use-package` y straight.el:

```elisp
(use-package zotero-cite
  :straight (:host github :repo "nivaca/zotero-cite")
  :bind-keymap ("C-c b" . zotero-cite-map)
  :hook ((LaTeX-mode org-mode markdown-mode nxml-mode) . zotero-cite-mode))
```

Sin gestor de paquetes, desde una carpeta con el código:

```elisp
(add-to-list 'load-path "~/ruta/a/zotero-cite")
(require 'zotero-cite)
(keymap-global-set "C-c b" zotero-cite-map)
(add-hook 'LaTeX-mode-hook #'zotero-cite-mode)
```

`M-x zotero-cite-check` dice si Zotero y Better BibTeX responden, qué
bibliotecas hay y qué archivo `.bib` usa el documento.

## Comandos

Las teclas son las de `zotero-cite-map`, después del prefijo que
se haya elegido.

| Tecla | Comando | Qué hace |
|---|---|---|
| `i` | `zotero-cite-insert` | Busca una obra y la cita |
| `e` | `zotero-cite-edit` | Cambia las páginas, o el texto previo, de la cita donde está el cursor |
| `k` | `zotero-cite-remove` | Saca de su cita la obra donde está el cursor |
| `p` | `zotero-cite-pick` | Cita con la ventana del propio Zotero |
| `s` | `zotero-cite-insert-selected` | Cita lo que esté seleccionado en Zotero |
| `t` | `zotero-cite-insert-template` | Cita con una plantilla de Tempel |
| `r` | `zotero-cite-insert-reference` | Inserta la referencia de una obra, con formato |
| `l` | `zotero-cite-insert-bibliography` | Inserta las referencias de todas las obras citadas |
| `b` | `zotero-cite-update-bib` | Trae las obras citadas al archivo `.bib` |
| `o` | `zotero-cite-open` | Abre el PDF de la obra citada, en Zotero o en Emacs |
| `z` | `zotero-cite-show` | Muestra en Zotero la obra citada |
| `?` | `zotero-cite-check` | Comprueba la conexión |

### Citar

Escriba palabras del autor, del título o del año, en cualquier orden y sin
tildes si quiere, o la clave de la cita. Antes de que escriba nada aparecen
las últimas obras citadas.

Luego vienen las páginas. Basta con los números, `12` o `12-15`, y cada
sintaxis recibe lo que espera: `[12--15]` en LaTeX, `pp. 12-15` en Org y
Markdown. Cualquier otro texto queda tal cual: `cap. 3`, `fol. 12r`, `1094a1`
o `12, cursivas mías`.

![La pregunta por las páginas, respondida con 20-23](docs/img/pages.png)

![La cita en el documento, un comando cite con sus páginas y su clave](docs/img/cited.png)

Si el cursor está en una cita, o justo después, la obra nueva se suma a ella:
`\cite[3]{A}` se convierte en `\cites[3]{A}[12]{B}`.

Con `C-u`, el comando pregunta además por el texto previo (“véase”), sigue
pidiendo obras hasta que usted termine y, en LaTeX, pregunta qué comando usar.

| Sintaxis | Ejemplo |
|---|---|
| LaTeX | `\cite[véase][12--15]{Nash1960}` |
| Org | `[cite:véase @Nash1960 pp. 12-15]` |
| Markdown | `[véase @Nash1960, pp. 12-15]` |
| XML | `<bibl>véase <ref target="#Nash1960">Nash 1960</ref>, <citedRange unit="page" from="12" to="15">12-15</citedRange></bibl>` |

Las fechas de Zotero 11 salen enteras en la lista y en XML: `1995–1996`,
`ca. 1995`, `429 BC`, o el texto exacto de una fecha entre comillas.

En LaTeX el comando es `\cite`, o `\citep` si el documento carga natbib. Con
`zotero-cite-latex-command` se elige otro, por ejemplo `"autocite"`, para
todos los documentos o, como variable local, para uno solo. En XML la cita
sigue una plantilla, `zotero-cite-xml-template`, cuyos campos explica su
documentación (`C-h v`). Las citas en XML se corrigen a mano, en el texto.

### Con la ventana de Zotero

Si prefiere la ventana de citas que Zotero muestra en un procesador de
texto, `zotero-cite-pick` (`p`) la abre. Busque en ella y elija una obra con
Intro:

![La ventana de citas de Zotero, con dos obras encontradas con “quine”](docs/img/pick-search.png)

Después escriba las páginas, y busque más obras si quiere. Cuando ya no
queda nada por elegir, Intro acepta la cita:

![La misma ventana, con la obra elegida y sus páginas](docs/img/pick-pages.png)

La cita queda en la sintaxis del documento, igual que con
`zotero-cite-insert`: aquí, `\cite[20--23]{Quine1951}`. El texto con formato
que aparece debajo de las obras es solo la vista previa de Zotero.

### Completar las claves

Con `zotero-cite-mode` activo, `completion-at-point` (`C-M-i`, o a
medida que se escribe, con Corfu) completa la clave dentro de una cita: después de
`\cite{`, de `[cite:@` o de `@`. La búsqueda es la misma de antes, así que
`\cite{aquinas` ofrece también las obras que tienen esa palabra en el
título. Si Zotero está cerrado no ofrece nada, y siguen las demás formas de
completar del buffer.

![Dentro de \cite{aquinas}, una lista con las dos obras que tienen esa palabra
en el título](docs/img/complete.png)

### Plantillas

Si [Tempel](https://github.com/minad/tempel) está instalado y
`zotero-cite-mode` activo, una plantilla puede citar con el elemento
`(zotero CAMPO)`. Por ejemplo, en el archivo de plantillas propio:

```elisp
latex-mode

(vease "\\footnote{Véase " (zotero authors) ", " (zotero title) (zotero pages ", ") ".}")

nxml-mode

(mibibl "<bibl><ref target=\"#" (zotero id) "\"/>" (zotero range) "</bibl>")
```

Cada plantilla pregunta una sola vez por la obra, y después por las páginas,
si algún elemento las necesita. Los campos son estos:

| Campo | Qué pone |
|---|---|
| `cite` | La cita completa, como la escribe `zotero-cite-insert` |
| `key` | La clave de la cita |
| `pages` | Las páginas, o el texto que se haya dado en su lugar |
| `authors`, `year`, `title` | Los autores abreviados, el año, el título |
| `reference` | La referencia con formato |
| `id`, `range` | En XML, la clave como `xml:id` y las páginas en un `<citedRange>` |
| `link` | El enlace `zotero://` de la obra |

Cualquier otro nombre se busca entre los datos de la obra: `publisher`,
`DOI`, `container-title`. Si lleva detrás dos cadenas, como en
`(zotero pages "[" "]")`, estas rodean el campo y desaparecen con él cuando
está vacío. Lo que la sintaxis reserva (`&` en LaTeX o en XML) se escapa.

`zotero-cite-insert-template` (`t`) ofrece todas las plantillas que citan:
las propias y las que siguen, que se pueden cambiar en
`zotero-cite-templates`.

| Plantilla | Sintaxis | Qué escribe |
|---|---|---|
| `ztext` | LaTeX, Org, Markdown | Una cita en el texto: `\textcite`, `[cite/t:…]`, `@clave` |
| `zfoot` | LaTeX, XML | Una cita en nota al pie |
| `zname` | LaTeX | Solo el autor, `\citeauthor` |
| `zquote` | Todas | Una cita textual, con la región dentro, y su referencia |

![Las cuatro plantillas que se ofrecen en un documento de LaTeX](docs/img/templates.png)

Con `zquote`, una frase seleccionada en un archivo TEI…

![Una frase seleccionada dentro de un párrafo en TEI](docs/img/region.png)

…queda dentro de un `<cit>`, con su referencia:

![La misma frase dentro de cit y quote, seguida del bibl](docs/img/quote.png)

También se expanden por su nombre, como cualquier plantilla de Tempel. En
ese caso las preguntas llegan cuando parte del texto ya está escrita: si
cancela, deshaga para quitarla. `zotero-cite-insert-template` pregunta
antes.

Para que todas las citas nuevas salgan con una plantilla propia, póngala en
`zotero-cite-insert-with`:

```elisp
(setopt zotero-cite-insert-with '((xml . mibibl)))
```

### El archivo `.bib`

`zotero-cite-update-bib` busca el archivo que declara el documento
(`\addbibresource`, `\bibliography`, `#+bibliography:` o `bibliography:` en
el encabezado YAML; en un capítulo, por medio de `TeX-master`, de AUCTeX) y
trae a él las obras citadas. Si el documento no declara ninguno, pregunta
cuál usar; la declaración la tiene que añadir usted.

Lo que pasa con el archivo depende de quién lo hizo:

- **Un archivo hecho por este comando** lo dice en su primera línea. Se
  escribe de nuevo cada vez, con las entradas recién traídas de Zotero, y
  conserva las que otros capítulos puedan citar. Con `C-u` deja solo las que
  cita este documento. Con `zotero-cite-mode` activo, al guardar el documento
  se añaden las obras citadas desde la última vez.
- **Cualquier otro archivo `.bib`** no se reescribe nunca. Las entradas que
  le faltan van al final, y solo cuando se usa el comando.

Una misma clave puede existir en dos bibliotecas. El archivo anota de
cuál se eligió la obra, para no confundirlas después.

### Referencias con formato

`zotero-cite-insert-reference` y `zotero-cite-insert-bibliography` le piden
a Zotero las referencias en el estilo CSL de `zotero-cite-style`
(`chicago-author-date`, si no se cambia), con las cursivas en la sintaxis
del documento. En XML, la bibliografía es un `<listBibl>` en el que cada
`<bibl>` lleva el `xml:id` al que apuntan las citas. Una clave que no sirve
como `xml:id` se cambia: `Kant:1992` da `Kant_1992`.

Zotero escribe las referencias en su propio idioma; para otro, ponga por
ejemplo `"es-ES"` en `zotero-cite-locale`. Cada referencia se compone por
separado, de modo que los estilos numéricos pierden los números.

## Opciones

`M-x customize-group RET zotero-cite` las muestra todas. Las principales:

| Opción | Qué significa |
|---|---|
| `zotero-cite-libraries` | Bibliotecas que se usan, la preferida primero; si no se dice nada, todas |
| `zotero-cite-ask-pages` | Si se pregunta por las páginas |
| `zotero-cite-latex-command` | Comando de LaTeX de las citas nuevas |
| `zotero-cite-xml-template` | Cómo se escribe una cita en XML |
| `zotero-cite-templates` | Las plantillas ya hechas, para cada sintaxis |
| `zotero-cite-insert-with` | Plantilla que usa `zotero-cite-insert`, para cada sintaxis |
| `zotero-cite-style`, `zotero-cite-locale` | Estilo e idioma de las referencias |
| `zotero-cite-syntax` | Sintaxis que se usa, sea cual sea el modo (se puede fijar por archivo) |
| `zotero-cite-open-in` | Si los PDF se abren en Zotero o en Emacs |
| `zotero-cite-program` | Programa que abre los enlaces `zotero://` |

## Límites

- En Zotero se busca por autor, título, año y clave. El título de la revista
  o del libro ayuda a acotar una búsqueda, pero no basta por sí solo.
- Para abrir los PDF de una biblioteca de grupo, Zotero tiene que
  permitirlo: en su configuración, en la sección de opciones avanzadas, la
  casilla que en inglés dice “Allow other applications on this computer to
  communicate with Zotero”. Sin ella, `zotero-cite-open` muestra la obra en
  Zotero. Los PDF de la biblioteca personal se abren en cualquier caso.
- Las citas no quedan enlazadas con Zotero, como las de un procesador de
  texto: les dan formato LaTeX, Org o Pandoc al exportar el documento.

## Pruebas

```sh
python3 tools/test.py
```

Corre cada prueba en un Emacs propio, varias a la vez, con Python 3.14 o
posterior. Las de las plantillas se saltan si Tempel no está en `$TEMPEL_DIR`
ni en la carpeta de straight.el. Las pruebas traen un Zotero falso; con
`ZOTERO_CITE_LIVE=1` le preguntan también al verdadero (en el puerto
`ZOTERO_CITE_PORT`, si se da), sin cambiar nada.

`tools/screenshots.py` vuelve a hacer las capturas de esta página en una
pantalla virtual, con unas pocas obras de muestra en lugar de Zotero. Las dos
de la ventana de Zotero no salen de ahí: están hechas a mano en Zotero 11.

`tools/release.py` prepara, firma y publica una versión.

Desde la 0.2.6, el código de cada versión se guarda también en Zenodo,
firmado: [10.5281/zenodo.25813354](https://doi.org/10.5281/zenodo.25813354)
(este DOI lleva siempre a la versión más nueva).

## Licencia

Copyright (C) 2026 Nicolas Vaughan <nicolasvaughan@proton.me>

Este programa es software libre: puede redistribuirlo y modificarlo según
los términos de la Licencia Pública General de GNU publicada por la Free
Software Foundation, en su versión 3 o, si lo prefiere, en cualquier versión
posterior.

Se distribuye con la esperanza de que sea útil, pero SIN NINGUNA GARANTÍA, ni
siquiera la garantía implícita de COMERCIABILIDAD o de IDONEIDAD PARA UN FIN
DETERMINADO. Los detalles están en la [Licencia Pública General de
GNU](LICENSE).
