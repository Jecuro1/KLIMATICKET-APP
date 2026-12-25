#!/usr/bin/env python3
"""The texts of the App Store page (docs/store/de-DE/*.txt): are they within Apple's limits, and do they say only what the store version does?

  store_metadata.py          prints the length of every text and what is wrong; exits 1 if something is
  store_metadata.py --guide  … and writes the texts into the grey boxes of docs/APP_STORE.md, where the owner copies them

App Store Connect counts keywords and review notes in bytes (an „ö“ is two), everything else in characters
(developer.apple.com/help/app-store-connect/reference/app-information and …/platform-version-information, December 2026).
The texts are pasted by hand (docs/APP_STORE.md); scripts/test_store_metadata.py checks them in CI."""
import argparse
import os
import re
import sys

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FOLDER = os.path.join(ROOT, "docs", "store", "de-DE")
GUIDE = os.path.join(ROOT, "docs", "APP_STORE.md")
# <!-- store:subtitle --> and the grey box below it
BOX = re.compile(r"(?<=<!-- store:)(\w+)( -->\n```text\n)(?:(?!```).*\n)*(?=```\n)")

# {file: (field in App Store Connect, unit, shortest, longest)}
FIELDS = {
    "name.txt": ("Name", "Zeichen", 2, 30),
    "subtitle.txt": ("Untertitel", "Zeichen", 1, 30),
    "promotional_text.txt": ("Werbetext", "Zeichen", 1, 170),
    "description.txt": ("Beschreibung", "Zeichen", 1, 4000),
    "keywords.txt": ("Keywords", "Bytes", 1, 100),
    "review_notes.txt": ("Hinweise für das Prüfteam", "Bytes", 1, 4000),
}
ONE_LINE = ("name.txt", "subtitle.txt", "promotional_text.txt", "keywords.txt")

PLACEHOLDER = re.compile(r"\{\{|\}\}|<[^>\n]*>|\bTODO\b|\bTBD\b|\bXXX\b|\?\?\?")
# Guideline 2.3.10 (other stores and ways to install) and 2.2 (nothing unfinished)
NOT_APPLE = re.compile(r"(?i)altstore|sidestore|sideload|\.ipa\b|itms-services|\bandroid\b|google play|test ?flight|\bbeta|\bdemnächst\b|\bcoming soon\b")
# What the store version does not have (compile condition NOLIVE). The diary of delays is typed by hand and stays.
LIVE = re.compile(r"(?i)fahrplan|\bradar\b|echtzeit|\blive\b|wecker|abfahrt|verfolg|störung|gleis|verspätung(?!s-tagebuch)|\breal[- ]?time\b|timetable|departure")
# Guideline 2.3.7: no names of other apps or brands in the keywords. In the description they only say what the app is for.
BRANDS = re.compile(r"(?i)klima ?ticket|öbb|oebb|scotty|wegfinder|wienmobil|wiener linien|westbahn|\bvor\b|\bvvt\b|\bvmobil|apple|iphone")
# Guideline 2.3.7, too: no prices in name, subtitle and keywords
PRICE = re.compile(r"(?i)gratis|kostenlos|\bfree\b|€|\beuro?\b|\d+ ?%")


def read(folder=FOLDER):
    """{file: text without the final newline}; a missing file is None."""
    texts = {}
    for name in FIELDS:
        try:
            with open(os.path.join(folder, name), encoding="utf-8", newline="") as f:
                texts[name] = f.read().removesuffix("\n")
        except FileNotFoundError:
            texts[name] = None
    return texts


def length(name, text):
    return len(text.encode("utf-8")) if FIELDS[name][1] == "Bytes" else len(text)


def words(text):
    return re.findall(r"[^\W_]+", text.casefold())


def problems(texts):
    """One line per problem, beginning with the file."""
    found = []

    def report(name, message):
        found.append(f"{name}: {message}")

    for name, (field, unit, shortest, longest) in FIELDS.items():
        text = texts.get(name)
        if text is None:
            report(name, "fehlt")
            continue
        count = length(name, text)
        if not shortest <= count <= longest:
            report(name, f"{field} hat {count} {unit}, erlaubt sind {shortest} bis {longest}")
        if text != text.strip():
            report(name, "Leerraum am Anfang oder Ende")
        if name in ONE_LINE and "\n" in text:
            report(name, "nur eine Zeile")
        for line, content in enumerate(text.split("\n"), 1):
            if re.search(r"[\t\r\u200b\ufeff]|  | $", content):
                report(name, f"Zeile {line}: Tabulator, doppelter oder unsichtbarer Leerraum")
        for pattern, why in ((PLACEHOLDER, "ein Platzhalter"), (NOT_APPLE, "das gehört nicht auf eine App-Store-Seite"),
                             (LIVE, "das kann die Store-Version nicht")):
            for match in dict.fromkeys(hit.group(0) for hit in pattern.finditer(text)):
                report(name, f"„{match}“ – {why}")
        if name != "review_notes.txt" and re.search(r"(?i)github|https?://", text):
            report(name, "Adressen und GitHub nur in den Hinweisen für das Prüfteam")
        if name in ("name.txt", "subtitle.txt", "keywords.txt"):
            for match in dict.fromkeys(hit.group(0) for hit in PRICE.finditer(text)):
                report(name, f"„{match}“ – kein Preis in Name, Untertitel und Keywords (Guideline 2.3.7)")
            for match in dict.fromkeys(hit.group(0) for hit in BRANDS.finditer(text)):
                report(name, f"„{match}“ – kein fremder Name in Name, Untertitel und Keywords (Guideline 2.3.7)")

    if texts.get("keywords.txt"):
        keywords = texts["keywords.txt"].split(",")
        known = set(words((texts.get("name.txt") or "") + " " + (texts.get("subtitle.txt") or "")))
        for word in keywords:
            if word != word.strip() or not word:
                report("keywords.txt", f"„{word}“ – nur Kommas zwischen den Wörtern, keine Leerzeichen (sie zählen mit)")
            elif len(word) < 3:
                report("keywords.txt", f"„{word}“ – Apple nimmt nur Wörter mit mehr als zwei Zeichen")
            if word.casefold() in known:
                report("keywords.txt", f"„{word}“ steht schon in Name oder Untertitel, dort sucht Apple auch")
        for word in dict.fromkeys(word for word in keywords if keywords.count(word) > 1):
            report("keywords.txt", f"„{word}“ steht doppelt")

    description = texts.get("description.txt") or ""
    for wanted in ("unabhängiges Projekt und keine offizielle App", "keine Verbindung", "kein Fahrschein", "ohne Gewähr"):
        if description and wanted not in description:
            report("description.txt", f"„{wanted}“ fehlt")
    return found


def with_texts(guide, texts):
    """The guide with the current texts in its boxes."""
    return BOX.sub(lambda box: f"{box[1]}{box[2]}{texts[box[1] + '.txt']}\n", guide)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--guide", action="store_true", help="write the texts into docs/APP_STORE.md")
    args = parser.parse_args(argv)
    texts = read()
    for name, (field, unit, _, longest) in FIELDS.items():
        if texts[name] is not None:
            print(f"{field:<28}{length(name, texts[name]):>5} von {longest} {unit}")
    found = problems(texts)
    for line in found:
        print(f"✗ {line}")
    if args.guide and not found:
        with open(GUIDE, encoding="utf-8") as f:
            guide = f.read()
        with open(GUIDE, "w", encoding="utf-8") as f:
            f.write(with_texts(guide, texts))
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
