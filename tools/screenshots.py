#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Nicolas Vaughan <nicolasvaughan@proton.me>
# This file is part of zotero-cite.  See the LICENSE file for details.
"""Hace las capturas del README: python3 tools/screenshots.py [CARPETA]

Abre un Emacs limpio en una pantalla virtual, con este paquete y con Vertico,
Corfu y Tempel, escribe en él como lo haría alguien y guarda cada paso en
docs/img/ (o en CARPETA).  No hace falta Zotero: responde un servidor pequeño
con unas cuantas obras conocidas, así que las capturas no dependen de la
biblioteca de nadie.

Necesita Xvfb, ImageMagick y xdotool, y los tres paquetes en la carpeta de
straight.el o en la que diga $SHOTS_PACKAGES.
"""

import sys

if sys.version_info < (3, 14):
    sys.exit(f"screenshots.py needs Python 3.14 or later; this is "
             f"Python {sys.version.split()[0]}.")

import http.server  # noqa: E402
import json  # noqa: E402
import os  # noqa: E402
import subprocess  # noqa: E402
import tempfile  # noqa: E402
import threading  # noqa: E402
import time  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
PACKAGES = os.environ.get("SHOTS_PACKAGES") or Path.home() / ".emacs.d/straight/build"

# Las obras de muestra: autores, título, año, dónde salió y biblioteca
WORKS = [
    (["Quine"], "Two Dogmas of Empiricism", 1951, "The Philosophical Review", "My Library"),
    (["Quine"], "Word and Object", 1960, "", "My Library"),
    (["Gettier"], "Is Justified True Belief Knowledge?", 1963, "Analysis", "My Library"),
    (["Anscombe"], "Intention", 1957, "", "My Library"),
    (["Kripke"], "Naming and Necessity", 1980, "", "My Library"),
    (["Kenny"], "Aquinas on Mind", 1993, "", "Seminar"),
    (["Stump", "Kretzmann"], "Eternity", 1981, "The Journal of Philosophy", "Seminar"),
    (["Stump"], "Aquinas", 2003, "", "Seminar"),
]

LATEX = r"""\documentclass{article}
\usepackage{biblatex}
\addbibresource{paper.bib}
\begin{document}

%s

\end{document}
"""
TEI = """<div>
  <p>He begins with the usual definition:
    %s</p>
</div>
"""

# Cada paso: el nombre de la captura (o None), el documento que se abre (o None)
# y las teclas que se escriben
STEPS = [
    ("search", ("paper.tex", LATEX % "The distinction has been questioned |."), "C-c b i quine"),
    ("pages", None, "RET 20-23"),
    ("cited", None, "RET"),
    ("complete", ("paper.tex", LATEX % r"On this question see \cite{aquinas|}."), "C-M-i"),
    (None, None, "C-g C-g"),
    ("templates", ("paper.tex", LATEX % "|"), "C-c b t"),
    (None, None, "C-g"),
    ("region", ("chapter.xml", TEI % "|the complete possession all at once of illimitable life|"), ""),
    ("quote", None, "C-c b t zquote RET eternity RET 431 RET"),
]


def item(authors, title, year, where, library):
    """A work, as Better BibTeX gives it."""
    key = authors[0] + str(year)
    return {"id": f"http://zotero.org/users/1/items/{key.upper()[:8]}", "citekey": key,
            "title": title, "library": library, "container-title": where,
            "author": [{"family": name} for name in authors],
            "issued": {"date-parts": [[year]]}}


