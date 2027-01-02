# zotero-cite 0.2.7: descripción

## Análisis

zotero-cite es un paquete de Emacs que busca en las bibliotecas de Zotero desde el minibuffer e inserta la cita en la sintaxis del documento: LaTeX, Org, Markdown o XML (TEI). Fue desarrollado por Nicolas Vaughan en diciembre de 2026, para tener en Emacs lo que el complemento de Zotero ofrece en LibreOffice: buscar una obra y citarla sin salir del texto.

De ahí salieron los requisitos. La búsqueda tenía que responder mientras se escribe, en todas las bibliotecas, propias y de grupo; aceptar varias palabras en cualquier orden, con acentos o sin ellos; pedir las páginas y escribirlas como cada formato las espera; y permitir varias obras en una cita. Hacía falta también el archivo `.bib` que leen LaTeX, Org y Pandoc, sin poner en riesgo los que se llevan a mano, y las referencias con formato, que en TEI nadie más produce.

El paquete no escribe nada en Zotero.

## Diseño

Se consideraron tres diseños: abrir desde Emacs la ventana de citas de Zotero, buscar desde el minibuffer, o usar el protocolo de los procesadores de texto, en el que Zotero mismo redacta las citas. El último exige campos ocultos, que un texto plano no tiene dónde guardar. Se eligió el segundo, y el primero quedó como una orden más, `zotero-cite-pick`.

Todo está en un archivo, `zotero-cite.el`, con cuatro partes: la conexión con Zotero, por medio de la interfaz JSON-RPC de Better BibTeX; la búsqueda y la lista del minibuffer; la lectura y escritura de las citas; y las órdenes.

Cada sintaxis tiene un lector y un escritor, y entre ambos hay una sola estructura: las obras, cada una con sus páginas y el texto que la precede. Añadir una obra, cambiar sus páginas o quitarla es siempre leer, cambiar y volver a escribir. En XML, que no tiene una sintaxis de citas, se sigue una plantilla (`zotero-cite-xml-template`), y las citas ya escritas se corrigen a mano.

Un archivo `.bib` hecho por el paquete lo dice en su primera línea, y solo esos se reescriben. A cualquier otro se le añaden al final las entradas que le falten.

### Textos ajenos

Un documento puede venir de otra persona, y en una biblioteca de grupo cualquier miembro escribe títulos y claves. Por eso el texto de las obras se escapa en cada sintaxis, se rechaza la clave que cerraría la cita, y no se abre un `.bib` que el documento declare en otro computador o que no sea un archivo regular. En Org, que no tiene carácter de escape, un carácter invisible corta lo que sería un enlace o código.

## Implementación

Está escrito en Emacs Lisp, en unas 2300 líneas, sin más dependencias que Emacs 31.1 (Tempel es opcional); Zotero debe tener el complemento Better BibTeX.

### La búsqueda

Better BibTeX encuentra bien una palabra, pero nada cuando hay dos: “nash” daba cinco obras y “nash 1960”, ninguna. El paquete pregunta cada palabra por separado y cruza las respuestas. Una obra queda si cada palabra está en lo que respondió Zotero o en los datos de la obra, incluido el título de la revista. La lista usa `external-completion`, una biblioteca de Emacs para tablas que filtra otro programa. Cada respuesta tarda menos de una décima de segundo en una biblioteca de unas 1400 obras.

Los acentos no cuentan al buscar. Quitarlos es lo más lento de todo, así que cada obra se prepara una sola vez por búsqueda y solo se descomponen los caracteres que no son ASCII. Con 3000 obras encontradas, cada tecla pasó de medio segundo a unas centésimas.

### Solo lectura

La biblioteca de Zotero nunca se modifica. El paquete solo puede llamar a los seis métodos de Better BibTeX que figuran en `zotero-cite--read-methods`, todos de lectura; cualquier otro da un error antes de que salga nada de Emacs.

### Las páginas

“12-15” se escribe `[12--15]` en LaTeX, `pp. 12-15` en Org y Markdown, y `<citedRange unit="page" from="12" to="15">` en TEI. Lo que no son páginas (“1094a1”, “1.2.3”, “12r”, “chap. 3”) pasa tal cual.

### Claves repetidas

Una misma clave puede existir en dos bibliotecas para dos ediciones distintas. El archivo `.bib` anota de qué biblioteca salió cada entrada, de modo que la obra elegida no se cambie por su homónima en otra sesión.

### Las fechas

Zotero 11 admite intervalos, fechas aproximadas y años anteriores a Cristo. El paquete los escribe completos (`1995–1996`, `ca. 1995`, `429 BC`), y deja tal cual las fechas entre comillas.

### Las referencias

