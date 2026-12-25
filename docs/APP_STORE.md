# KlimaBilanz in den App Store bringen

Diese Anleitung ist für dich, auch wenn du so etwas noch nie gemacht hast. Geh einen Schritt nach dem anderen. Nach jedem Schritt kannst du
aufhören und an einem anderen Tag weitermachen.

**Nichts kommt in den App Store, bevor du es in Schritt 8 und 9 selbst machst.** Du kannst bis dahin nichts kaputt machen.

**So liest du sie**

- **Fett** heißt: Das steht auf dem Bildschirm, dort tippst du hin.
- „Du siehst“ heißt: Daran erkennst du, dass es geklappt hat.
- *(In Klammern)* steht der englische Name. Die deutschen Namen in App Store Connect konnte ich nicht alle nachsehen: Passt einer nicht
  genau, nimm den ähnlichsten.
- „Dein Helfer“ ist, wer dir beim Programmieren hilft, zum Beispiel Claude.
- Öffne die Links in **Safari**. Geht stattdessen die GitHub-App auf und du findest einen Knopf nicht: Kopier die Adresse und füg sie in Safari
  oben ein.
- Zeigt dein iPhone auf einer Seite zu wenig an: Tippe in der Adressleiste auf das kleine Symbol links, dann auf **Desktop-Website
  anfordern**. An einem Computer geht das Ausfüllen leichter, nötig ist er nicht.

## Wo du gerade stehst

Stand: 25. Dezember 2026

**Konto und Cloud-Sicherung kommen noch dazu.** So hast du es entschieden, dein Helfer baut gerade daran. Für dich heißt das:

- **Schritt 1 bis 4 kannst du jetzt schon machen.** Davon musst du später nichts wiederholen. Nur mit den Rechtstexten (4c) gehst du besser erst
  zu jemandem, wenn das Konto fertig ist: Die Datenschutzerklärung ändert sich dadurch, und du zahlst sonst zweimal.
- **Mit Schritt 5 bis 8 wartest du,** bis dein Helfer sagt, dass alles fertig ist. Bis dahin ändern sich noch die Texte, die Bilder und die Antworten
  zum Datenschutz.

