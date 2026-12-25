"""Tests of the web pages (site/), of scripts/build_site.py and of .github/workflows/pages.yml: python3 scripts/test_site.py"""
import contextlib
import io
import os
import re
import sys
import tempfile
import unittest
import urllib.error
from unittest import mock

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_site  # noqa: E402
import check_integration  # noqa: E402

ROOT = build_site.ROOT
CONTACT = {"KONTAKT_NAME": "Rosi O'Test & Co", "KONTAKT_ORT": "6580 Bergdorf", "KONTAKT_EMAIL": "hallo@klimabilanz-probe.at"}


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding="utf-8") as f:
        return f.read()


def text_of(html):
    """What a reader sees, in one line."""
    return " ".join(re.sub(r"<[^>]+>", " ", re.sub(r"<!--.*?-->", " ", html, flags=re.S)).replace("&shy;", "").replace("&amp;", "&").split())


class BuildTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.out = os.path.join(self.tmp.name, "_site")

    def tearDown(self):
        self.tmp.cleanup()

    def page(self, name):
        with open(os.path.join(self.out, name, "index.html"), encoding="utf-8") as f:
            return f.read()

    def test_the_pages_themselves_are_fine(self):
        self.assertEqual(build_site.page_problems(build_site.SOURCE), [])

    def test_without_the_contact_nothing_is_ready_and_the_gap_stays_visible(self):
        ready, problems, missing = build_site.build(self.out, {})
        self.assertFalse(ready)
        self.assertEqual(problems, [])
        self.assertEqual(missing, ["KONTAKT_NAME", "KONTAKT_ORT", "KONTAKT_EMAIL"])
        self.assertIn("{{NAME}}", self.page("impressum"))
        self.assertEqual(sorted(build_site.leftover_placeholders(self.out)), sorted(path + "index.html" for path in build_site.WITH_CONTACT))

    def test_one_missing_value_is_enough_to_stop_it(self):
        for secret in CONTACT:
            with self.subTest(secret=secret):
                ready, problems, missing = build_site.build(self.out, dict(CONTACT, **{secret: "  \n"}))
                self.assertEqual((ready, problems, missing), (False, [], [secret]))

    def test_with_the_contact_the_pages_are_complete(self):
        ready, problems, missing = build_site.build(self.out, dict(CONTACT, KONTAKT_EMAIL=" hallo@klimabilanz-probe.at\n"))
        self.assertEqual((ready, problems, missing), (True, [], []))
        self.assertEqual(build_site.leftover_placeholders(self.out), {})
        self.assertIn("Rosi O&#x27;Test &amp; Co<br>6580 Bergdorf, Österreich", self.page("impressum"))
        for path in build_site.WITH_CONTACT:
            self.assertIn('href="mailto:hallo@klimabilanz-probe.at">hallo@klimabilanz-probe.at</a>', self.page(path), path)

    def test_a_value_somebody_typed_to_try_it_is_refused(self):
        for secret, value in (("KONTAKT_NAME", "Max Mustermann"), ("KONTAKT_NAME", "Rosi"), ("KONTAKT_NAME", "{{NAME}} X"), ("KONTAKT_ORT", "Ort"),
                              ("KONTAKT_ORT", "Musterstadt"), ("KONTAKT_EMAIL", "hallo"), ("KONTAKT_EMAIL", "hallo@localhost"),
                              ("KONTAKT_EMAIL", "ich@example.com"), ("KONTAKT_EMAIL", "a@b.at, c@d.at"), ("KONTAKT_EMAIL", 'x"@y.at')):
            with self.subTest(secret=secret, value=value):
                ready, problems, _ = build_site.build(self.out, dict(CONTACT, **{secret: value}))
                self.assertFalse(ready)
                self.assertEqual(len(problems), 1, problems)
                self.assertTrue(problems[0].startswith(secret), problems)
                self.assertNotIn(value, problems[0], "the log is public")

    def run_main(self, env):
        printed, outputs = io.StringIO(), os.path.join(self.tmp.name, "outputs")
        open(outputs, "w").close()
        with mock.patch.dict(os.environ, dict(env, GITHUB_OUTPUT=outputs), clear=True), contextlib.redirect_stdout(printed):
            code = build_site.main(["--out", self.out])
        with open(outputs, encoding="utf-8") as f:
            return code, printed.getvalue(), f.read()

    def test_the_command_says_whether_to_publish_and_no_value(self):
        code, printed, outputs = self.run_main({})
        self.assertEqual((code, outputs), (0, "ready=false\n"))
        self.assertIn("KONTAKT_NAME (Vor- und Nachname)", printed)
        code, printed, outputs = self.run_main(CONTACT)
        self.assertEqual((code, outputs), (0, "ready=true\n"))
        code2, printed2, outputs = self.run_main(dict(CONTACT, KONTAKT_EMAIL="falsch"))
        self.assertEqual((code2, outputs), (1, "ready=false\n"))
        for value in [*CONTACT.values(), "falsch"]:
            self.assertNotIn(value, printed + printed2)


