#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Nicolas Vaughan <nicolasvaughan@proton.me>
# This file is part of zotero-cite.  See the LICENSE file for details.
"""Publica la versión actual: python3 tools/release.py [--dry-run] [--no-zenodo] [--yes]

La versión es la cabecera Version de zotero-cite.el, y las notas, su sección
de CHANGELOG.md.  En orden, el script:

  1. comprueba que está en main, sin nada fuera de un commit, que la etiqueta
     vVERSIÓN es nueva o está en este commit, que hay notas y que la clave de
     firma está en gpg y es la de packaging/; también, que los PDF de los
     manuales y de las hojas de referencia están al día;
  2. compila el paquete, con las advertencias como errores, y corre las pruebas,
     cada una en un Emacs propio, varias a la vez (tools/test.py);
  3. hace build/release/zotero-cite-v.VERSIÓN.zip con git archive, copia al lado
     los cuatro PDF, y lo firma todo, con SHA256SUMS; comprueba las firmas solo con la clave pública publicada;
  4. pone una etiqueta firmada, la comprueba, y sube main y la etiqueta;
  5. crea la versión en GitHub, descarga cada archivo y lo compara;
  6. deposita el código de la etiqueta en Zenodo, con un DOI nuevo
     (tools/zenodo.py), salvo con --no-zenodo; lo reúne y lo firma antes del
     paso 4, para que un fallo ahí no deje media versión;
  7. guarda el zip en dist/, en lugar de los anteriores, y borra build/release/
     y build/zenodo/.

Lo que ya está hecho se salta: después de un fallo basta con correrlo otra vez.
--dry-run hace los pasos 1 a 3.  Sin --yes, pregunta antes del paso 4.
Necesita git, gpg, gh y pdftotext; el repositorio de GitHub debe existir ya.
"""

import sys

if sys.version_info < (3, 14):
    sys.exit(f"release.py needs Python 3.14 or later; this is "
             f"Python {sys.version.split()[0]}.")

import argparse  # noqa: E402
import hashlib  # noqa: E402
import json  # noqa: E402
import os  # noqa: E402
import re  # noqa: E402
import shutil  # noqa: E402
import subprocess  # noqa: E402
import tempfile  # noqa: E402
import time  # noqa: E402
import urllib.request  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
REPO = "zotero-cite"
SLUG = f"nivaca/{REPO}"
# La clave de todos los proyectos del autor; $SIGNING_KEY la cambia en una prueba
SIGNING_KEY = "81870643CA221AF90C30554EBE6832CD35994948"
PUBLIC = ROOT / "packaging" / f"RPM-GPG-KEY-{REPO}"
OUT = ROOT / "build" / "release"
SUMS = OUT / "SHA256SUMS"
DIST = ROOT / "dist"
# Los PDF están en git y se publican también aparte: los manuales los hace
# latexmk en docs/, y las hojas, tools/cheatsheet.py
MANUALS = ("docs/MANUAL_en", "docs/MANUAL_es")
CHEATSHEETS = ("docs/cheatsheet/zotero-cite-cheatsheet", "docs/cheatsheet/zotero-cite-cheatsheet_es")
# La etiqueta lleva el correo de la clave, para que GitHub la dé por verificada
TAGGER = ("-c", "user.email=nivaca@fastmail.com")


class Failure(Exception):
    """A check or a step that failed; its text is said and the script stops."""


def say(text=""):
    print(text, flush=True)


def run(*cmd, cwd=ROOT, env=None, capture=True, check=True):
    """Run a command; return its stdout (or None when not captured)."""
    p = subprocess.run(cmd, cwd=cwd, env=env, text=True,
                       capture_output=capture)
    if check and p.returncode != 0:
        detail = (p.stderr or p.stdout or "").strip() if capture else ""
        raise Failure(f"{' '.join(map(str, cmd))} failed ({p.returncode})"
                      + (f":\n{detail}" if detail else ""))
    return p.stdout if capture else None


def git(*args, check=True):
    return run("git", *args, check=check).strip()


def key_fingerprints(public: Path) -> list[str]:
    """The fingerprints of the keys (and subkeys) in the file PUBLIC."""
    out = run("gpg", "--batch", "--show-keys", "--with-colons", str(public), cwd=ROOT)
    return [line.split(":")[9] for line in out.splitlines() if line.startswith("fpr:")]