| | Was | Zeit für dich | Stand |
|---|---|---|---|
| | Entwicklerkonto, App-Eintrag, Schlüssel, Testgruppe | – | **erledigt** |
| 1 | [Name, Ort und E-Mail-Adresse eintragen](#1-name-ort-und-e-mail-adresse-eintragen) | 5 Minuten | **das kommt als Nächstes** |
| 2 | [Webseite online stellen](#2-webseite-online-stellen) | 5 Minuten | nach Schritt 1 |
| 3 | [Testversion auf dein iPhone holen](#3-testversion-auf-dein-iphone-holen) | 2 Minuten, dann warten | geht jederzeit |
| 4 | [Offene Fragen klären](#4-offene-fragen-klären) | kann Wochen dauern | offen, **vor dem Einreichen nötig** |
| 5 | [App-Store-Version bauen](#5-app-store-version-bauen) | 2 Minuten, dann warten | **warte noch** (siehe oben) |
| 6 | [Seite im App Store ausfüllen](#6-seite-im-app-store-ausfüllen) | 45 Minuten | **warte noch** (siehe oben) |
| 7 | [Bilder hochladen](#7-bilder-hochladen) | 15 Minuten | nach Schritt 5 und 6 |
| 8 | [Einreichen](#8-einreichen) | 2 Minuten | nur du |
| 9 | [Warten und veröffentlichen](#9-warten-und-veröffentlichen) | 1 Minute | nur du |

**Welche Versionen gibt es?**

| | Testversion („intern“) | App-Store-Version („store“) | Datei von GitHub (`.ipa`) |
|---|---|---|---|
| Für wen | nur für dich, über TestFlight | für alle, über den App Store | für AltStore und SideStore |
| Fahrten, Statistik, Ticket, Widgets, Siri | ja | ja | ja |
| Fahrplan, Verspätungen, Zug-Radar, Aussteige-Wecker | ja | nein, dafür fehlt die Erlaubnis der ÖBB | ja |
| Konto und Cloud-Sicherung (freiwillig) | kommt noch | kommt noch | kommt noch |
| Logos und Wappen | nein | nein | ja |
| Prüft Apple sie? | nein | ja | nein |

Deine Fahrten aus der Version von AltStore oder SideStore nimmst du so mit: Tippe dort auf **Einstellungen › Daten & Sicherung › Jetzt
sichern**. Öffne danach die neue App und tippe auf der ersten Seite auf **Sicherung laden**. Die Datei liegt in der App „Dateien“ unter
„Auf meinem iPhone › KlimaBilanz › Sicherungen“.

---

## 1. Name, Ort und E-Mail-Adresse eintragen

Auf der Webseite der App muss stehen, wer sie macht. Apple und das Gesetz verlangen das.

**Diese drei Angaben sieht danach jeder im Internet:** dein Name, dein Wohnort und eine E-Mail-Adresse. Die Straße trägst du nicht ein; ob
sie doch ins Impressum gehört, klärst du in Schritt 4. Nimm nicht deine private E-Mail-Adresse, sondern leg dir eine eigene für die App an.

1. Öffne <https://github.com/Jecuro1/KLIMATICKET-APP/settings/secrets/actions>.
   Du siehst eine Liste mit Einträgen, die du schon gemacht hast, zum Beispiel APPLE_TEAM_ID. Lass sie so.
2. Tippe auf den grünen Knopf **New repository secret**.
3. In das Feld **Name** schreibst du genau das: `KONTAKT_NAME`
4. In das Feld **Secret** schreibst du deinen Vornamen und Nachnamen.
5. Tippe auf **Add secret**.
   Du siehst wieder die Liste, jetzt mit KONTAKT_NAME.
6. Tippe noch einmal auf **New repository secret**. Name: `KONTAKT_ORT`. Secret: der Ort, in dem du wohnst. **Add secret**.
7. Tippe noch einmal auf **New repository secret**. Name: `KONTAKT_EMAIL`. Secret: die E-Mail-Adresse. **Add secret**.

Vertippt? Tippe in der Liste rechts auf den Stift und schreib es neu.

## 2. Webseite online stellen

1. Öffne <https://github.com/Jecuro1/KLIMATICKET-APP/actions/workflows/pages.yml>.
2. Tippe auf den grauen Knopf **Run workflow**. Ein kleines Fenster geht auf.
3. Tippe dort auf den grünen Knopf **Run workflow**.
4. Warte eine Minute und lade die Seite neu.
   Du siehst ganz oben „Webseite“ mit einem grünen Häkchen.
5. Tippe auf diese Zeile.
   Du siehst „Prüfen“ und „Veröffentlichen“, beide mit grünem Häkchen. Ist „Veröffentlichen“ grau, fehlt noch etwas aus Schritt 1. Tippe auf
   „Prüfen“, dort steht, was.
6. Öffne nacheinander diese Seiten. Stimmen Name, Ort und E-Mail-Adresse?
   - <https://jecuro1.github.io/KLIMATICKET-APP/impressum/>
   - <https://jecuro1.github.io/KLIMATICKET-APP/datenschutz/>
   - <https://jecuro1.github.io/KLIMATICKET-APP/support/>
   - <https://jecuro1.github.io/KLIMATICKET-APP/nutzungsbedingungen/>
7. Schick dir selbst eine E-Mail an die Adresse. Kommt sie an? Dann ist alles gut.

## 3. Testversion auf dein iPhone holen

Das geht jederzeit und hat mit dem App Store noch nichts zu tun.

1. Öffne <https://github.com/Jecuro1/KLIMATICKET-APP/actions/workflows/appstore.yml>.
2. Tippe auf **Run workflow**. Ein kleines Fenster geht auf. Lass alles, wie es ist: „intern“ steht schon da.
3. Tippe auf den grünen Knopf **Run workflow**.
4. Warte. Meistens dauert es 20 Minuten, manchmal länger.
   Du siehst „App Store · intern zu TestFlight“ mit einem grünen Häkchen, und TestFlight meldet sich auf deinem iPhone.
5. Öffne die App **TestFlight**.
6. Tippe bei KlimaBilanz auf **Installieren** oder **Aktualisieren**.

Eine Testversion läuft nach 90 Tagen ab. Bau dann einfach eine neue.

## 4. Offene Fragen klären

Diese Punkte kann dir niemand abnehmen. Sie müssen erledigt sein, bevor du einreichst: Apple fragt dich, ob du alle Rechte an fremden
Inhalten hast, und das musst du ehrlich mit Ja beantworten können.

**a) Die Fahrpreise der ÖBB.** In der App steckt eine Tabelle, die aus den Preislisten auf oebb.at gebaut ist. Eine Erlaubnis dafür gibt es
noch nicht. Du hast zwei Möglichkeiten:

- Du fragst die ÖBB. Der Brief liegt fertig in [OEBB_ANFRAGE.md](OEBB_ANFRAGE.md).
- Oder die Tabelle kommt aus der App-Store-Version heraus. Dann schätzt die App den Preis nach Kilometern. Sag das deinem Helfer.

**b) Die Haltestellen.** Ein Teil der Liste kommt aus einer Quelle, bei der keine Lizenz angegeben ist. Es gibt dieselben Daten mit Lizenz:

1. Öffne <https://data.mobilitaetsverbuende.at>.
2. Leg dir ein kostenloses Konto an und stimm der Datenlizenz zu.
3. Sag deinem Helfer Bescheid. Er sagt dir, welche Dateien er braucht, und tauscht sie aus. Schreib dein Passwort nie in einen Chat.

**c) Die Rechtstexte.** Datenschutzerklärung, Nutzungsbedingungen und Impressum beschreiben genau, was die App macht. Ob sie rechtlich
reichen, kann nur jemand sagen, der sich mit Recht auskennt. Diese Fragen kannst du mitnehmen:

- Reichen Name, Wohnort und E-Mail-Adresse im Impressum, oder braucht es die ganze Anschrift (§ 5 ECG, § 25 MedienG)?
- Passen die Rechtsgrundlagen in der Datenschutzerklärung (Art. 6 DSGVO)?
- Passt, was dort über GitHub steht (Übermittlung in die USA, Cookies beim Laden der Preise, § 165 TKG)?
- Sind die Sätze zur Haftung in den Nutzungsbedingungen gültig (KSchG), und passen sie neben die Standardbedingungen von Apple?
- Darf „KlimaTicket“ so vorkommen, wie es auf der Seite im App Store steht?

**d) Stimmt das noch?** Auf der Webseite steht: kostenlos, ohne Werbung, ohne Einnahmen. Und bei Apple hast du angegeben, dass du kein Händler
bist. Ändert sich daran etwas, klär es zuerst.

## 5. App-Store-Version bauen

1. Öffne <https://github.com/Jecuro1/KLIMATICKET-APP/actions/workflows/appstore.yml>.
2. Tippe auf **Run workflow**. Ein kleines Fenster geht auf.
3. Tippe auf das Feld, in dem „intern“ steht, und wähl **store**. Alles andere bleibt, wie es ist.
4. Tippe auf den grünen Knopf **Run workflow**.
5. Warte, meistens 20 Minuten.
   Du siehst „App Store · store zu TestFlight“ mit einem grünen Häkchen. Ist es rot, lies [Wenn etwas nicht klappt](#wenn-etwas-nicht-klappt).
6. Tippe auf diese Zeile und wisch nach unten. Dort steht zum Beispiel „KlimaBilanz 1.5.0 (1012)“. **Schreib dir beide Zahlen auf.**
7. Öffne **TestFlight** und aktualisiere KlimaBilanz. Das ist jetzt genau die App, die alle bekommen würden.
   Fahrplan, Zug-Radar und Aussteige-Wecker fehlen darin, das ist so gewollt. Deine Fahrten bleiben. Willst du die Testversion mit allem
   zurück, mach danach Schritt 3 noch einmal.
8. Probier sie in Ruhe aus:
   - Fahrt eintragen, Statistik ansehen, Ticket ansehen, ein Widget auf den Home-Bildschirm legen
   - **Einstellungen › Rechtliches**: Gehen alle drei Seiten auf?
   - **Einstellungen › Feedback senden**: Steht deine neue E-Mail-Adresse drin?

## 6. Seite im App Store ausfüllen

Öffne <https://appstoreconnect.apple.com/apps> und tippe auf **KlimaBilanz**. Lass diese Anleitung in einem zweiten Tab offen.

**So kopierst du einen Text:** Tippe rechts oben im grauen Kasten auf das Symbol mit den zwei Blättern. Siehst du es nicht, drück lange auf den
Text und wähl alles aus. Kopier nur aus dieser Anleitung, dann passt die Länge.

### 6a. App-Informationen

1. Tippe links unter „Allgemein“ auf **App-Informationen** *(App Information)*.
2. Im Feld **Name** steht schon das hier. Lass es so:

<!-- store:name -->
```text
KlimaBilanz
```

3. In das Feld **Untertitel** *(Subtitle)* kommt:

<!-- store:subtitle -->
```text
Lohnt sich dein Öffi-Ticket?
```

4. Bei **Kategorie** *(Category)* wählst du als erste **Reisen** *(Travel)*. Die zweite bleibt leer.
5. Weiter unten bei „Altersfreigaben“ tippst du auf **Altersfreigaben einrichten** *(Set Up Age Ratings)*. Beantworte jede Frage mit **Nein** oder
   **Keine** *(None)* und tippe auf **Weiter** *(Next)*. Ganz am Schluss wählst du **Nicht zutreffend** *(Not Applicable)* und **Sichern** *(Save)*.
   Du siehst „4+“.
6. Bei **Inhaltsrechte** *(Content Rights)* fragt Apple nach fremden Inhalten. Die App enthält welche: Haltestellen, Preise und Kartendaten.
   Beantworte das erst, wenn [Schritt 4](#4-offene-fragen-klären) erledigt ist. Dann stimmt: Ja, fremde Inhalte, und ja, du hast die Rechte.
7. Tippe rechts oben auf **Sichern** *(Save)*.

### 6b. Datenschutz

**Noch nicht ausfüllen, solange das Konto fehlt:** Diese Antworten gelten nur für eine App ohne Live-Daten und ohne Konto. Mit Konto sind es andere, dein
Helfer schreibt sie dann hierher.

1. Tippe links auf **App-Datenschutz** *(App Privacy)*.
2. Tippe bei „Datenschutzrichtlinie“ *(Privacy Policy)* auf **Bearbeiten** *(Edit)*.
3. In das Feld für die Adresse kommt: `https://jecuro1.github.io/KLIMATICKET-APP/datenschutz/`
4. Tippe auf **Sichern** *(Save)*.
5. Tippe auf **Los geht’s** *(Get Started)*.
6. Wähl **Nein, wir erfassen keine Daten** *(No, we do not collect data from this app)* und tippe auf **Sichern** *(Save)*.
7. Tippe rechts oben auf **Veröffentlichen** *(Publish)* und im Fenster noch einmal darauf.
   Keine Sorge: Das veröffentlicht nur diese Antwort, nicht die App.

### 6c. Preis und Land

1. Tippe links auf **Preise und Verfügbarkeit** *(Pricing and Availability)*.
2. Tippe auf **Preis hinzufügen** *(Add Pricing)*.
3. Wähl als Land **Österreich**.
4. Wähl als Preis **0,00 €**.
5. Tippe auf **Weiter** *(Next)*, noch einmal auf **Weiter** und dann auf **Bestätigen** *(Confirm)*.
6. Weiter unten tippst du auf **Verfügbarkeit einrichten** *(Set Up Availability)*.
7. Wähl **Bestimmte Länder oder Regionen** *(Specific Countries or Regions)*.
8. Setz nur bei **Österreich** ein Häkchen.
9. Tippe auf **Weiter** *(Next)* und auf **Bestätigen** *(Confirm)*.
10. Weiter unten stehen „Mac“ und „Apple Vision Pro“. Nimm bei beiden das Häkchen bei **Diese App verfügbar machen** *(Make this app available)*
    weg. Dort hat die App noch niemand ausprobiert.
11. Tippe rechts oben auf **Sichern** *(Save)*.

### 6d. Texte

1. Tippe links unter „iOS-App“ auf die Zeile mit der Versionsnummer. Dort steht vielleicht „1.0 Übermittlung vorbereiten“ *(Prepare for
   Submission)*.
2. Kopier diese Texte der Reihe nach in die Felder.

**Werbetext** *(Promotional Text)*

<!-- store:promotional_text -->
```text
Erfass deine Fahrten und sieh, ab wann du gratis fährst: KlimaBilanz rechnet auf deinem iPhone – ohne Konto, ohne Werbung, ohne Tracking.
```

**Beschreibung** *(Description)*

<!-- store:description -->
```text
Hat sich dein Öffi-Jahresticket schon rentiert? KlimaBilanz rechnet aus, was deine Fahrten einzeln gekostet hätten, und zeigt dir auf einen Blick, wie viel von deinem KlimaTicket schon hereingespielt ist – und ab wann du gratis fährst. Alles auf deinem iPhone, ohne Konto, ohne Werbung, ohne Tracking.

DEINE BILANZ
• Übersicht: Amortisation in Prozent, voraussichtlicher Break-even, Kilometer und gespartes CO₂. Karten, Kennzahlen und Ziele ordnest du, wie du magst.
• Statistik: Ersparnis im Verlauf, Monate, Verkehrsmittel, Top-Strecken, Öffis im Vergleich zum Auto und ein Jahresbericht als PDF
• „Was wäre wenn?“: Rechne durch, welches Ticket sich für dich auszahlt – auch bevor du eines kaufst
• „Dein Jahr“: dein Rückblick zum Teilen
• Zeitbilanz und Verspätungs-Tagebuch: wie viel Zeit du in Bahn und Bus verbringst und wie pünktlich du warst

FAHRTEN ERFASSEN
• Rund 40.000 Haltestellen in ganz Österreich, auch ohne Internet
• Lieblingsfahrten, Hin & Retour, Zwischenhalte und Reisen mit mehreren Etappen
• Der normale Fahrpreis kommt automatisch: bei der Bahn aus den Preistabellen der ÖBB, in Städten aus den Tarifen der Verkehrsverbünde, sonst geschätzt nach Kilometern. Trägst du selbst einen Preis ein, bleibt er.
• Fahrt aufzeichnen: beim Einsteigen starten, beim Aussteigen beenden – danach schlägt dir die App die Fahrt mit den Haltestellen vor
• Auf Wunsch erkennt die App Fahrten auch im Hintergrund. Das ist aus, bis du es einschaltest, und ohne dein Okay wird nichts erfasst.

DEIN TICKET
• KlimaTicket Ö (Klassik, Jugend, Senior, Spezial, Familie), die regionalen Tickets aller Bundesländer und die Jahreskarte Wien
• Ticket-Karte mit Gültigkeit und Erinnerung, bevor dein Ticket abläuft. Die Karte ist kein Fahrschein.

IM ALLTAG
• Widgets für Home-Bildschirm, Sperrbildschirm und StandBy, dazu Schnellerfassung im Kontrollzentrum
• Siri und Kurzbefehle: „Wie viele Fahrten diesen Monat in KlimaBilanz?“
• Akzentfarben und App-Symbole zur Auswahl

DEINE DATEN
• Deine Fahrten und dein Standort bleiben auf deinem iPhone.
• Export als Tabelle, Kalenderdatei und PDF, dazu täglich eine Sicherung in der App „Dateien“ – so kommen deine Daten auch auf ein neues iPhone.

GUT ZU WISSEN
KlimaBilanz ist ein unabhängiges Projekt und keine offizielle App. Es besteht keine Verbindung zur Republik Österreich, zur One Mobility GmbH, zur One Mobility Ticketing GmbH, zur ÖBB oder zu den Verkehrsverbünden. „KlimaTicket“ und „ÖBB“ sind Marken der jeweiligen Inhaber:innen. Tickets kannst du in der App nicht kaufen. Alle Preise und Berechnungen ohne Gewähr – maßgeblich sind die offiziellen Tarife.
Woher die Daten kommen und unter welchen Lizenzen, steht in der App unter Einstellungen › Datenquellen.
```

**Schlüsselwörter** *(Keywords)*

<!-- store:keywords -->
```text
jahresticket,jahreskarte,pendler,fahrtenbuch,bahn,zug,bus,bim,co2,ersparnis,rechner,österreich,wien
```

**Support-URL** *(Support URL)*

```text
https://jecuro1.github.io/KLIMATICKET-APP/support/
```

**Marketing-URL** *(Marketing URL)* bleibt leer.

**Version**: die erste Zahl aus Schritt 5, zum Beispiel `1.5.0`.

**Copyright**: das Jahr und dein Name, zum Beispiel `2027 Vorname Nachname`. Das ©-Zeichen macht Apple selbst dazu.

3. Tippe rechts oben auf **Sichern** *(Save)*.

### 6e. Build, Angaben für die Prüfer:innen, Freigabe

Du bist noch auf derselben Seite. Wisch weiter nach unten.

1. Tippe bei **Build** auf das **+**.
2. Wähl den Eintrag mit der zweiten Zahl aus Schritt 5, zum Beispiel 1012. Tippe auf **Fertig** *(Done)*.
3. Weiter unten bei „Informationen zur App-Prüfung“ *(App Review Information)*: Nimm das Häkchen bei **Anmeldung erforderlich** *(Sign-in required)* weg.
4. Trag deinen Namen, deine Telefonnummer und deine E-Mail-Adresse ein. Die Nummer beginnt mit +43 statt mit 0. Das sieht nur Apple.
5. In das Feld **Hinweise** *(Notes)* kommt dieser Text. Er ist englisch, weil die Prüfer:innen meist kein Deutsch können:

<!-- store:review_notes -->
```text
KlimaBilanz is an independent app for people who own an Austrian "KlimaTicket", a yearly public transport pass. It values every trip the user logs at the regular single fare and shows how far the pass has paid off. It is not affiliated with ÖBB, One Mobility GmbH or any transport association. The app is in German only; labels are quoted below.

NO LOGIN
There is no account and no sign-in. On the first screen tap "Los geht's", or tap "Demo ansehen" > "Beispieljahr laden" to fill the app with a sample year. To remove it: Einstellungen > Daten > "Demo-Daten entfernen". Einstellungen (Settings) opens from the round button at the top right of the tab "Übersicht".

WHAT TO TRY
1. Tab "Übersicht": how far the pass has paid off, and the expected break-even day.
2. Tab "Fahrten", button "+": add a trip, for example "Wien Hbf" to "Salzburg Hbf". The fare comes from tables inside the app, so this works offline.
3. Tab "Statistik": savings, months, CO2 and a yearly report as PDF.
4. Tab "Ticket": validity and a reminder before the pass expires. The card is not a travel document and has no barcode.
5. Widgets, Control Center buttons and Siri: "Wie viele Fahrten diesen Monat in KlimaBilanz?"

NETWORK
The app only downloads public files that are the same for everyone (new ticket prices and fare tables, hosted on GitHub) and shows Apple Maps. Trips stay on the device unless the user exports or shares them. No ads, no analytics, no tracking, no third-party SDKs.

LOCATION
- While using the app: the nearest stop when adding a trip, worked out on the device, and "Fahrt aufzeichnen" (tab "Fahrten", record button at the top right). The user starts a recording when boarding; the background mode "location" keeps it running while the screen is locked, with the system's blue indicator, until the user stops it. Then the app suggests the trip with its stops. Coordinates are kept in memory only.
- Always, optional and off by default: "Hintergrund-Erkennung" (Einstellungen > "Fahrten erkennen") uses visits and significant location changes to suggest trips, which the user confirms or discards. The app asks for "Always" only when this is switched on, after a screen that explains it. Coarse points stay on the device for at most 36 hours.
- Outside Austria the app finds no stops; the sample year shows the results.

CALENDAR
Optional and off by default: "Kalender-Vorschläge" in Einstellungen suggests train trips for coming events. Titles and places are read on the device, and neither stored nor sent.

OTHER
Free, no in-app purchases. Data sources and licences: Einstellungen > "Datenquellen". Privacy policy, terms and imprint: Einstellungen > "Rechtliches".
```

6. Weiter unten bei „Veröffentlichung“ *(App Store Version Release)* wählst du **Diese Version manuell freigeben** *(Manually release this version)*.
   Dann passiert nach der Prüfung nichts, bis du selbst auf den Knopf tippst.
7. Tippe rechts oben auf **Sichern** *(Save)*.

## 7. Bilder hochladen

Die Bilder macht GitHub mit erfundenen Beispieldaten, von deinen Fahrten ist nichts zu sehen.

1. Öffne <https://github.com/Jecuro1/KLIMATICKET-APP/actions/workflows/store-check.yml>.
2. Tippe auf **Run workflow**. Ein kleines Fenster geht auf.
3. Ein Feld ist leer. Schreib dort `store` hinein. Alles andere bleibt, wie es ist.
4. Tippe auf den grünen Knopf **Run workflow**.
5. Warte eine halbe Stunde, manchmal länger.
   Du siehst „App-Store-Variante prüfen“ mit einem grünen Häkchen.
6. Tippe auf diese Zeile und wisch ganz nach unten zu „Artifacts“.
7. Tippe auf **app-store-bilder** und dann auf **Laden**.
8. Öffne die App **Dateien** und tippe auf die geladene Datei.
   Du siehst einen neuen Ordner. Darin liegen `iphone-6.9` und `iphone-6.3`.
9. Sieh dir jedes Bild an. Passt eines nicht, lass es weg.
10. Geh in App Store Connect wieder auf die Seite aus Schritt 6d und dort zu **App-Vorschauen und Bildschirmfotos** *(App Previews and
    Screenshots)*.
11. Wähl die Größe **6,9"** *(iPhone with Dynamic Island, large display)*. Tippe auf **Datei auswählen** *(Choose File)* und nimm die Bilder aus
    `iphone-6.9`.
12. Wähl die Größe **6,3"** *(iPhone with Dynamic Island, medium display)* und nimm die Bilder aus `iphone-6.3`. Diese Größe ist Pflicht.
13. Zieh die Bilder in die Reihenfolge ihrer Nummern. Die ersten drei sieht man schon in der Suche.
14. Tippe rechts oben auf **Sichern** *(Save)*.

## 8. Einreichen

**Das machst nur du.** Kein Programm und kein Helfer schickt die App für dich ab.

Geh vorher diese Liste durch:

- [ ] Schritt 4 ist erledigt: Preise, Haltestellen, Rechtstexte.
- [ ] Du hast die App-Store-Version in TestFlight ausprobiert, und nichts war kaputt.
- [ ] Impressum, Datenschutz und Support gehen im Browser auf und zeigen deine Angaben.
- [ ] Bei **Build** steht die Zahl aus Schritt 5.
- [ ] Bei der Veröffentlichung ist **manuell** gewählt.

Dann:

1. Tippe rechts oben auf **Zur Prüfung hinzufügen** *(Add for Review)*.
   Fehlt etwas, sagt Apple dir jetzt in Rot, was.
2. Tippe rechts unten auf **Entwürfe** *(Draft Submissions)*.
3. Tippe auf **Zur Prüfung einreichen** *(Submit for Review)*.
   Du siehst „Warten auf Prüfung“ *(Waiting for Review)*.

## 9. Warten und veröffentlichen

Apple schickt dir bei jeder Änderung eine E-Mail. Die meisten Apps sind nach ein bis zwei Tagen geprüft.

| Das steht da | Das heißt es | Was du tust |
|---|---|---|
| **Warten auf Prüfung** *(Waiting for Review)* | Deine App ist angekommen. | nichts |
| **Wird geprüft** *(In Review)* | Jemand bei Apple probiert sie aus. | nichts |
| **Abgelehnt** *(Rejected)* | Etwas passt nicht. Das kommt oft vor und ist nicht schlimm. | siehe unten |
| **Metadaten abgelehnt** *(Metadata Rejected)* | Nur ein Text oder Bild passt nicht. | siehe unten |
| **Warten auf Freigabe durch Entwickler** *(Pending Developer Release)* | Geschafft, Apple hat Ja gesagt. | veröffentlichen, wann du willst |
| **Bereit zum Vertrieb** *(Ready for Distribution)* | Die App ist im App Store. | freuen |

**Veröffentlichen:**

1. Öffne in App Store Connect die Seite aus Schritt 6d.
2. Tippe rechts oben auf **Diese Version freigeben** *(Release This Version)*.
3. Tippe auf **Bestätigen** *(Confirm)*.
   Es kann bis zu 24 Stunden dauern, bis alle die App finden.

Unter der App steht dann dein Name, so wie er in deinem Entwicklerkonto steht.

**Apple hat abgelehnt:**

1. Tippe in App Store Connect links auf **App-Prüfung** *(App Review)*.
2. Lies die Nachricht. Kopier sie und gib sie deinem Helfer.
3. Antworte erst, wenn ihr wisst, was zu tun ist. Sag die Wahrheit, auch wenn sie unangenehm ist.

**Du willst die App wieder weghaben:** links **Preise und Verfügbarkeit**, ganz unten **App aus dem Verkauf nehmen** *(Remove App From Sale)*. Wer sie
schon hat, behält sie.

## Wenn etwas nicht klappt

Ein Lauf auf GitHub ist rot oder grau? Tippe darauf und lies die rote Zeile.

| Das steht da | Was du tust |
|---|---|
| Der Lauf ist nach 15 Minuten grau, „cancelled“ | GitHub hatte keinen Mac frei. Starte ihn noch einmal. Klappt es dreimal nicht, wähl unten im kleinen Fenster `macos-26-intel`. |
| **Webseite** | Schritt 1 und 2 fehlen noch. |
| **Vereinbarung** | Öffne <https://developer.apple.com/account> und stimm oben zu. Dann noch einmal starten. |
| **App-Eintrag fehlt** | In App Store Connect wurde die App gelöscht. Sag deinem Helfer Bescheid. |
| **API-Schlüssel** | Der Schlüssel wurde gelöscht oder geändert. Mach einen neuen mit der Rolle „Admin“ und trag ihn wie beim ersten Mal ein. |
| **Build-Nummer** | Starte den ganzen Lauf neu, nicht nur den roten Teil. |
| **Version** | Diese Nummer gibt es im App Store schon. Schreib im kleinen Fenster bei „Version“ eine höhere, zum Beispiel `1.6.0`. |
| etwas anderes | Kopier die rote Zeile und gib sie deinem Helfer. |

**Das lass bitte so, auch wenn es überflüssig aussieht:** die Zertifikate und Profile „KlimaBilanz CI …“ in deinem Entwicklerkonto. Löschst du das
Zertifikat einer Version, die gerade geprüft wird, kann Apple sie ungültig machen.

**Schick nie** den Schlüssel (die Datei mit `.p8`), Passwörter oder Codes in einen Chat oder ein öffentliches Feld auf GitHub.

## Später: ein Update

1. Bau eine neue App-Store-Version wie in Schritt 5, mit einer höheren Nummer.
2. Tippe in App Store Connect links neben „iOS-App“ auf das **+** und trag diese Nummer ein.
3. Schreib in das Feld **Neue Funktionen in dieser Version** *(What’s New in This Version)*, was neu ist.
4. Wähl den neuen Build und reich ein wie in Schritt 8.

---

## Für Helfer:innen (Technik)

- **Plan und Stand der Arbeiten:** [APP_STORE_PLAN.md](APP_STORE_PLAN.md). Offen vor dem Einreichen: T9 (Daten mit Lizenz, `docs/DATA_SOURCES.md` §3).
- **Texte:** `docs/store/de-DE/*.txt` sind die Quelle. Nach einer Änderung `python3 scripts/store_metadata.py --guide`: prüft Apples Grenzen und schreibt
  die Texte in diese Anleitung. `scripts/test_store_metadata.py` prüft in CI, dass beides gleich ist und die Behauptungen zur App passen.
- **Webseite:** `site/`, gebaut und geprüft von `scripts/build_site.py`, online über `.github/workflows/pages.yml` (Quelle der Pages: „GitHub Actions“).
  Name, Ort und E-Mail-Adresse stehen nur in den Secrets `KONTAKT_NAME`, `KONTAKT_ORT` und `KONTAKT_EMAIL`; fehlt eines, wird nichts veröffentlicht.
  Eine eigene Domain trägt man als Repository-Variable `SITE_URL` ein (mit `/` am Ende), dann verlinkt die App sie.
- **Antworten zum App-Datenschutz (6b):** „Keine Daten“ stimmt, solange die App nur Dateien lädt, die für alle gleich sind. „Feedback senden“ zählt
  nicht dazu, weil es freiwillig, selten und mit sichtbarem Absender ist (<https://developer.apple.com/app-store/app-privacy-details/>, „Optional
  disclosure“). Mit Live-Daten oder Konten ändern sich diese Antworten, die Datenschutzerklärung und `NSPrivacyCollectedDataTypes`.
- **Bauen und hochladen:** `.github/workflows/appstore.yml`. Nur nachsehen:
  `gh api -X POST repos/Jecuro1/KLIMATICKET-APP/actions/workflows/appstore.yml/dispatches -f ref=main -f 'inputs[only_prepare]=true'`
- **Bilder für den App Store:**
  `gh api -X POST repos/Jecuro1/KLIMATICKET-APP/actions/workflows/store-check.yml/dispatches -f ref=main -f 'inputs[variant]=store' -f 'inputs[screens]=store'`,
  danach das Artefakt `app-store-bilder`. Welche Ansichten: `SCENES` in `scripts/store_screenshots.sh`. Apple verlangt Bilder für das mittlere iPhone mit
  Dynamic Island (1179 × 2556 oder 1206 × 2622); dazu kommen die für das große (1320 × 2868), sonst nimmt der App Store dort ältere Größen.
- **Ein Zertifikat räumen:** Apple erlaubt drei. Der Lauf nimmt selbst das am wenigsten gebrauchte zurück (`scripts/appstore_signing.py`). Von Hand nur unter
  developer.apple.com › Certificates, und nie das eines Builds in Prüfung.
- **Nie automatisch:** einreichen, veröffentlichen, externe Tester einladen, Preis und Länder ändern. `scripts/check_integration.py` achtet darauf, dass die
  Skripte das nicht können.
