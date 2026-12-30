#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Nicolas Vaughan <nicolasvaughan@proton.me>
# This file is part of zotero-cite.  See the LICENSE file for details.
"""Compila las hojas de referencia (docs/cheatsheet/*.tex) a PDF, con LuaLaTeX.

    python3 tools/cheatsheet.py

La versión del encabezado sale de zotero-cite.el.  Los PDF quedan junto a los
.tex, en docs/cheatsheet/, y se guardan en git: el zip los lleva y nadie
necesita LaTeX para leerlos.  Las dos hojas se compilan a la vez.
"""

import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIR = ROOT / "docs" / "cheatsheet"
VERSION = re.search(r"^;; Version: (\S+)", (ROOT / "zotero-cite.el").read_text(encoding="utf-8"), re.M).group(1)
# Las dos hojas; mypreamble.tex es el preámbulo común
SHEETS = ("zotero-cite-cheatsheet", "zotero-cite-cheatsheet_es")
# Página 1, citar; página 2, las plantillas, el .bib y las opciones
PAGES = 2


def build(name: str, out: Path) -> Path:
    """Compile NAME.tex in OUT (a scratch folder); return the PDF."""
    # dos pasadas: multicol y los recuadros quedan bien en la segunda
    for _ in range(2):
        done = subprocess.run(
            ["lualatex", "-interaction=nonstopmode", "-halt-on-error", f"-output-directory={out}", f"-jobname={name}",
             rf"\def\version{{{VERSION}}}\input{{{name}}}"],
            cwd=DIR, capture_output=True, text=True)
        if done.returncode != 0:
            # las últimas líneas del log dicen el error
            sys.exit(f"cheatsheet.py: {name}.tex failed:\n" + "\n".join(done.stdout.splitlines()[-25:]))
    pdf = out / f"{name}.pdf"
    # cada parte en su página, o algo se salió
    log = (out / f"{name}.log").read_text(encoding="utf-8", errors="replace")
    if f"({PAGES} pages" not in log:
        sys.exit(f"cheatsheet.py: {name}.pdf does not have {PAGES} pages (something overflows)")
    # Una línea que se sale del margen también es un error
    if wide := re.findall(r"Overfull \\hbox.*", log):
        sys.exit(f"cheatsheet.py: {name}.tex has lines that are too wide:\n" + "\n".join(wide))
    return pdf


def main() -> int:
    if not shutil.which("lualatex"):
        sys.exit("cheatsheet.py: lualatex is not installed")
    with tempfile.TemporaryDirectory() as tmp:
        with ThreadPoolExecutor() as pool:
            pdfs = list(pool.map(lambda name: build(name, Path(tmp)), SHEETS))
        for pdf in pdfs:
            shutil.copyfile(pdf, DIR / pdf.name)
            print(f"wrote docs/cheatsheet/{pdf.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