class PublicOnly:
    """A temporary GNUPGHOME that knows only PUBLIC, as a user's would after
    importing the published key; entering gives the environment to run gpg
    (or git tag --verify) in.  Never the system's keys."""

    def __init__(self, public: Path):
        self.public = public

    def __enter__(self):
        self.dir = tempfile.TemporaryDirectory(prefix="release-gpg-")
        home = Path(self.dir.name)
        home.chmod(0o700)          # (gpg quiere su carpeta solo para el usuario)
        self.env = dict(os.environ, GNUPGHOME=str(home))
        run("gpg", "--batch", "--quiet", "--import", str(self.public), env=self.env)
        return self.env

    def __exit__(self, *exc):
        # Un GNUPGHOME nuevo arranca keyboxd o gpg-agent: se detienen antes
        # de borrar la carpeta.
        subprocess.run(["gpgconf", "--kill", "all"], env=self.env, capture_output=True)
        self.dir.cleanup()


def signature_ok(path: Path, env) -> bool:
    asc = path.with_name(path.name + ".asc")
    return asc.is_file() and subprocess.run(
        ["gpg", "--batch", "--verify", str(asc), str(path)], env=env,
        capture_output=True).returncode == 0


def sign_files(files: list[Path], key: str, public: Path, sums: Path) -> list[Path]:
    """Sign FILES and SUMS, which lists their SHA-256 as sha256sum -c reads it,
    with KEY, and check every signature with only PUBLIC known.  A signature
    that still verifies is kept, so that running again changes nothing.
    Return what is published: the files, SUMS, the signatures and PUBLIC."""
    names = [f.name for f in files]
    if len(set(names)) != len(names):     # (SHA256SUMS va por nombre)
        raise Failure("Two files to publish have the same name")
    text = "".join(f"{sha256(f.read_bytes())}  {f.name}\n" for f in files)
    if not sums.is_file() or sums.read_text(encoding="utf-8") != text:
        sums.write_text(text, encoding="utf-8")
    signed = files + [sums]
    with PublicOnly(public) as env:
        for path in signed:
            if signature_ok(path, env):
                say(f"  {path.name}.asc: kept, it verifies")
                continue
            p = subprocess.run(["gpg", "--batch", "--yes", "--local-user", key, "--armor",
                                "--detach-sign", "--output", f"{path}.asc", str(path)],
                               capture_output=True, text=True)
            if p.returncode != 0:
                raise Failure(f"gpg could not sign {path.name} with {key} (is the key's "
                              f"passphrase cached?):\n{p.stderr.strip()}")
            say(f"  {path.name}.asc: signed")
        bad = [p.name for p in signed if not signature_ok(p, env)]
    if bad:
        raise Failure(f"These do not verify with the published key {public.name}: "
                      + ", ".join(bad))
    say(f"  every signature verifies with only {public.name}")
    return signed + [p.with_name(p.name + ".asc") for p in signed] + [public]


def tag_verifies(tag: str, public: Path) -> bool:
    """Whether TAG is a signed tag that verifies with only PUBLIC known."""
    with PublicOnly(public) as env:
        return subprocess.run(["git", "tag", "--verify", tag], cwd=ROOT, env=env,
                              capture_output=True).returncode == 0


def read(name: str) -> str:
    return (ROOT / name).read_text(encoding="utf-8")


def changelog_notes(version: str) -> str | None:
    """The section of CHANGELOG.md headed "## VERSION ...", without its heading."""
    m = re.search(rf"^## {re.escape(version)} .*?\n(.*?)(?=^## |\Z)", read("CHANGELOG.md"),
                  re.M | re.S)
    return m.group(1).strip() if m else None


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def last_commit(*paths: str) -> int:
    """The time of the last commit that changed PATHS (0 if none)."""
    return int(git("log", "-1", "--format=%ct", "--", *paths) or 0)


def stale_pdfs(version: str) -> list[str]:
    """The PDFs older than their LaTeX, or that do not carry VERSION."""
    common = {MANUALS: "docs/manual.ist", CHEATSHEETS: "docs/cheatsheet/mypreamble.tex"}
    stale = []
    for group, shared in common.items():
        for name in group:
            # La versión va en la primera página de los cuatro
            first = run("pdftotext", "-l", "1", f"{name}.pdf", "-")
            if last_commit(f"{name}.pdf") < last_commit(f"{name}.tex", shared) or version not in first:
                stale.append(f"{name}.pdf")
    return stale


