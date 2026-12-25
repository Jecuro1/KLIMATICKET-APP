"""Tests of the App Store texts (docs/store/de-DE) and of scripts/store_metadata.py: python3 scripts/test_store_metadata.py"""
import json
import os
import re
import sys
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import appstore_flavor  # noqa: E402
import build_site  # noqa: E402
import check_integration  # noqa: E402
import doc_numbers  # noqa: E402
import store_metadata  # noqa: E402

ROOT = store_metadata.ROOT


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding="utf-8") as f:
        return f.read()


def plain(text):
    """One kind of apostrophe and space, or a label with ’ would not be found."""
    return text.replace("’", "'").replace("\u00a0", " ").replace("\u202f", " ").replace('\\"', '"')


class RuleTests(unittest.TestCase):
    """What problems() finds, one change at a time."""

    def setUp(self):
        self.texts = store_metadata.read()

    def found(self, **changes):
        return store_metadata.problems(dict(self.texts, **{f"{name}.txt": text for name, text in changes.items()}))

    def test_the_texts_are_fine(self):
        self.assertEqual(self.found(), [])

    def test_limits_in_characters_or_bytes(self):
        self.assertEqual(self.found(subtitle="ö" * 30), [])
        self.assertIn("subtitle.txt: Untertitel hat 31 Zeichen, erlaubt sind 1 bis 30", self.found(subtitle="ö" * 31))
        self.assertEqual(self.found(keywords=",".join(["wörtchen"] + ["x" * 90])), [], "100 bytes, 99 characters")
        self.assertIn("keywords.txt: Keywords hat 101 Bytes, erlaubt sind 1 bis 100", self.found(keywords=",".join(["wörtchen"] + ["x" * 91])))
        self.assertIn("name.txt: Name hat 1 Zeichen, erlaubt sind 2 bis 30", self.found(name="K"))
        self.assertEqual(len(self.found(review_notes="é" * 2001)), 1)
        self.assertEqual(len(self.found(promotional_text="a" * 171)), 1)
        self.assertEqual(self.found(subtitle=None), ["subtitle.txt: fehlt"])

    def test_leftovers(self):
        for text in ("Schreib an <E-Mail>.", "Version {{X}}", "TODO: Text", "a  b", "a\tb", "Ende ", "a\r\nb"):
            with self.subTest(text=text):
                self.assertTrue(self.found(review_notes=text))
        self.assertTrue(self.found(subtitle="Lohnt\nsich"))

    def test_words_that_do_not_belong_on_the_page(self):
        good = self.texts["description.txt"]
        for text in ("auch über AltStore", "KlimaBilanz.ipa laden", "Beta-Version", "bald auch für Android", "mit Zug-Radar", "Fahrplan und Echtzeit",
                     "der Aussteige-Wecker", "deinen Zug live verfolgen", "Verspätung in Minuten", "Mehr auf https://seite.at/", "auf GitHub"):
            with self.subTest(text=text):
                self.assertTrue(self.found(description=good + "\n" + text))
        self.assertEqual(self.found(description=good + "\nVerspätungs-Tagebuch, lebendig, ein Ausgleich"), [])
        self.assertEqual(self.found(review_notes="Files are hosted on GitHub."), [])

    def test_name_subtitle_and_keywords_carry_no_brand_and_no_price(self):
        for changes in ({"name": "KlimaTicket Bilanz"}, {"subtitle": "Für das KlimaTicket"}, {"keywords": "öbb,bahn"}, {"keywords": "scotty,bahn"},
                        {"subtitle": "Kostenlos rechnen"}, {"keywords": "gratis,bahn"}):
            with self.subTest(changes=changes):
                self.assertEqual(len(self.found(**changes)), 1, self.found(**changes))

    def test_keywords_that_waste_bytes(self):
        for keywords, wanted in (("bahn, bus", "keine Leerzeichen"), ("bahn,,bus", "keine Leerzeichen"), ("bahn,pv", "mehr als zwei Zeichen"),
                                 ("bahn,Ticket", "schon in Name oder Untertitel"), ("bahn,bus,bahn", "steht doppelt")):
            with self.subTest(keywords=keywords):
                found = self.found(keywords=keywords)
                self.assertEqual(len(found), 1, found)
                self.assertIn(wanted, found[0])

    def test_what_the_description_has_to_say(self):
        found = self.found(description="Eine App.")
        self.assertEqual(len(found), 4, found)


