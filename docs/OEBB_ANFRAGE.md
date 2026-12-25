# Anfrage an die ÖBB (Entwurf, noch nicht abgeschickt)

Mit diesem Text kannst du die ÖBB um Erlaubnis fragen. **Abschicken kannst nur du, und nur wenn du das willst.** Niemand sonst schickt ihn
für dich ab, auch keine Automatik.

## Zuerst lesen (2 Minuten)

**Worum geht es?**

- **Live-Daten:** Fahrplan, Verspätungen und das Zug-Radar holt die App von Servern der ÖBB, die nicht für fremde Apps freigegeben sind.
  Eine Erlaubnis dafür gibt es nicht. Deshalb sind diese Funktionen in der Version für den App Store ausgebaut. Mit einer schriftlichen
  Erlaubnis könnten sie dort zurückkommen: Apple will sie sehen, wenn die App fremde Dienste benutzt.
- **Fahrpreise:** In der App steckt eine Tabelle mit Normalpreisen, gebaut aus den Preislisten auf oebb.at. Sie ist **auch in der Version
  für den App Store**. Bei den Preislisten steht keine Erlaubnis dafür, und die allgemeinen Regeln von oebb.at verlangen für so etwas eine
  schriftliche Genehmigung.

**Das solltest du vorher wissen:**

- Mit der Anfrage erfährt die ÖBB, dass es die App gibt und dass sie die Server heute schon benutzt. Die Antwort kann auch „Nein“ sein,
  oder „Bitte sofort aufhören“. Dann musst du die Live-Daten in allen Versionen abschalten. Das geht zentral, ohne dass jemand die App
  aktualisieren muss.
- Der Brief sagt ehrlich, was die App heute macht. Lass das so stehen.
- Lass den Text am besten vorher von jemandem lesen, der sich mit Recht auskennt.

## So schickst du ihn ab

1. Öffne <https://www.oebb.at/de/kooperationen/online-kooperationen/anfrage-onlinekooperation>.
2. Du siehst ein Formular der ÖBB. Welche Felder es hat, konnte ich von hier aus nicht sehen; es kann also etwas anders aussehen als unten.
3. Trag deinen Namen und deine E-Mail-Adresse ein. Nimm dieselbe Adresse wie auf der Webseite der App.
4. Fragt das Formular nach einer Firma, schreib: „keine, Privatperson“.
5. Kopier den Brief unten in das Feld für die Nachricht. Ist das Feld zu klein, nimm die Kurzfassung.
6. Ersetz alles in eckigen Klammern, zum Beispiel `[Dein Name]`.
7. Lies alles noch einmal durch.
8. Schick das Formular ab.

Danach heißt es warten. Kommt nach drei Wochen nichts, darfst du freundlich nachfragen. Kommt eine Antwort, heb sie auf: Eine Erlaubnis
hängst du später in App Store Connect bei der Prüfung an.

## Der Brief

> **Betreff: Bitte um Genehmigung – Fahrplan, Echtzeit und Preise der ÖBB in der kostenlosen iPhone-App „KlimaBilanz“**
>
> Sehr geehrte Damen und Herren,
>
> ich entwickle als Privatperson die iPhone-App „KlimaBilanz“. Sie ist für Menschen mit einem KlimaTicket oder einer anderen Jahreskarte:
> Man trägt seine Fahrten ein, und die App rechnet aus, ob sich das Ticket schon gelohnt hat. Sie ist kostenlos, ohne Werbung und ohne
> Einnahmen.
>
> Ich bitte Sie um eine schriftliche Genehmigung oder um einen offiziellen Zugang für zwei Dinge.
>
> **1. Fahrplan, Echtzeit und Preise**
>
> Ich möchte Haltestellen, Verbindungen, Abfahrten, Verspätungen, Störungen, die Position von Zügen und den Preis einer Verbindung anzeigen.
> Buchen soll man weiterhin ausschließlich bei Ihnen: Die App verlinkt dafür in den ÖBB-Ticketshop. Am ehesten passt vermutlich Ihr
> „Webservice Ticketshop“ als Teilintegration, ergänzt um Echtzeitdaten.
>
> Zum heutigen Stand sage ich offen: Die Testversion der App fragt bereits Schnittstellen der ÖBB ab, die nicht für fremde Apps freigegeben
> sind. Es sind die Fahrplanauskunft (fahrplan.oebb.at), dort mit der Kennung Ihrer Webanwendung, und die anonyme Preisauskunft des
> Ticketshops (shop.oebbtickets.at). Eine Genehmigung dafür habe ich nicht. Verwendet wird die Testversion von mir und
> [Anzahl, zum Beispiel „fünf“] weiteren Personen. In der Version für den App Store sind diese Abfragen nicht enthalten, und dabei bleibt es,
> solange Sie nicht zustimmen.
>
> So geht die App mit den Abfragen um:
>
> - Sie fragt erst, nachdem man das in der App ausdrücklich erlaubt hat. Danach fragt sie, wenn man sucht oder eine Ansicht mit Live-Daten
>   offen ist, und beim Öffnen für die Widgets (höchstens alle 15 Minuten). Im Hintergrund fragt sie nur für eine Fahrt, die man gerade
>   verfolgt, oder einmal für eine Fahrt, die das iPhone erkannt hat.
> - Die Abfragen kommen direkt vom iPhone der jeweiligen Person. Ich betreibe keinen Server, der Daten der ÖBB sammelt, speichert oder
>   weitergibt.
> - Die Menge ist je Gerät begrenzt: höchstens 40 Abfragen pro Minute an die Fahrplanauskunft, davon höchstens 24 für die Karte mit den
>   Zügen, und höchstens 12 pro Minute an den Ticketshop.
> - Die App nennt sich in jeder Abfrage „KlimaBilanz“. Eine eigene Kennung und strengere Grenzen von Ihnen baue ich gerne ein.
> - Ich kann die Abfragen zentral abschalten. Jedes Gerät übernimmt das beim Öffnen der App, spätestens zwölf Stunden später.
>
> **2. Relationspreise**
>
> Damit die App auch ohne Internet rechnen kann, enthält sie eine Tabelle mit Normalpreisen. Ich habe sie aus den Relationspreisen erstellt,
> die Sie auf oebb.at veröffentlichen, und nenne die ÖBB-Personenverkehr AG in der App als Quelle. Eine Genehmigung habe ich auch dafür
> nicht. Die Tabelle ist auch in der Version für den App Store vorgesehen. Darf ich sie so verwenden, und welche Bedingungen gelten dafür?
>
> **Name und Marken**
>
> Die App heißt „KlimaBilanz“, verwendet keine Logos der ÖBB und sagt an mehreren Stellen, dass sie keine offizielle App ist. „ÖBB“ und
> „KlimaTicket“ kommen nur vor, um zu beschreiben, wofür sie da ist.
>
> **Meine Fragen**
>
> 1. Genehmigen Sie die beiden Verwendungen, und unter welchen Bedingungen (Menge, Quellenangabe, Kosten)?
> 2. Gibt es einen offiziellen Zugang mit eigener Kennung, auch für ein privates, kostenloses Projekt?
> 3. Wer ist dafür bei Ihnen zuständig?
>
> Möchten Sie nicht, dass die App Ihre Dienste oder die Preistabelle verwendet, sagen Sie es mir bitte. Dann schalte ich die Abfragen ab und
> nehme die Tabelle heraus.
>
> Gerne zeige ich Ihnen die App oder schicke Ihnen eine Testversion.
>
> Mit freundlichen Grüßen
>
> [Dein Name]
> [Dein Ort]
> [Deine E-Mail-Adresse]
> <https://jecuro1.github.io/KLIMATICKET-APP/>