def checks(key: str) -> tuple[str, str, bool, str]:
    """Check that the version can be released: (version, tag, already tagged, notes)."""
    m = re.search(r"^;; Version: (\S+)", read("zotero-cite.el"), re.M)
    if not m:
        raise Failure("No version found in zotero-cite.el")
    version, tag = m.group(1), f"v{m.group(1)}"
    if (branch := git("rev-parse", "--abbrev-ref", "HEAD")) != "main":
        raise Failure(f"On branch {branch}, not main")
    # También los archivos nuevos: uno olvidado no entraría en el zip
    if dirty := git("status", "--porcelain"):
        raise Failure(f"Uncommitted changes:\n{dirty}")
    tagged = git("rev-parse", "-q", "--verify", f"refs/tags/{tag}^{{commit}}", check=False)
    if tagged and tagged != git("rev-parse", "HEAD"):
        raise Failure(f"The tag {tag} is on another commit ({tagged[:7]}); is the version bumped?")
    notes = changelog_notes(version)
    if not notes:
        raise Failure(f"CHANGELOG.md has no section for {version}")
    if not re.search(rf"^## {re.escape(version)} ", read("CHANGELOG_es.md"), re.M):
        raise Failure(f"CHANGELOG_es.md has no section for {version}")
    if stale := stale_pdfs(version):
        raise Failure("These have to be made again (latexmk in docs/, tools/cheatsheet.py) and "
                      "committed: " + ", ".join(stale))
    if subprocess.run(["gpg", "--batch", "--list-secret-keys", key], capture_output=True).returncode:
        raise Failure(f"The signing key {key} is not in this machine's gpg")
    if key not in key_fingerprints(PUBLIC):
        raise Failure(f"{PUBLIC.relative_to(ROOT)} is not the public key of {key}")
    return version, tag, bool(tagged), notes