class Zotero(http.server.BaseHTTPRequestHandler):
    """The little that the package asks of Zotero in these pictures."""

    def do_POST(self):
        size = int(self.headers["Content-Length"])
        request = json.loads(self.rfile.read(size))
        match request["method"]:
            case "user.groups":
                result = [{"id": 1, "name": "My Library"}, {"id": 2, "name": "Seminar"}]
            case "item.search":
                word = request["params"][0].lower()
                # Se busca donde busca Zotero: autor, título, año y clave
                result = [w for w in (item(*work) for work in WORKS)
                          if word in " ".join([w["citekey"], w["title"],
                                               *(a["family"] for a in w["author"])]).lower()]
            case other:
                raise ValueError(f"{other} is not in the sample")
        body = json.dumps({"jsonrpc": "2.0", "id": request.get("id"), "result": result}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def start_display() -> tuple[subprocess.Popen, str]:
    """Start Xvfb on a free display; return it and its name."""
    read, write = os.pipe()
    process = subprocess.Popen(["Xvfb", "-displayfd", str(write), "-screen", "0", "1400x900x24"],
                               pass_fds=[write], stderr=subprocess.DEVNULL)
    os.close(write)
    with os.fdopen(read) as f:
        number = f.readline().strip()
    if not number:
        sys.exit("screenshots.py: Xvfb did not start")
    return process, f":{number}"


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "docs" / "img")
    out.mkdir(parents=True, exist_ok=True)
    zotero = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Zotero)
    threading.Thread(target=zotero.serve_forever, daemon=True).start()
    display, name = start_display()
    with tempfile.TemporaryDirectory(prefix="zc-shots-") as work:
        os.chmod(work, 0o700)          # (el servidor de Emacs lo exige)
        env = dict(os.environ, DISPLAY=name, GDK_BACKEND="x11", GSETTINGS_BACKEND="memory",
                   HOME=work, SHOTS_WORK=work, SHOTS_PACKAGES=str(PACKAGES),
                   SHOTS_PORT=str(zotero.server_port),
                   # An emacs wrapper elsewhere in the PATH would confuse it
                   PATH="/usr/bin:" + os.environ["PATH"])
        env.pop("WAYLAND_DISPLAY", None)
        log = open(Path(work) / "log", "w+", encoding="utf-8")
        emacs = subprocess.Popen(["emacs", "-Q", "-g", "92x14+0+0", "-L", str(ROOT),
                                  "-l", str(ROOT / "tools" / "screenshots.el")],
                                 env=env, cwd=work, stdout=log, stderr=log)

        def lisp(form: str) -> str:
            return subprocess.run(["emacsclient", "-s", f"{work}/shots", "--eval", form], env=env,
                                  check=True, capture_output=True, text=True, timeout=20).stdout

        try:
            for _ in range(60):
                if (Path(work) / "shots").exists():
                    break
                time.sleep(0.25)
            else:
                log.seek(0)
                sys.exit(f"screenshots.py: Emacs did not start:\n{log.read()}")
            time.sleep(1)
            window = subprocess.run(["xdotool", "search", "--onlyvisible", "--name", "^zotero-cite$"],
                                    env=env, check=True, capture_output=True,
                                    text=True).stdout.split()[-1]
            # Sin gestor de ventanas hay que dar el foco: si no, el cursor sale hueco
            subprocess.run(["xdotool", "windowfocus", window], env=env, check=True)
            for number, (picture, document, keys) in enumerate(STEPS):
                if document:
                    lisp(f"(shots-open {json.dumps(document[0])} "
                         f"{json.dumps(document[1], ensure_ascii=False)})")
                # Una pausa entre teclas, para que cada lista llegue a dibujarse
                for key in keys.split():
                    lisp(f"(shots-type {json.dumps(key)})")
                    time.sleep(0.5)
                time.sleep(0.7)
                if picture:
                    path = out / f"{picture}.png"
                    subprocess.run(["import", "-window", window, str(path)], env=env, check=True)
                    # Un borde, para que se distinga de una página blanca
                    subprocess.run(["magick", str(path), "-bordercolor", "gray60", "-border", "1",
                                    "+dither", "-colors", "64", "-strip", f"PNG8:{path}"],
                                   check=True)
                    print(f"{path.name}: {path.stat().st_size:,} bytes")
        finally:
            emacs.terminate()
            emacs.wait()
            display.terminate()
            log.close()


if __name__ == "__main__":
    main()
