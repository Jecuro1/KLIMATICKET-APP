#!/usr/bin/env python3
"""The web pages of the app (site/): Datenschutzerklärung, Nutzungsbedingungen, Impressum, Support (docs/APP_STORE_PLAN.md, T6).

  build_site.py --out _site        copies site/ and fills in who is responsible; says whether that is complete
  build_site.py --live https://…/  are the pages online, and complete? (before an App Store build: Apple opens both addresses)

Who is responsible stands in no file of this public repository. The pages carry the placeholders {{NAME}}, {{ORT}} and {{EMAIL}}; the
values are the GitHub secrets KONTAKT_NAME, KONTAKT_ORT and KONTAKT_EMAIL (secrets, because GitHub hides those in the public logs – on
the finished pages everybody can read them, as the law wants it). Nothing here prints a value, only the names of what is missing.
As long as one is missing, the pages keep their placeholders and `ready=false` goes to $GITHUB_OUTPUT: pages.yml then publishes nothing.
Every run also checks the pages: no leftover placeholder of another kind, no script, nothing loaded from elsewhere, no dead link."""
import argparse
import html
import html.parser
import os
import re
import shutil
import sys
import urllib.error
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "site")

# {placeholder: (GitHub secret, what it is)}
CONTACT = {
    "NAME": ("KONTAKT_NAME", "Vor- und Nachname"),
    "ORT": ("KONTAKT_ORT", "Wohnort"),
    "EMAIL": ("KONTAKT_EMAIL", "E-Mail-Adresse"),
}
PLACEHOLDER = re.compile(r"\{\{[^{}]*\}\}")
EMAIL = re.compile(r"[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)+")
# What somebody types to see whether it works.
TRIAL = re.compile(r"muster(?:mann|frau|ort|stadt)|\bexample\b|\bbeispiel\b|@test\.|^(?:test|name|ort|wohnort|email|e-mail)$|[<>{}\[\]]", re.I)

# The pages an App Store build links to (App/Sources/Core/LegalLinks.swift), relative to the root.
PAGES = ("", "datenschutz/", "datenschutz/testversion/", "impressum/", "nutzungsbedingungen/", "support/")
WITH_CONTACT = ("datenschutz/", "datenschutz/testversion/", "impressum/", "support/")


# ---------------------------------------------------------------- who is responsible

def contact(env):
    """({placeholder: value}, [names of missing secrets], [problems]) – values trimmed, never part of a message."""
    values, missing, problems = {}, [], []
    for key, (secret, meaning) in CONTACT.items():
        value = " ".join((env.get(secret) or "").split())
        if not value:
            missing.append(secret)
            continue
        if TRIAL.search(value):
            problems.append(f"{secret} sieht nach einem Platzhalter aus – dort gehört {meaning} hinein")
        elif key == "EMAIL" and not EMAIL.fullmatch(value):
            problems.append(f"{secret} ist keine E-Mail-Adresse")
        elif key == "NAME" and len(value.split()) < 2:
            problems.append(f"{secret} braucht {meaning}, durch ein Leerzeichen getrennt")
        else:
            values[key] = value
    return values, missing, problems


def fill(text, values):
    """The page with every known placeholder replaced; the rest stays visible."""
    return PLACEHOLDER.sub(lambda match: html.escape(values.get(match.group(0)[2:-2].strip(), match.group(0)), quote=True), text)


# ---------------------------------------------------------------- the pages themselves

class Page(html.parser.HTMLParser):
    """Links, ids and everything that would load something or run."""

    def __init__(self, text):
        super().__init__(convert_charrefs=True)
        self.links, self.loads, self.ids, self.problems = [], [], set(), []
        self.language = self.policy = self.title = None
        self._in_title = False
        self.feed(text)

    def handle_starttag(self, tag, attributes):
        a = dict(attributes)
        if "id" in a:
            self.ids.add(a["id"])
        if tag == "html":
            self.language = a.get("lang")
        elif tag == "title":
            self._in_title = True
        elif tag == "a":
            self.links.append(a.get("href") or "")
        elif tag == "meta" and (a.get("http-equiv") or "").lower() == "content-security-policy":
            self.policy = a.get("content") or ""
        elif tag == "link":
            self.loads.append(a.get("href") or "")
        elif tag in ("script", "iframe", "object", "embed", "form", "style", "video", "audio", "base"):
            self.problems.append(f"<{tag}> gehört nicht auf diese Seiten")
        for name in ("src", "srcset", "poster"):
            if name in a:
                self.loads.append(a[name] or "")
        for name in a:
            if name.startswith("on") or name == "style":
                self.problems.append(f"{name}= an <{tag}>: die Content-Security-Policy sperrt es")

    def handle_data(self, data):
        if self._in_title:
            self.title = (self.title or "") + data

    def handle_endtag(self, tag):
        if tag == "title":
            self._in_title = False


def page_files(folder):
    """The HTML files below a folder, relative."""
    return sorted(os.path.relpath(os.path.join(base, name), folder).replace(os.sep, "/")
                  for base, _, names in os.walk(folder) for name in names if name.endswith(".html"))