def tests():
    """Byte-compile the package, with warnings as errors, and run its tests."""
    sys.path.insert(0, str(ROOT / "tools"))
    import test as runner
    emacs = runner.find_emacs(None)
    # El .elc va a una carpeta temporal: el repositorio queda limpio
    with tempfile.TemporaryDirectory(prefix="zotero-cite-") as folder:
        shutil.copy2(ROOT / "zotero-cite.el", folder)
        run(emacs, "--batch", "-Q", "--eval", "(setq byte-compile-error-on-warn t)",
            "-f", "batch-byte-compile", "zotero-cite.el", cwd=folder, env=runner.emacs_env(emacs))
    say("  byte-compiled without warnings")
    # Las de tools/zenodo.py van en su propio proceso, a la vez que las demás
    deposit = subprocess.Popen([sys.executable, "test/test_zenodo.py"], cwd=ROOT, text=True,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    try:
        run(sys.executable, "tools/test.py", "--emacs", emacs, capture=False)
    finally:
        output = deposit.communicate()[0]
    if deposit.returncode != 0:
        raise Failure(f"test/test_zenodo.py failed:\n{output}")
    say(f"  test/test_zenodo.py: {re.search(r'Ran .*', output).group(0)}, OK")


def github_release(tag: str, body: str, assets: list[Path]):
    """Make the release TAG, or complete the one that exists."""
    p = subprocess.run(["gh", "release", "view", tag, "-R", SLUG, "--json", "assets"],
                       capture_output=True, text=True)
    if p.returncode != 0:
        run("gh", "release", "create", tag, *map(str, assets), "-R", SLUG, "--verify-tag",
            "--title", tag, "--notes", body)
        say(f"  GitHub: release {tag} made, {len(assets)} files attached")
        return
    say(f"  GitHub: the release {tag} exists")
    attached = {a["name"] for a in json.loads(p.stdout)["assets"]}
    for asset in assets:
        if asset.name not in attached:
            run("gh", "release", "upload", tag, str(asset), "-R", SLUG)
            say(f"  GitHub: {asset.name} attached")


def verify(tag: str, assets: list[Path]):
    """Download each file of the release and compare it with the local one."""
    for asset in assets:
        url = f"https://github.com/{SLUG}/releases/download/{tag}/{asset.name}"
        for attempt in range(5):
            try:
                with urllib.request.urlopen(url, timeout=60) as r:
                    remote = sha256(r.read())
                break
            except OSError as e:
                if attempt == 4:
                    raise Failure(f"Could not download {url}: {e}")
                time.sleep(5)
        if remote != sha256(asset.read_bytes()):
            raise Failure(f"{asset.name} on GitHub differs from the local file")
        say(f"  {asset.name} is the same file")


def zenodo(*args):
    run(sys.executable, "tools/zenodo.py", *args, capture=False)


def keep_in_dist(asset: Path):
    """Copy ASSET to dist/, and delete the zips of older versions there."""
    DIST.mkdir(exist_ok=True)
    for old in DIST.glob(f"{REPO}-v.*.zip"):
        if old.name != asset.name:
            old.unlink()
            say(f"  dist/{old.name} deleted (an older version)")
    shutil.copy2(asset, DIST / asset.name)
    say(f"  {asset.name} kept in dist/")


def release(args):
    key = os.environ.get("SIGNING_KEY") or SIGNING_KEY
    say("==> Checks")
    version, tag, tagged, notes = checks(key)
    say(f"  version {version}, tag {tag}")
    # Sin token fallaría al final, con la versión ya en GitHub
    if not args.no_zenodo:
        zenodo("check-token")
    say("==> Tests")
    tests()
    say("==> Make the zip")
    OUT.mkdir(parents=True, exist_ok=True)
    asset = OUT / f"{REPO}-v.{version}.zip"
    git("archive", "--format=zip", f"--prefix={asset.stem}/", "--output", str(asset), "HEAD")
    say(f"  {asset.relative_to(ROOT)} ({asset.stat().st_size:,} bytes)")
    say("==> Sign")
    pdfs = [Path(shutil.copy2(ROOT / f"{name}.pdf", OUT)) for name in MANUALS + CHEATSHEETS]
    # Los manuales se publican con el nombre del programa
    pdfs = [p.replace(OUT / f"{REPO}-{p.name}") if p.name.startswith("MANUAL") else p for p in pdfs]
    assets = sign_files([asset, *pdfs], key, PUBLIC, SUMS)
    body = (f"{notes}\n\nFiles: `{asset.name}`, the package, its tests and its documentation; and the "
            f"manual and the cheatsheet, in English and Spanish (`_es`), as PDF.\n\n"
            f"Every file is signed with the project's key ({key}): `FILE.asc` is the signature "
            f"of `FILE`, and `SHA256SUMS`, signed too, lists their SHA-256. To check one: "
            f"`gpg --import {PUBLIC.name}`, then `gpg --verify {asset.name}.asc {asset.name}`.\n")
    if args.dry_run:
        say(f"==> Dry run: would tag {tag}, push it with main, and release with these notes:\n\n{body}")
        return
    if not args.yes and input(f"Tag {tag}, push and release? [y/N] ").strip().lower() not in ("y", "yes"):
        say("Stopped; nothing was tagged or pushed.")
        return
    say("==> Tag")
    if not (tagged and tag_verifies(tag, PUBLIC)):
        git(*TAGGER, "tag", "--force", "--sign", "--local-user", key, "--message", tag, tag)
    if not tag_verifies(tag, PUBLIC):
        raise Failure(f"git tag --verify {tag} fails with only {PUBLIC.name}")
    say(f"  git tag --verify {tag}: good, with only {PUBLIC.name}")
    if not args.no_zenodo:
        say("==> Collect the deposit for Zenodo")
        zenodo("collect", "--tag", tag)
    say("==> Push")
    git("push", f"git@github.com:{SLUG}.git", "main", tag)
    say(f"  pushed main and {tag}")
    say("==> GitHub")
    github_release(tag, body, assets)
    say("==> Check the downloads")
    verify(tag, assets)
    if not args.no_zenodo:
        say("==> Zenodo")
        zenodo("upload", "--publish")
    say("==> Keep and clean up")
    keep_in_dist(asset)
    shutil.rmtree(OUT)
    shutil.rmtree(ROOT / "build" / "zenodo", ignore_errors=True)
    say(f"==> {REPO} {version} released")


def main():
    parser = argparse.ArgumentParser(prog="tools/release.py",
                                     description="Test, sign, tag and release the current version on GitHub.")
    parser.add_argument("--dry-run", action="store_true",
                        help="check, test, build and sign, and say what would follow")
    parser.add_argument("--no-zenodo", action="store_true", help="do not deposit the version on Zenodo")
    parser.add_argument("--yes", action="store_true", help="do not ask before tagging and pushing")
    try:
        release(parser.parse_args())
    except Failure as e:
        sys.exit(f"release.py: {e}")


if __name__ == "__main__":
    main()