## Kurzfassung für ein kleines Textfeld

> Ich entwickle als Privatperson die kostenlose iPhone-App „KlimaBilanz“ (rechnet aus, ob sich ein KlimaTicket gelohnt hat; keine Werbung,
> keine Einnahmen). Ich bitte um eine schriftliche Genehmigung oder einen offiziellen Zugang, um 1. Fahrplan, Echtzeit und Preise anzuzeigen
> (Buchung nur im ÖBB-Ticketshop) und 2. die auf oebb.at veröffentlichten Relationspreise in der App zu verwenden. Die Testversion fragt
> derzeit ohne Genehmigung fahrplan.oebb.at und shop.oebbtickets.at ab, direkt vom Gerät und in begrenzter Menge; in der Version für den App
> Store ist das nicht enthalten. Die Preistabelle ist auch dort vorgesehen. Bitte sagen Sie mir, wer zuständig ist und welche Bedingungen
> gelten. [Dein Name, deine E-Mail-Adresse]

## Prüf das, bevor du etwas abschickst

Diese Sätze sind Zusagen oder Tatsachen. Sie müssen an dem Tag stimmen, an dem du den Brief abschickst:

- [ ] „kostenlos, ohne Werbung und ohne Einnahmen“
- [ ] die Zahl der Testpersonen. Wichtig: Fertige Testversionen stehen auch öffentlich auf GitHub. Weißt du nicht, wer sie geladen hat,
      schreib „von mir, Bekannten und möglicherweise weiteren Personen, die sie auf GitHub gefunden haben“.
- [ ] „In der Version für den App Store sind diese Abfragen nicht enthalten, und dabei bleibt es, solange Sie nicht zustimmen.“
- [ ] „Ich betreibe keinen Server, der Daten der ÖBB sammelt, speichert oder weitergibt.“ Gibt es das Konto mit Cloud-Sicherung schon, frag
      vorher deinen Helfer: Bei einer Fahrt kann ein Preis oder eine Verspätung stehen, die von der ÖBB kam. Dann braucht der Satz einen Zusatz.
- [ ] „Dann schalte ich die Abfragen ab und nehme die Tabelle heraus.“ Lass den Satz nur stehen, wenn du es auch so machen würdest.
      Ohne die Tabelle schätzt die App den Preis nach Kilometern.

## Und die Verkehrsverbünde?

Preise der Verkehrsverbünde fragt die Testversion bei der Verkehrsauskunft Österreich (VAO) ab, auch ohne Erlaubnis. Dort gibt es Verträge
für Apps. Der kostenlose Vertrag „Start“ passt nicht: Er erlaubt 100 Abfragen am Tag und gilt nur für dich persönlich. Fragen dazu gehen an
<start@verkehrsauskunft.at>. Mach das erst, wenn die ÖBB geantwortet hat; ohne die ÖBB bringt es wenig.

---

Technik für Helfer:innen: Endpunkte und Kennungen stehen in `data/live_config.json`, die Grenzen in
`Packages/KlimaCore/Sources/KlimaCore/Live/Transport/RequestThrottle.swift` und `…/Live/Radar/RadarScheduler.swift`, der zentrale Ausschalter
ist `killSwitch` in `data/live_config.json` (die App lädt die Datei höchstens alle 12 Stunden). Ändert sich dort etwas, stimmt der Brief
nicht mehr. Der Wortlaut der ÖBB-Bedingungen und der Stand der Recherche: docs/APP_STORE_PLAN.md.
