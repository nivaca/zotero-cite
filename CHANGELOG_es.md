# Registro de cambios

Los cambios notables de zotero-cite. Las versiones están en
[GitHub](https://github.com/nivaca/zotero-cite/releases).

## 0.2.7 — 2027-01-01

- La documentación, revisada en español y en inglés: redacción más sucinta, y
  comillas “ ” en español.
- Los documentos en español tratan de usted a quien los lee.
- Cada versión se deposita también en Zenodo, con un DOI (`tools/zenodo.py`,
  que `tools/release.py` llama al final; `--no-zenodo` lo omite). La primera
  es la 0.2.6: 10.5281/zenodo.25813354 lleva siempre a la más nueva.

## 0.2.6 — 2026-12-30

- Manual del usuario, `docs/MANUAL_es.pdf`, con todos los comandos, las
  opciones y los mensajes de error, y un índice alfabético.
- Hoja de referencia de dos páginas,
  `docs/cheatsheet/zotero-cite-cheatsheet_es.pdf`.
- Los dos están también en inglés (`docs/MANUAL_en.pdf`,
  `docs/cheatsheet/zotero-cite-cheatsheet.pdf`), y los cuatro acompañan a la
  versión publicada. El paquete funciona igual que antes.

## 0.2.5 — 2026-12-30

- Un documento ya no puede hacer que Emacs se conecte a otro computador: el
  archivo `.bib` o el maestro que declare allí se rechaza, salvo que el
  documento esté en ese mismo computador. Para usar uno se indica en
  `zotero-cite-bib-file`.
- Al guardar solo se leen archivos regulares que terminen en `.bib`. Un
  documento que declarara un dispositivo, como `/dev/zero`, llenaba la memoria.
- `zotero-cite-open` solo abre en Emacs archivos regulares de este computador.
- Los documentos con miles de citas en una línea, o de corchetes sin cerrar, ya
  no detienen a Emacs segundos o minutos al guardar. Una nota de más de 2000
  caracteres no se lee como parte de la cita.
- El texto que viene de una biblioteca se escapa mejor, porque en un grupo
  puede escribirlo cualquier miembro. En LaTeX y Markdown una dirección web
  ya no puede cerrarse antes de tiempo; en Markdown se escapan `<`, `$` y
  `@`; en Org, lo que sería un enlace, código o una macro se corta con un
  carácter invisible.
- Se rechaza una clave con caracteres que cerrarían la cita.
- Los README explican qué tener en cuenta en un computador compartido.

## 0.2.4 — 2026-12-30

- La búsqueda responde más rápido cuando aparecen muchas obras: cada una se
  prepara una sola vez, y no con cada tecla.
- `zotero-cite-update-bib` y la actualización al guardar tardan menos en los
  documentos largos, y `zotero-cite-insert-bibliography` le pide a Zotero las
  bibliotecas una vez, no con cada referencia.
- La biblioteca de Zotero solo se lee, y ahora el código lo garantiza: lo que
  no esté en una lista corta de llamadas de lectura se rechaza antes de llegar
  a Zotero.
- Al quitar los acentos, la búsqueda ya no pierde la iota griega.

## 0.2.3 — 2026-12-30

- El README en español, `README_es.md`, con las mismas capturas.
- Los dos README muestran la ventana de citas de Zotero
  (`zotero-cite-pick`).

## 0.2.2 — 2026-12-30

- Capturas en el README: la búsqueda, las páginas, las claves que se
  completan y las plantillas. `tools/screenshots.py` las vuelve a hacer, sin
  necesidad de Zotero. El paquete no cambia.

## 0.2.1 — 2026-12-30

- Las citas nuevas en LaTeX usan `\cite` en lugar de `\autocite`; con
  natbib, `\citep`, como antes. Para volver a la anterior basta poner
  `"autocite"` en `zotero-cite-latex-command`.

## 0.2.0 — 2026-12-30

- **Plantillas**, con [Tempel](https://github.com/minad/tempel), que es
  opcional: una plantilla puede citar con el elemento `(zotero CAMPO)`, y
  `zotero-cite-insert-template` (`t`) ofrece las que lo hacen. Trae algunas
  para citas en el texto, notas al pie y citas textuales
  (`zotero-cite-templates`), y con `zotero-cite-insert-with`
  `zotero-cite-insert` usa la que uno elija.

## 0.1.0 — 2026-12-30

- Primera versión: búsqueda en Zotero desde el minibuffer, por medio de
  Better BibTeX; citas en LaTeX, Org, Markdown y XML (`zotero-cite-insert`,
  `-edit`, `-remove`, y `-pick` con la ventana del propio Zotero);
  referencias con formato (`-insert-reference`, `-insert-bibliography`); el
  archivo `.bib` del documento (`-update-bib`, y `zotero-cite-mode` al
  guardar); y las obras abiertas en Zotero (`-open`, `-show`). Probado con
  Zotero 10 y 11, con los intervalos, las fechas aproximadas y los años a.
  C. de este. Los PDF se abren en Zotero o en Emacs (`zotero-cite-open-in`).
  `zotero-cite-mode` completa las claves dentro de una cita, y
  `zotero-cite-insert-selected` cita lo que esté seleccionado en Zotero.