def page_problems(folder):
    """One line per thing that is wrong with the pages, contact or not."""
    problems, files = [], page_files(folder)
    for wanted in PAGES:
        if wanted + "index.html" not in files:
            problems.append(f"{wanted}index.html fehlt")
    pages = {}
    for name in files:
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            pages[name] = (Page(f.read()))
    for name, page in pages.items():
        found = list(page.problems)
        if page.language != "de":
            found.append("<html lang=\"de\"> fehlt")
        if not (page.title or "").strip():
            found.append("<title> fehlt")
        if "default-src 'none'" not in (page.policy or "") or "http" in (page.policy or ""):
            found.append("die Content-Security-Policy muss alles Fremde sperren (default-src 'none')")
        for target in page.loads:
            if urllib.parse.urlsplit(target).scheme or target.startswith("//"):
                found.append(f"lädt etwas von außen: {target}")
        for target in page.links + page.loads:
            parts = urllib.parse.urlsplit(target)
            if parts.scheme in ("https", "mailto"):
                continue
            if parts.scheme or target.startswith("/") or not target:
                found.append(f"Link {target or '(leer)'}: nur https, mailto oder ein Weg innerhalb der Seiten")
                continue
            path = os.path.normpath(os.path.join(os.path.dirname(name), parts.path or os.path.basename(name))).replace(os.sep, "/")
            if parts.path.endswith("/") or path == ".":
                path = os.path.normpath(os.path.join(path, "index.html")).replace(os.sep, "/")
            if not os.path.isfile(os.path.join(folder, path)):
                found.append(f"Link {target} führt ins Leere")
            elif parts.fragment and path in pages and parts.fragment not in pages[path].ids:
                found.append(f"Link {target}: diese Stelle gibt es nicht")
        for wanted in ("impressum/", "datenschutz/", "support/"):   # „ständig leicht und unmittelbar auffindbar“, § 25 MedienG
            if not any(link.endswith(wanted) for link in page.links):
                found.append(f"kein Link zu {wanted}")
        problems += [f"{name}: {problem}" for problem in dict.fromkeys(found)]
    return problems


def leftover_placeholders(folder):
    """{file: placeholders still in it}."""
    found = {}
    for name in page_files(folder):
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            marks = PLACEHOLDER.findall(f.read())
        if marks:
            found[name] = sorted(set(marks))
    return found


def build(out, env, source=SOURCE):
    """Writes the pages. (ready, [problems], [names of missing secrets])."""
    values, missing, problems = contact(env)
    if os.path.lexists(out):
        shutil.rmtree(out)
    shutil.copytree(source, out)
    for name in page_files(out):
        path = os.path.join(out, name)
        with open(path, encoding="utf-8") as f:
            text = f.read()
        with open(path, "w", encoding="utf-8") as f:
            f.write(fill(text, values))
    problems += page_problems(out)
    for name, marks in leftover_placeholders(out).items():
        unknown = [mark for mark in marks if mark[2:-2] not in CONTACT]
        if unknown:
            problems.append(f"{name}: unbekannter Platzhalter {', '.join(unknown)}")
    ready = not problems and not missing and not leftover_placeholders(out)
    return ready, problems, missing


# ---------------------------------------------------------------- online

def fetch(url, timeout=20):
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "KlimaBilanz-CI"}), timeout=timeout) as response:
        return response.status, response.read().decode("utf-8", "replace")


def live_problems(base, get=fetch):
    """What App Review would stumble over: a page that is not there, or one that still has a placeholder."""
    problems = []
    if not base.startswith("https://") or not base.endswith("/"):
        return ["die Adresse muss mit https:// beginnen und mit / enden"]
    for path in PAGES:
        try:
            status, text = get(base + path)
        except urllib.error.HTTPError as error:
            status, text = error.code, ""
        except (urllib.error.URLError, TimeoutError, OSError) as error:
            problems.append(f"{path or 'Startseite'}: nicht erreichbar ({type(error).__name__})")
            continue
        if status != 200:
            problems.append(f"{path or 'Startseite'}: nicht online (HTTP {status})")
        elif PLACEHOLDER.search(text):
            problems.append(f"{path or 'Startseite'}: enthält noch einen Platzhalter")
        elif path in WITH_CONTACT and "mailto:" not in text:
            problems.append(f"{path}: keine E-Mail-Adresse")
    return problems


# ---------------------------------------------------------------- command line

def output(**values):
    """Step outputs for the workflow."""
    path = os.environ.get("GITHUB_OUTPUT")
    if path:
        with open(path, "a", encoding="utf-8") as f:
            f.writelines(f"{key}={value}\n" for key, value in values.items())


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--out", help="folder for the finished pages")
    parser.add_argument("--live", metavar="URL", help="check the published pages instead")
    args = parser.parse_args(argv)
    if bool(args.out) == bool(args.live):
        parser.error("either --out or --live")
    if args.live:
        problems = live_problems(args.live)
        for problem in problems:
            print(f"✗ {problem}")
        print("Die Seiten sind online und vollständig." if not problems else f"Die Seiten sind noch nicht so weit: {len(problems)} Punkt(e).")
        return 1 if problems else 0
    ready, problems, missing = build(args.out, os.environ)
    for problem in problems:
        print(f"::error title=Webseite::{problem}")
    if missing:
        print("::notice title=Noch nicht veröffentlicht::Es fehlt noch: "
              + ", ".join(f"{secret} ({meaning})" for secret, meaning in CONTACT.values() if secret in missing)
              + ". So trägst du es ein: docs/APP_STORE.md")
    output(ready=str(ready).lower())
    if ready:
        print(f"{len(page_files(args.out))} Seiten fertig, alle Angaben sind da.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