class ClaimTests(unittest.TestCase):
    """The texts say what the app does, in the variant `store`: what `#if` takes out of it does not count here, nor does KlimaCore, which has the
    names of all functions in every variant. When one of these fails, change docs/store/de-DE together with the code – and the page in App
    Store Connect, because nothing copies the texts there."""

    @classmethod
    def setUpClass(cls):
        cls.texts = store_metadata.read()
        cls.description = cls.texts["description.txt"]
        store = appstore_flavor.conditions_for("store")
        cls.literals = plain("\n".join(literal for path in check_integration.swift_files("App/Sources", "Shared", "Widgets/Sources")
                                       for _, literal in check_integration.string_literals(
                                           check_integration.variant_source(check_integration.read_text(path), store))))

    def test_what_only_the_other_variants_have_does_not_count(self):
        for label, source in (("Live-Daten", ("Settings", "SetLiveDataSection.swift")), ("Aussteige-Wecker", ("ExitAlarm", "ExitAlarmSheet.swift"))):
            with self.subTest(label=label):
                self.assertIn(f'"{label}"', read("App", "Sources", "Features", *source))
                self.assertNotIn(f'"{label}"', self.literals)

    def test_the_number_of_stops(self):
        promised = int(re.search(r"Rund ([\d.]+) Haltestellen", self.description).group(1).replace(".", ""))
        stops = doc_numbers.numbers()["stops"][0]
        self.assertLess(abs(promised - stops) / stops, 0.03, f"{stops} Haltestellen in places.bin")

    def test_the_tickets(self):
        products = json.loads(read("App", "Resources", "tariffs.json"))["products"]
        names = " | ".join(product["name"] for product in products)
        kinds = re.search(r"KlimaTicket Ö \(([^)]+)\)", self.description).group(1).split(", ")
        self.assertEqual(kinds, ["Klassik", "Jugend", "Senior", "Spezial", "Familie"])
        for kind in kinds:
            self.assertRegex(names, rf"KlimaTicket Ö [^|]*{kind}")
        self.assertIn("die regionalen Tickets aller Bundesländer und die Jahreskarte Wien", self.description)
        self.assertEqual({state for product in products for state in product["states"]}, {"B", "K", "NÖ", "OÖ", "S", "ST", "T", "V", "W"})
        self.assertIn("jahreskarte wien", names.casefold())

    def test_every_label_quoted_in_the_review_notes_is_in_the_app(self):
        """App Review follows these steps word by word."""
        notes = plain(self.texts["review_notes.txt"])
        not_a_label = {"KlimaTicket", "Wien Hbf", "Salzburg Hbf", "+", "location", "Always"}
        quoted = [label for label in re.findall(r'"([^"]+)"', notes) if label not in not_a_label]
        self.assertGreater(len(quoted), 12, quoted)
        for label in dict.fromkeys(quoted):
            with self.subTest(label=label):
                if label.endswith("in KlimaBilanz?"):
                    label = label.removesuffix(" in KlimaBilanz?")
                self.assertIn(label, self.literals)

    def test_the_sections_named_in_the_description_are_in_the_app(self):
        for label in ("Was wäre wenn?", "Dein Jahr", "Zeitbilanz", "Verspätungs-Tagebuch", "Fahrt aufzeichnen", "Datenquellen", "Top-Strecken", "Lieblingsfahrten"):
            with self.subTest(label=label):
                self.assertIn(label, self.description)
                self.assertIn(plain(label), self.literals)

    def test_the_question_for_siri(self):
        """A phrase of the app, or Siri does not answer it."""
        for text in (self.description, self.texts["review_notes.txt"]):
            self.assertRegex(text, r"Wie viele Fahrten diesen Monat in KlimaBilanz\?")
        self.assertRegex(read("App", "Sources", "Core", "Shortcuts.swift"), r"Wie viele Fahrten \\\(\\\.\$period\) in \\\(\.applicationName\)")


class GuideTests(unittest.TestCase):
    """docs/APP_STORE.md, which the owner follows line by line on the phone."""

    @classmethod
    def setUpClass(cls):
        with open(store_metadata.GUIDE, encoding="utf-8") as f:
            cls.guide = f.read()
        cls.words = " ".join(cls.guide.split())

    def test_the_boxes_show_the_current_texts(self):
        texts = store_metadata.read()
        self.assertEqual(sorted(re.findall(r"<!-- store:(\w+) -->", self.guide)), sorted(name.removesuffix(".txt") for name in texts))
        self.assertTrue(store_metadata.with_texts(self.guide, texts) == self.guide, "python3 scripts/store_metadata.py --guide")

    def test_only_the_boxes_change(self):
        page = "vorher\n<!-- store:name -->\n```text\n{}```\ndazwischen\n```text\nandere\n```\n<!-- store:subtitle -->\n```text\nalt\n```\n"
        for old in ("", "alt\n", "alt\n\nzwei Absätze\n"):
            with self.subTest(old=old):
                self.assertEqual(store_metadata.with_texts(page.format(old), {"name.txt": "A\\1", "subtitle.txt": "B"}),
                                 page.format("A\\1\n").replace("alt\n", "B\n"))

    def test_what_it_names_exists(self):
        source = plain("\n".join(read("App", "Sources", *path) for path in (("Features", "DataHub", "DataHubView.swift"), (
            "Features", "Onboarding", "OnboardingWelcomeStep.swift"), ("Features", "Settings", "SetAboutSection.swift"))))
        for label in ("Daten & Sicherung", "Jetzt sichern", "Sicherung laden", "Rechtliches", "Feedback senden"):
            with self.subTest(label=label):
                self.assertTrue(label in self.words and f'"{label}"' in source)
        self.assertEqual(set(re.findall(r"KONTAKT_\w+", self.guide)), {secret for secret, _ in build_site.CONTACT.values()})
        for name in re.findall(r"actions/workflows/([\w-]+\.yml)", self.guide):
            self.assertTrue(os.path.exists(os.path.join(ROOT, ".github", "workflows", name)), name)
        for page in re.findall(r"https://jecuro1\.github\.io/KLIMATICKET-APP/([\w/]*)", self.guide):
            self.assertIn(page, build_site.PAGES)

    def test_links_inside_the_guide(self):
        """As GitHub makes them: lower case, spaces to hyphens, punctuation gone."""
        anchors = {re.sub(r"[^\w\- ]", "", title.strip().lower()).replace(" ", "-") for title in re.findall(r"(?m)^#+ (.+)$", self.guide)}
        links = re.findall(r"\]\(#([^)]+)\)", self.guide)
        self.assertGreater(len(links), 9)
        self.assertEqual([link for link in links if link not in anchors], [])


if __name__ == "__main__":
    unittest.main()