Zotero da la referencia en HTML, en cualquier estilo CSL instalado, y el paquete convierte cursivas, versalitas y superíndices a la sintaxis del documento. En TEI hace el `<listBibl>` completo. Una clave que no sirve de `xml:id`, como `Kant:1992`, se escribe `Kant_1992`.

### Completar las claves

Con `zotero-cite-mode`, `completion-at-point` completa la clave dentro de una cita. Lo escrito se busca igual que en `zotero-cite-insert`, así que basta una palabra del título. Si Zotero está cerrado no ofrece nada y deja paso a las demás funciones del buffer. La idea viene de zotxt-emacs, de Erik Hetzner, como la de citar lo seleccionado en Zotero (`zotero-cite-insert-selected`).

### Las plantillas

Con Tempel, que es opcional, una plantilla puede citar con el elemento `(zotero CAMPO)`. La obra se pregunta una sola vez por plantilla y queda guardada en ella como un campo sin texto, de donde la toman los demás elementos. `zotero-cite-insert-template` pregunta antes de escribir nada, así que cancelar no deja restos en el documento.

### Las capturas

`tools/screenshots.py` hace las imágenes del README: abre un Emacs limpio en una pantalla virtual, escribe las teclas y guarda cada paso. En lugar de Zotero responde un servidor pequeño con unas cuantas obras conocidas, así que las imágenes no muestran la biblioteca de nadie. Las dos de la ventana de citas de Zotero están hechas a mano, en un Zotero 11 con las mismas obras.

### Los adjuntos

Better BibTeX solo informa de los adjuntos de la biblioteca propia. Los de los grupos se piden a la API local de Zotero, que debe estar permitida en sus ajustes; si no lo está, se muestra la obra en Zotero. El PDF se abre en Zotero o en Emacs (`zotero-cite-open-in`). La idea de usar esa API, la de elegir el programa y la de quitar las etiquetas HTML de los títulos vienen de emacs-zotero, de Folkert van der Beek.

## Validación

Hay 75 pruebas. Hablan con un Zotero falso, un pequeño servidor dentro del mismo Emacs que imita al verdadero, también en sus búsquedas fallidas de dos palabras. Revisan la búsqueda y su orden, la lectura y escritura de las citas, los cambios, la plantilla de XML, las referencias y, sobre todo, qué se escribe en los archivos `.bib` y qué se deja intacto. Cuatro leen los manuales y las hojas de referencia: fallan si allí falta una opción o una tecla, o si se nombra algo que no existe. Una, que solo corre con `ZOTERO_CITE_LIVE=1`, lee del Zotero verdadero. `tools/test.py` corre cada prueba en un Emacs propio, varias a la vez. Otras 28, en Python, revisan el depósito para Zenodo contra uno falso, con una clave desechable.

El paquete se usó también en una terminal, con Vertico y una biblioteca real, y sus resultados se pasaron a los programas que los leen: Biber y LaTeX, el analizador de Org, el citeproc de Pandoc y jing con el esquema de la TEI. Compila sin advertencias, y package-lint no encuentra problemas.

## Plataforma

Necesita Emacs 31.1 o posterior y un Zotero abierto en el mismo computador, con Better BibTeX. Fue probado en Linux con Zotero 10 y 11 y Better BibTeX 9.0. El código prevé también macOS y Windows, donde todavía no se ha probado. No necesita internet: solo se conecta con Zotero, en `127.0.0.1`.

## Ambiente

Fue desarrollado en Fedora Linux 45 con Emacs 31, Python 3.15 (solo para las pruebas) y git.

El código está destinado al repositorio zotero-cite de GitHub (https://github.com/nivaca/zotero-cite); el historial de cambios está en `CHANGELOG_es.md`. Desde la 0.2.6, el código de cada versión se deposita también en Zenodo (https://doi.org/10.5281/zenodo.25813354). Es software libre, bajo la GPL, versión 3 o posterior; el software que usa, con la licencia de cada uno, está en `docs/THIRD-PARTY_es.md`.

Se instala con straight.el o añadiendo su carpeta a `load-path`, como explica el README. `M-x zotero-cite-check` dice si Zotero y Better BibTeX responden y qué archivo `.bib` usa el documento. Los ajustes son opciones de Customize (`M-x customize-group RET zotero-cite`), que se guardan en el archivo de inicio de Emacs. Las dudas se atienden en nicolasvaughan@proton.me.

### La documentación

El manual del usuario (`docs/MANUAL_es.pdf`) y la hoja de referencia de dos páginas (`docs/cheatsheet/zotero-cite-cheatsheet_es.pdf`) están en español y en inglés. Se componen con LuaLaTeX: el manual, con `latexmk` dentro de `docs/`; las hojas, con `tools/cheatsheet.py`. Los PDF se guardan en el repositorio, y nadie necesita LaTeX para leerlos.
