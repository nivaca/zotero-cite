# Registro de cambios

Los cambios notables de zotero-cite. Las versiones están en
[GitHub](https://github.com/nivaca/zotero-cite/releases).

## 0.1.0 — 2026-12-30

- Primera versión: búsqueda en Zotero desde el minibuffer, por medio de
  Better BibTeX; citas en LaTeX, Org, Markdown y XML (`zotero-cite-insert`,
  `-edit`, `-remove`, y `-pick` con la ventana del propio Zotero);
  referencias con formato (`-insert-reference`, `-insert-bibliography`); el
  archivo `.bib` del documento (`-update-bib`, y `zotero-cite-mode` al
  guardar); y las obras abiertas en Zotero (`-open`, `-show`). Probado con
  Zotero 10 y 11, con los intervalos, las fechas aproximadas y los años
  a. C. de este. Los PDF se abren en Zotero o en Emacs
  (`zotero-cite-open-in`).
  `zotero-cite-mode` completa las claves dentro de una cita, y
  `zotero-cite-insert-selected` cita lo que esté seleccionado en Zotero.