class PageRuleTests(unittest.TestCase):
    """What page_problems finds, one change at a time."""

    def problems(self, old, new, page="support/index.html"):
        with tempfile.TemporaryDirectory() as folder:
            out = os.path.join(folder, "_site")
            build_site.build(out, CONTACT)
            path = os.path.join(out, page)
            with open(path, encoding="utf-8") as f:
                text = f.read()
            self.assertIn(old, text)
            with open(path, "w", encoding="utf-8") as f:
                f.write(text.replace(old, new, 1))
            return build_site.page_problems(out)

    def test_each_rule(self):
        for new, expected in (
            ("<script>x()</script></main>", "<script> gehört nicht"),
            ('<img src="https://zaehler.at/x.gif" alt=""></main>', "lädt etwas von außen"),
            ('<a href="../gibtsnicht/">x</a></main>', "führt ins Leere"),
            ('<a href="../datenschutz/#nirgends">x</a></main>', "diese Stelle gibt es nicht"),
            ('<a href="http://unsicher.at/">x</a></main>', "nur https"),
            ('<a href="/KLIMATICKET-APP/">x</a></main>', "ein Weg innerhalb der Seiten"),
            ('<p onclick="x()">x</p></main>', "onclick="),
        ):
            with self.subTest(expected=expected):
                found = self.problems("</main>", new)
                self.assertEqual(len(found), 1, found)
                self.assertIn(expected, found[0])
        self.assertIn("kein Link zu impressum/", self.problems('<a href="../impressum/">Impressum</a>', "")[0])
        self.assertIn("Content-Security-Policy", self.problems("default-src 'none'; ", "")[0])

    def test_a_missing_page_is_reported(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertEqual(len([line for line in build_site.page_problems(folder) if line.endswith("fehlt")]), len(build_site.PAGES))


class LiveTests(unittest.TestCase):
    BASE = "https://seite.at/app/"

    def test_pages_that_are_there_and_complete_pass(self):
        self.assertEqual(build_site.live_problems(self.BASE, get=lambda url: (200, '<a href="mailto:a@b.at">')), [])

    def test_what_app_review_would_see(self):
        def get(url):
            if url.endswith("impressum/"):
                raise urllib.error.HTTPError(url, 404, "Not Found", {}, None)
            if url.endswith("support/"):
                return 200, "Kontakt: per Brieftaube"
            if url.endswith("datenschutz/"):
                return 200, "mailto:{{EMAIL}}"
            if url.endswith("nutzungsbedingungen/"):
                raise urllib.error.URLError("x")
            return 200, "mailto:"
        found = build_site.live_problems(self.BASE, get=get)
        self.assertEqual([line.split(":")[0] for line in found], ["datenschutz/", "impressum/", "nutzungsbedingungen/", "support/"])
        self.assertIn("HTTP 404", found[1])

    def test_the_address_must_be_a_folder(self):
        self.assertTrue(build_site.live_problems("https://seite.at/app"))
        self.assertTrue(build_site.live_problems("http://seite.at/app/"))


class ContentTests(unittest.TestCase):
    """The policy says what the code does. When one of these fails, change the page and the date on it together with the code."""

    # (what the policy says, the file that decides it, the line it must have)
    PERIODS = [
        ("höchstens 36 Stunden", "Packages/KlimaCore/Sources/KlimaCore/Detection/RollingPointBuffer.swift", r"maxAge: TimeInterval = 36 \* 3600\b"),
        ("bleibt höchstens 14 Tage", "Packages/KlimaCore/Sources/KlimaCore/Detection/DetectionLog.swift", r"maxAge: TimeInterval = 14 \* 86_400\b"),
        ("verschwindet nach 14 Tagen ohne Entscheidung", "App/Sources/Data/Repository+Detection.swift", r"addingTimeInterval\(-14 \* 86_400\)"),
        ("ein kleiner Eintrag 90 Tage", "App/Sources/Data/Repository+Detection.swift", r"addingTimeInterval\(-90 \* 86_400\)"),
        ("Startzeiten der letzten 30 Tage", "App/Sources/Services/Diagnostics/DiagnosticsStore.swift", r"retention: TimeInterval = 30 \* 86_400\b"),
        ("höchstens alle 12 Stunden", "App/Sources/Services/TariffService.swift", r"< 12 \* 3600\b"),
        ("Termine der nächsten 14 Tage", "Packages/KlimaCore/Sources/KlimaCore/CalendarSuggestions/SuggestionPlanner.swift", r"windowDays = 14\b"),
        ("der letzten 7 Tage, dazu je eine aus 4 Wochen und 3 Monaten", "Packages/KlimaCore/Sources/KlimaCore/DataHub/BackupRetention.swift",
         r"dailyCount = 7\b[\s\S]*weeklyCount = 4\b[\s\S]*monthlyCount = 3\b"),
    ]

    def setUp(self):
        self.policy = text_of(read("site", "datenschutz", "index.html"))

    def test_the_periods_are_those_of_the_code(self):
        for sentence, source, pattern in self.PERIODS:
            with self.subTest(sentence=sentence):
                self.assertIn(sentence, self.policy)
                self.assertRegex(read(*source.split("/")), pattern)

    def test_the_short_text_in_the_app_says_the_same(self):
        copy = read("App", "Sources", "Core", "Copy.swift")
        for period in ("höchstens 36 Stunden", "höchstens 14 Tage", "90 Tage"):
            self.assertIn(period, copy)
        self.assertRegex(copy, r"privacyDownloads = .*GitHub.*Apple")

    def test_the_download_takes_no_cookies(self):
        """„keine Cookies“: github.com sets one that lasts a year, and URLSession.shared would keep it and send it back every time."""
        self.assertIn("keine Cookies", self.policy)
        for source in ("App/Sources/Services/TariffService.swift", "App/Sources/Services/Tariff/RelationPackService.swift"):
            code = check_integration.code_only(read(*source.split("/")))
            self.assertNotIn("URLSession.shared", code, source)
            self.assertIn("httpCookieStorage = nil", code, source)

    def test_the_photo_of_the_ticket(self):
        """A picture with the holder's name on it: kept in the store, left out of the app's own backups, chosen in Apple's picker."""
        self.assertIn("var photoData: Data?", read("Shared", "Models.swift"))
        self.assertIn(".photosPicker(", read("App", "Sources", "Features", "Ticket", "TicketView.swift"))
        self.assertIn("ein Foto deines Tickets", self.policy)
        self.assertIn("Von deinen Fotos sieht die App nur das eine, das du auswählst.", self.policy)
        for name in ("Backup.swift", "Backup+V3.swift"):
            self.assertNotIn("photoData", read("App", "Sources", "Data", name))
        self.assertIn("Das Foto deines Tickets ist nicht darin.", self.policy)
        self.assertIn("Nur das Foto deines Tickets und die Adresse für Briefe sind nicht dabei", text_of(read("site", "support", "index.html")))

    def test_every_recipient_of_the_store_variant_is_named(self):
        """The app itself names them in Funktionen › Datenschutz-Überblick; the live services belong to the other page."""
        build = read("Packages", "KlimaCore", "Sources", "KlimaCore", "FeatureGate", "FeatureRegistry.swift")
        recipients = re.search(r"enum FeatureRecipient[^{]*\{\s*case ([\w, ]+)", build).group(1).replace(" ", "").split(",")
        self.assertEqual(recipients, ["oebbTimetable", "oebbShop", "vao", "cloud", "github", "appleMaps", "device"], "a new recipient belongs into the policy")
        for name in ("GitHub", "Apple"):
            self.assertIn(name, self.policy)
        test_versions = text_of(read("site", "datenschutz", "testversion", "index.html"))
        for name in ("ÖBB-Personenverkehr AG", "Verkehrsauskunft Österreich", "fahrplan.oebb.at", "shop.oebbtickets.at", "anachb.vor.at"):
            self.assertIn(name, test_versions)
            self.assertNotIn(name, self.policy)

    def test_the_law_wants_these(self):
        for wanted in ("{{NAME}}", "{{ORT}}", "{{EMAIL}}", "Art. 6 Abs. 1 lit. f DSGVO", "Art. 15 bis 21", "Datenschutzbehörde", "Barichgasse 40–42", "Stand: "):
            self.assertIn(wanted, self.policy)
        imprint = text_of(read("site", "impressum", "index.html"))
        for wanted in ("{{NAME}}", "{{ORT}}", "{{EMAIL}}", "§ 25 Mediengesetz", "keine offizielle App"):
            self.assertIn(wanted, imprint)

    def test_nothing_that_apple_does_not_want_to_read(self):
        """Guideline 2.3.10 for the pages the store links to: no other stores, no sideloading; 2.2: no beta."""
        for name in build_site.page_files(build_site.SOURCE):
            text = read("site", *name.split("/"))
            self.assertNotRegex(text, r"(?i)altstore|sidestore|\.ipa\b|itms-services|sideload|android|\bbeta\b", name)


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        self.text = read(".github", "workflows", "pages.yml")
        self.steps, self.outside = check_integration.workflow_steps(self.text)

    def test_it_publishes_only_complete_pages(self):
        upload = [step for step in self.steps if "upload-pages-artifact" in step[3]]
        self.assertEqual(len(upload), 1)
        self.assertEqual(upload[0][2], "steps.site.outputs.ready == 'true'")
        self.assertRegex(upload[0][3], r"path: _site\b")
        deploy = self.outside[self.outside.index("  deploy:"):]
        self.assertIn("if: needs.build.outputs.ready == 'true'", deploy)
        self.assertEqual(self.outside.count("pages: write"), 1)
        self.assertIn("pages: write", deploy)

    def test_the_contact_comes_from_secrets_of_the_building_step_only(self):
        """GitHub hides secrets in the public log; a repository variable would stand there in plain text."""
        for secret, _ in build_site.CONTACT.values():
            self.assertEqual(self.text.count("${{ secrets.%s }}" % secret), 1)
            self.assertNotIn(f"vars.{secret}", self.text)
        self.assertNotIn("secrets.", self.outside)


if __name__ == "__main__":
    unittest.main()
