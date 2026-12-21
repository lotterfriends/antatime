# AnTaTime

Arbeitszeiterfassung mit Stundenkonto – als Flutter-App für **Android**, **iPhone (iOS)**, den **Browser** und als **Desktop-App** für **Linux**, **Windows** und **macOS**.

## Funktionen

- **Start / Pause** der Arbeitszeit pro Tag – in der App und direkt im **Benachrichtigungsbereich** (Android & iOS) bzw. im **Infobereich (Tray)** der Desktop-Version
- **Widget auf dem Startbildschirm** (Android & iOS): zeigt die Arbeitszeit von heute (läuft live mit) und seit wann gearbeitet bzw. pausiert wird, mit **Start/Pause**-Knopf – auch bei geschlossener App und unabhängig davon, ob die Benachrichtigung eingeschaltet ist. Ein Tipp daneben öffnet die App. Unter iOS schaltet der Knopf ab iOS 17 direkt um, davor öffnet ein Tipp die App (siehe Plattform-Hinweise)
- **Kachel in den Schnelleinstellungen** (Android 7+): „Arbeitszeit“ startet oder pausiert mit einem Tipp, ist hervorgehoben, solange die Arbeitszeit läuft, und zeigt darunter, seit wann gearbeitet bzw. pausiert wird (ab Android 10). Auf dem Sperrbildschirm muss das Gerät erst entsperrt werden. Langes Drücken öffnet die App. Hinzufügen über den Stift in den Schnelleinstellungen
- Die **Benachrichtigung mit Start/Pause** (Android & iOS) erscheint, solange die Arbeitszeit läuft – sonst nur an Arbeitstagen (ohne Feiertage und Abwesenheiten) in einem einstellbaren Zeitraum (Standard 6:00–20:00 Uhr). Unter iOS wird sie nur ein- und ausgeblendet, solange die App läuft
- Die Zeit zwischen zwei Arbeitszeiten an einem Tag wird als **Pause** gewertet
- **Erinnerung zum Start** (Android & iOS): In den Einstellungen eine Uhrzeit wählen – an Arbeitstagen (ohne Feiertage und Abwesenheiten) kommt dann eine Benachrichtigung, falls die Zeiterfassung noch nicht gestartet wurde, mit „Starten“-Aktion. Die Einstellung gilt je Gerät und wird nicht synchronisiert
- **Erinnerung bei Erreichen der Tagesstunden** (Android, iOS & Desktop, standardmäßig an): Sobald an einem Arbeitstag (ohne Feiertage und Abwesenheiten) die Tagesstunden erreicht sind, kommt eine Benachrichtigung mit „Feierabend“-Aktion. Pausen verschieben die Erinnerung entsprechend. Die Einstellung gilt je Gerät und wird nicht synchronisiert
- **Erinnerung bei Erreichen der Wochenstunden** (Android, iOS & Desktop, standardmäßig aus): Sobald in der Woche (Montag bis Sonntag) das Soll der Woche gearbeitet ist, kommt eine Benachrichtigung mit „Feierabend“-Aktion. Feiertage und Abwesenheiten verringern das Soll; gezählt wird jede Arbeitszeit der Woche, auch am Wochenende. Werden Tages- und Wochenstunden zur selben Zeit erreicht, kommt eine gemeinsame Benachrichtigung
- **Arbeitsort** (Android & iOS, optional): In den Einstellungen den Arbeitsort mit Radius festlegen – über eine **Adresse**, mit „Aktuellen Standort übernehmen“ oder als Koordinaten von Hand. Die Adresse schlägt der Ortsdienst des Systems nach (Android: in der Regel Google, iOS: Apple) und wird dafür dorthin gesendet; eine Berechtigung braucht das nicht. Beim **Betreten** und beim **Verlassen** der Zone startet bzw. beendet die App die Zeiterfassung von selbst oder fragt per Benachrichtigung nach („Starten“ bzw. „Feierabend“, unter Android auch „Pause“) – je Richtung einzeln einstellbar, auch bei geschlossener App. Nach der Standortberechtigung fragt die App erst beim Einschalten und erklärt vorher, wofür sie gebraucht wird. Koordinaten und Radius bleiben auf dem Gerät (kein Sync, kein Export)
- **Arbeits-WLAN** (nur Android, optional – iOS meldet Apps weder das Verbinden noch das Trennen): dasselbe beim **Verbinden** mit einem bestimmten WLAN und beim **Trennen**. Das Trennen fällt bei geschlossener App erst nach einigen Minuten auf (siehe Plattform-Hinweise)
- **Tag, Woche und Monat auf der Startseite**: Ein Tipp auf das Stundenkonto blendet um den Start-Knopf drei farbige Fortschritts-Ringe ein und zeigt darunter je Zeitraum, wie viel gearbeitet ist und wie viel noch fehlt (Woche von Montag bis Sonntag, Kalendermonat); Gutschriften für Feiertage und Abwesenheiten stehen getrennt daneben und zählen wie gearbeitet. Ein Tipp auf die Zahl des Stundenkontos rechnet ein vorhandenes Guthaben als **Vorschau** in Ringe und Zeilen ein (und beim nächsten Tipp wieder heraus) – so sieht man, wie weit man mit den Überstunden käme; ohne Guthaben wackelt die Zahl nur
- **Stundenkonto** mit frei wählbarem Startwert (Standard 0) und Erfassungsbeginn
- **Wochenstunden** und **Tagesstunden** (beide änderbar, sie werden über die Anzahl der Arbeitstage abgeglichen)
- **Arbeitstage** frei wählbar (z. B. Mo–Fr)
- **Zeit-Widget** (Android „AnTaTime Zeit“, iOS „Arbeitszeit (nur Zeit)“): zeigt nur die Arbeitszeit von heute, groß und live mitlaufend – ohne Start/Pause-Knopf und ohne Zustand, damit nichts versehentlich umgeschaltet wird. Ein Tipp öffnet die App. Es zeigt immer dieselbe Zeit wie das Widget mit Knopf (Stillstand durch Pausenabzug, Neubeginn um Mitternacht). Unter iOS gibt es es ab iOS 16 auch für den Sperrbildschirm (rechteckig und als Zeile über der Uhr)
- **Projekt-Widget** (Android, „AnTaTime Projekte“): listet auf dem Startbildschirm alle nicht archivierten Projekte samt Standardprojekt – gegliedert, sortiert und gefärbt wie in der App –, jedes mit einem Knopf: Start in diesem Projekt bzw., läuft schon eine Arbeitszeit, Wechsel dorthin ohne Pause; am laufenden Projekt pausiert der Knopf. Auch bei geschlossener App. Ohne „Auf Projekte buchen“ bleibt es leer
- **Projekte (optional):** Unter Einstellungen den Schalter bei „Projekte“ einschalten und mit einem Tipp auf die Zeile („Projekte verwalten“) Projekte anlegen, umbenennen, löschen und am Griff per Drag and drop sortieren (Maus und Touch). Diese Reihenfolge gilt überall, wo Projekte zur Wahl stehen; neue Projekte kommen ans Ende, ohne eigene Sortierung stehen sie nach Namen. Gespeichert ist sie als eine Einstellung (Liste der Projekt-IDs), nicht als Feld je Projekt: Sortieren zwei Geräte gleichzeitig um, setzt sich eine Reihenfolge ganz durch (die neuere, bei gleichem Zeitpunkt immer dieselbe), sodass alle Geräte gleich sortieren; ältere App-Versionen übergehen sie, und Projekte, die dort fehlen (z. B. von einer älteren Version angelegt), stehen nach Namen am Ende. Auf der Startseite lässt sich dann vor jedem Start ein Projekt wählen; ohne Auswahl zählt die Arbeitszeit zum **Standardprojekt** (Name änderbar, Standard „Allgemein“). Im Auswahldialog hat jedes Projekt (auch das Standardprojekt) dann ein Play-Symbol („Starten in …“), das die Arbeitszeit gleich in diesem Projekt startet – wie der Start-Knopf, also mit Benachrichtigung, Widget usw.; ein Tipp auf die Zeile wählt nur aus. Nach einer Pause ist das zuletzt bebuchte Projekt des Tages vorausgewählt – auch beim Start aus Benachrichtigung, Infobereich, über den Arbeitsort und beim Programmstart; nach „Feierabend“ und am nächsten Tag ist es wieder das Standardprojekt. Mit „Standardprojekt je Wochentag“ (Projekte verwalten → Optionen) lässt sich für einzelne Wochentage ein Projekt festlegen, in dem ein Start ohne Auswahl beginnt (z. B. montags immer „Kunde A“); das gilt auch für nacherfasste Arbeitszeiten. Mit „Nach Pause im letzten Projekt weiter“ lässt sich das Weiterarbeiten ausschalten: Dann beginnt jeder Start ohne Auswahl im Standardprojekt bzw. im Projekt des Wochentags. Das Widget hält sich ebenfalls daran, erfährt aber nicht, ob auf einem anderen Gerät „Feierabend“ gewählt wurde. Läuft die Arbeitszeit, wechselt ein Tipp auf das Projekt ab sofort auf ein anderes (ohne Pause). Überschneiden sich beim Nacherfassen oder Bearbeiten Arbeitszeiten **desselben Projekts**, werden sie zu einem Block zusammengefasst – vom frühesten Beginn bis zum spätesten Ende (läuft eine davon noch, läuft der Block weiter), die Notizen werden zusammengeführt; eine Überschneidung mit einem anderen Projekt bleibt ein Fehler, direkt aneinandergrenzende Zeiten bleiben getrennt. Dasselbe gilt beim Sync für beendete Arbeitszeiten, die auf zwei Geräten im selben Projekt erfasst wurden. Das Projekt steht in der Tagesliste, lässt sich je Arbeitszeit nachträglich ändern und erscheint im CSV-Export als Stunden je Projekt. Lief eine Arbeitszeit auf das falsche Projekt, lässt sie sich beim Bearbeiten oder Nacherfassen mit „Aufteilen“ an einer oder mehreren Uhrzeiten teilen (auch über Mitternacht und bei laufender Zeit), jeder Abschnitt mit eigenem Projekt – z. B. 8:00–12:00 in „Kunde A“ ab 8:00 und „Intern“ ab 9:30. Gespeichert werden direkt aneinandergrenzende Arbeitszeiten ohne Pause dazwischen, wie beim Projektwechsel bei laufender Zeit; Sync, Export und ältere App-Versionen sehen einfach mehrere Arbeitszeiten. Die Notiz bleibt am ersten Abschnitt, damit sie in Export und Bericht nicht mehrfach steht. Mit „Projektfarben“ (Projekte verwalten → Optionen, standardmäßig aus) bekommt jedes Projekt automatisch eine Farbe: ein Farbpunkt vor dem Namen in Auswahl, Tagesliste, Editor und Projektliste, und im Zeitstrahl des Tages trägt die Arbeitszeit die Farbe ihres Projekts (die Legende nennt die Projekte des Tages; Überstunden bleiben orange). Vergeben wird jeweils die Farbe, die bisher die wenigsten Projekte haben; unter „Projekte verwalten“ lässt sie sich beim Anlegen und Bearbeiten ändern. Die sechs Farben passen zum Farbschema der App (gleiche Helligkeit und Sättigung wie das Türkis, hell und dunkel je eine Variante) und sparen Türkis, Orange und Rot aus, die schon eine Bedeutung haben; das Standardprojekt bleibt türkis. Die Farbe ist nie die einzige Kennzeichnung – der Name steht immer dabei. Gibt es außer dem Standardprojekt keine Projekte, werden keine Farben gezeigt. Gespeichert sind sie wie die Reihenfolge als Einstellung (Projekt-ID → Platz in der Palette), damit ältere App-Versionen sie nicht verlieren. Abgeschlossene Projekte lassen sich unter „Projekte verwalten“ **archivieren** (mit „Rückgängig“) und von dort jederzeit zurückholen: Archiviert stehen sie nirgends mehr zur Wahl (Auswahldialog, Editor, Standardprojekt je Wochentag) und ein Start ohne Auswahl bucht nicht mehr darauf, ihre Arbeitszeiten behalten aber Projekt, Namen und Farbe – auch in Export und Bericht; nur beim Bearbeiten einer schon darauf gebuchten Arbeitszeit steht das Projekt weiter in der Auswahl. Gespeichert ist das Archiv wie die Reihenfolge als Einstellung (Liste der Projekt-IDs); Geräte mit älterer App-Version bieten archivierte Projekte weiter an. Mit „Projektgruppen“ (Projekte verwalten → Optionen, standardmäßig aus) lassen sich Projekte in **Gruppen** zusammenfassen (z. B. je Kunde): im Reiter „Projekte“ eine Gruppe anlegen und ein Projekt am Griff hineinziehen – oder die Gruppe beim Bearbeiten des Projekts wählen. Projekte stehen dann überall unter ihrer Gruppe (in Auswahllisten ohne Überschriften als „Gruppe · Projekt“), am Griff sortiert man innerhalb der Gruppe oder zieht ein Projekt in eine andere, und mit Projektfarben trägt die Gruppe den Farbton und ihre Projekte drei Schattierungen davon. Eine Gruppe aufzulösen lässt ihre Projekte samt Arbeitszeiten unberührt. Ausgeschaltet wirken Gruppen nirgends, bleiben aber gespeichert. Der **Projektbericht als PDF** (Verlauf → Berichte-Knopf oben rechts, auch unter Einstellungen → Daten & Sicherung → „Bericht erstellen“) listet für einen Monat die Arbeitszeiten eines Projekts, einer Gruppe oder aller Projekte mit Notiz und Dauer, darunter die Summen je Projekt und je Gruppe; die Dauer ist wie im Monatsbericht um gesetzlich abgezogene Pause anteilig gekürzt, sodass beide Berichte zusammenpassen. „Projekte verwalten“ hat zwei Reiter: „Projekte“ (Standardprojekt, Projekte ohne Gruppe, je Gruppe ein Abschnitt, eingeklappt die archivierten; ein Tipp bearbeitet Name, Gruppe und Farbe, Archivieren und Löschen stehen im Menü der Zeile) und „Optionen“ (Projektfarben, Projektgruppen, Weiterarbeiten nach der Pause, Standardprojekt je Wochentag) – in den Einstellungen selbst bleiben nur der Schalter und der Weg dorthin. Projekte, ihre Reihenfolge, Farben, das Archiv, Gruppen, Buchungen und die Einstellung werden synchronisiert und exportiert. Ausgeschaltet verschwindet alles aus der Oberfläche, bleibt aber gespeichert – man kann jederzeit hin- und herschalten. Wird ein Projekt gelöscht, zählen seine Arbeitszeiten zum Standardprojekt. Beim Löschen eines Projekts und beim Ausschalten der Projekte fragt die App, ob der Projektname als Zeile „Projekt: Name“ in die Notiz der betroffenen Arbeitszeiten geschrieben werden soll. Geräte mit älterer App-Version zeigen Projekte nicht an; ändern sie eine Arbeitszeit (z. B. Pause), geht deren Projekt verloren
- **Abwesenheiten** (Krank, Urlaub, Andere Abwesenheit) für einzelne Tage oder Zeiträume – zählen an Arbeitstagen wie ein voll gearbeiteter Tag
- **Jahresansicht** der Abwesenheiten (Reiter „Abwesend“, umschaltbar zur Liste): alle Monate des Jahres mit eingetragenen Abwesenheiten. Abwesenheiten per Klick auf einen Tag oder durch Ziehen über mehrere Tage eintragen (auch über Monatsgrenzen, auf Touch-Geräten nach langem Drücken); ein Klick auf eine vorhandene Abwesenheit öffnet sie zum Bearbeiten. Die Legende zählt die Arbeitstage je Art; ein Klick darauf listet die Tage nach Monat gruppiert (aufeinanderfolgende Tage als Zeitraum) und kopiert sie bei Bedarf in die Zwischenablage
- **Schulferien und Schließzeiten** (z. B. der Kita): bei den Abwesenheiten als „Ferien / Schließzeit“ eintragen, optional mit Namen. Sie haben **keine Wirkung auf das Stundenkonto**, werden in der Jahresansicht aber farbig markiert (Tönung mit Streifen am unteren Rand des Tages) und dürfen sich mit Urlaub, anderen Abwesenheiten und untereinander überschneiden. Synchronisiert und exportiert werden sie mit; Geräte mit älterer App-Version zeigen sie nicht an
- **Schulferien nach Bundesland (optional):** Unter Einstellungen → Feiertage & Ferien → „Schulferien“ ein Bundesland wählen (unabhängig von dem der Feiertage, standardmäßig aus) – die Ferien erscheinen dann wie eingetragene Ferien in Kalender und Liste, ohne Wirkung aufs Stundenkonto. Schulferien lassen sich nicht berechnen; die Termine liegen als Tabelle in der App (`lib/school_holidays_data.dart`, Quelle: [OpenHolidays API](https://www.openholidaysapi.org)), die App ruft dafür nichts ab. Neue Schuljahre kommen mit einem App-Update: `python3 scripts/generate_school_holidays.py` erzeugt die Tabelle neu. Auf GitHub läuft das Skript einmal im Monat (`.github/workflows/school-holidays.yml`) und öffnet bei Änderungen einen Pull Request. Bewegliche Ferientage einzelner Schulen und Kita-Schließzeiten weiter von Hand eintragen
- **Urlaub vorschlagen:** Die Glühbirne oben bei den Abwesenheiten schlägt für das laufende oder das nächste Jahr vor, wohin die noch offenen Urlaubstage am besten passen: an Feiertage (Brückentage) und – abschaltbar – in Schulferien und Schließzeiten, deren Tage doppelt zählen. Bewertet wird, wie viele Tage am Stück je Urlaubstag frei werden: Das Lohnendste (z. B. ein einzelner Brückentag) steht für sich, was den Urlaub verlängert, folgt als eigener Vorschlag darunter; einstellbar sind der Urlaubsanspruch im Jahr (Standard 30, gilt je Gerät) und wie viele Urlaubstage ein Urlaub höchstens haben darf (5, 10 oder 15; schon eingetragener Urlaub direkt daneben zählt mit). Krankheit und andere Abwesenheiten gelten nicht als freie Tage. Schon eingetragene Abwesenheiten bleiben unberührt, Vergangenes bleibt außen vor; „Eintragen“ legt den Vorschlag als Urlaub an. Die Vorschläge folgen einer Faustregel, kein bewiesenes Optimum (`lib/vacation_planner.dart`)
- **Feiertage:** In den Einstellungen ein Bundesland wählen – die gesetzlichen Feiertage stehen dann automatisch in den Abwesenheiten (für jedes Jahr berechnet, auch rückwirkend) und zählen an Arbeitstagen wie ein voll gearbeiteter Tag. Nur landesweite Feiertage; regionale (z. B. Mariä Himmelfahrt in Teilen Bayerns) bei Bedarf als Abwesenheit eintragen
- **Heiligabend und Silvester:** gelten immer als halbe Feiertage (auch ohne Bundesland): Soll ist dort die Hälfte der Tagesstunden, Urlaub zählt an diesen Tagen als halber Tag. Schenkt der Arbeitgeber die zweite Tageshälfte, lassen sie sich unter Einstellungen → Feiertage & Ferien → „Heiligabend“ bzw. „Silvester“ → „Ganz“ als ganze freie Tage markieren (wie ein Feiertag, kein Urlaub nötig)
- **Nacherfassen** und **Bearbeiten/Löschen** von Arbeitszeiten (inkl. Prüfung auf Überschneidungen, über Mitternacht möglich)
- Verlauf pro Monat mit Tages- und Monatssaldo
- **Synchronisation** (optional) zwischen mehreren Geräten über einen eigenen [AnTaTime-Server](../antatime-server) – Ende-zu-Ende-verschlüsselt, Änderungen erscheinen sofort auf allen offenen Geräten (siehe unten). Nach Netzwerkwechseln oder Unterbrechungen verbindet sich die App selbst neu; im Browser hält nur ein Tab die Verbindung, die anderen übernehmen dessen Änderungen. Unter Android hält die App die Verbindung auch im Hintergrund, solange die Benachrichtigung sichtbar ist, und gleicht sonst etwa alle 15 Minuten ab – so zeigt die Benachrichtigung Start/Pause auf anderen Geräten, ohne dass die App geöffnet werden muss (Einstellungen → Synchronisation → „Im Hintergrund synchronisieren“, standardmäßig an; abschaltbar, um Akku zu sparen). Verlangt der Server eine Anmeldung, wird beim Einrichten zusätzlich der **Server-Schlüssel** des Betreibers eingetragen (später änderbar unter Einstellungen → Synchronisation → „Server-Schlüssel“; gilt je Gerät). Beim Einrichten prüft die App die Verbindung und meldet gleich, wenn der Schlüssel fehlt oder falsch ist oder der Server seine Höchstzahl an Nutzern erreicht hat
- **Hinweis auf Updates im Play Store** (nur Play-Store-Variante): Hat der Store eine neuere Version, weist die App darauf hin (Meldung, Punkt an „Einstellungen“ und Eintrag unter Einstellungen → Über AnTaTime) – „Aktualisieren“ startet das Update des Play Stores
- **Updates ohne Store** (Android-APK, Linux, Windows, macOS, iOS): Die App sucht gelegentlich in den GitHub-Releases nach einer neueren Version, weist darauf hin und installiert sie nach Bestätigung (Einstellungen → Über AnTaTime, siehe unten; unter macOS und iOS lädt nur der Browser das Paket)
- **Export / Import** aller Arbeitszeiten, Abwesenheiten und Einstellungen als JSON-Datei (Einstellungen → Daten & Sicherung). Der Import ersetzt alle vorhandenen Daten.
- **App zurücksetzen** (Einstellungen → Daten & Sicherung, rot markiert): löscht nach einer Sicherheitsabfrage alle Arbeitszeiten, Abwesenheiten und Einstellungen auf diesem Gerät – auch die, die nur für dieses Gerät gelten (Arbeitsort, Farbschema, Autostart …). Eine eingerichtete Synchronisation wird dabei auf diesem Gerät beendet, damit das Löschen nicht auf die anderen Geräte übergeht; auf Wunsch werden auch die Daten auf dem Server gelöscht. Ist der Server dafür nicht erreichbar, wird nichts gelöscht
- **CSV-Export** für einen frei wählbaren Zeitraum (Verlauf → Berichte-Knopf oben rechts → „Als CSV exportieren“, auch unter Einstellungen → Daten & Sicherung → „Bericht erstellen“): eine Zeile je Tag mit Beginn, Ende, Arbeitszeit, Pausen, Soll, Zuschlägen, Abwesenheit, Differenz und Notizen sowie eine Summenzeile. Semikolon als Trennzeichen, Stunden als Dezimalzahl mit Komma (z. B. 8,50) – öffnet sich direkt in Excel/LibreOffice. Die Differenz zählt wie im Stundenkonto nur ab dem Erfassungsbeginn bis heute
- **Einstellungen** als Übersicht mit Unterseiten: Jede Zeile zeigt den aktuellen Stand (z. B. „40 h · Mo–Fr“, „Sachsen · Schulferien“), ein Tipp öffnet die Seite. Gegliedert in **Für alle Geräte** (Arbeitszeit & Stundenkonto, Zuschläge, Arbeitszeitgesetz, Feiertage & Ferien, Projekte – werden synchronisiert), **Dieses Gerät** (Benachrichtigungen, Automatik mit automatischer Pause, Arbeitsort und Programmstart, Darstellung, Synchronisation – gelten nur hier) und **Daten & App** (Sicherung, Berichte, Zurücksetzen; Updates, Version, Lizenzen). Die **Suche** oben findet einzelne Einstellungen auch über Stichwörter (z. B. „csv“, „dark mode“, „wlan“). Ab 840 Pixel Breite (Tablet, Desktop, Browser) stehen Übersicht und Unterseite nebeneinander. Zusammengehörige Werte stehen in einem Dialog (z. B. Uhrzeit und Faktor des Abendzuschlags): Bei eingeschalteter Einstellung öffnet ein Tipp auf die Zeile die Details, der Schalter rechts schaltet nur ein und aus. Gibt es ein Update, steht ein Hinweis oben in der Übersicht
- **Ersteinrichtung:** Beim allerersten Start (noch keine Daten auf dem Gerät) fragt die App in drei kurzen Schritten nach Wochenstunden und Arbeitstagen, Bundesland (optional mit Schulferien) sowie Erfassungsbeginn und Startwert – oder verbindet gleich mit einem anderen Gerät (Synchronisation). Überspringen ist jederzeit möglich; bestehende Installationen sehen die Einrichtung nach einem Update nicht

### Berechnung des Stundenkontos

```
Stundenkonto = Startwert + Σ (gearbeitet + Zuschläge + Abwesenheits-Gutschrift − Soll) je Tag ab Erfassungsbeginn
```

- Soll an Arbeitstagen = Tagesstunden, an freien Tagen = 0 (Arbeit dort zählt komplett als Plus, mit dem Faktor unten)
- Arbeitstag ohne Eintrag → die Tagesstunden gehen ins Minus
- Arbeit an Feiertagen, im Urlaub, bei anderer Abwesenheit und an freien Tagen (keine Arbeitstage, z. B. am Wochenende) zählt komplett als Überstunden – mit einstellbarem **Faktor** (Standard 1, z. B. 1,5 oder 2 = jede Stunde zählt anderthalb- bzw. doppelt). Bei Krankheit an einem Arbeitstag gilt immer Faktor 1
- **Faktor für Arbeit am Abend** (optional): ab einer frei wählbaren Uhrzeit (z. B. 20:00) zählt jede Arbeitsstunde mit einstellbarem Faktor; über Mitternacht gilt er weiter. Treffen Abend- und Abwesenheits-Faktor zusammen, zählt standardmäßig nur der höhere; optional („Faktoren addieren“, erscheint, sobald beide Faktoren über 1 liegen) addieren sich die Zuschläge
- Gilt gerade ein Faktor (am Abwesenheits- oder freien Tag bzw. ab der Abend-Uhrzeit), zeigt ihn die Startseite an, z. B. „Faktor × 1,5 (ab 20:00 Uhr)“
- Beide Faktoren gelten nur für die Arbeitszeit – Pausen (Lücken zwischen Arbeitszeiten) zählen nie und bekommen keinen Zuschlag
- Beispiel: 8 h Soll, 9 h gearbeitet → +1 h; 7 h gearbeitet → −1 h
- **Heute** zählt erst nach Tagesende negativ, Überstunden von heute werden sofort angerechnet
- Änderungen an Tages-/Wochenstunden oder Arbeitstagen gelten rückwirkend für den gesamten Zeitraum

Die Daten werden lokal auf dem Gerät gespeichert (im Browser im `localStorage`, unter Linux in `~/.local/share/com.lotterfriends.antatime/`).

## Icons

App- und Statusleisten-Icons werden mit `python3 scripts/generate_icons.py` erzeugt (benötigt ImageMagick). Das Logo kombiniert die Material Design Icons „timer-outline“ und „wrench“ (Apache License 2.0, [pictogrammers.com](https://pictogrammers.com)) auf der Akzentfarbe `#00796B`.

## Entwicklung

Voraussetzung: [Flutter](https://docs.flutter.dev/get-started/install) (getestet mit 3.47.9).

```bash
flutter pub get
flutter run            # Gerät/Emulator wählen (Android: flutter run --flavor github)
flutter run -d chrome  # Browser
flutter run -d linux   # Desktop (bzw. -d windows / -d macos)
```

Für Linux-Desktop-Builds werden zusätzlich benötigt (Debian/Ubuntu):

```bash
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libayatana-appindicator3-dev
```

### Lokal im Browser starten

Mit installiertem Chrome/Chromium öffnet `flutter run -d chrome` die App direkt.
Ohne Chrome (z. B. nur Firefox) startet ein lokaler Webserver:

```bash
flutter run -d web-server --web-port 8080 --web-hostname localhost
```

Danach im Browser **http://localhost:8080** öffnen, sobald
„lib/main.dart is being served at …“ erscheint. Im Terminal lädt `r` die App
nach Codeänderungen neu, `R` startet sie neu, `q` beendet den Server
(anschließend im Browser die Seite neu laden).

Hinweise:
- Die Daten liegen im `localStorage` des Browsers, getrennt von der
  Android-/iOS-App (Übertragung per Export/Import oder Synchronisation).
- Die Benachrichtigung mit Start/Pause gibt es im Browser nicht.

## Pakete bauen

Die Skripte in `scripts/` werden sowohl lokal als auch von GitHub Actions verwendet. Ergebnisse landen in `dist/`.

| Skript | Ergebnis | Voraussetzung |
| --- | --- | --- |
| `scripts/test.sh` | Analyse + Tests | Flutter |
| `scripts/build_android.sh` | `dist/antatime-<version>.apk` (GitHub) und `dist/antatime-<version>-play.aab` (Play Store) | Flutter, Android SDK, JDK 17 |
| `scripts/build_web.sh` | `build/web`, `dist/antatime-web-<version>.zip` | Flutter |
| `scripts/build_ios.sh` | `dist/antatime-<version>-unsigned.ipa` | macOS, Xcode |
| `scripts/build_linux.sh` | `dist/antatime-<version>-linux-x64.tar.gz`, `dist/antatime_<version>_amd64.deb`, `dist/AnTaTime-<version>-x86_64.AppImage` | Linux, Pakete s. o., `dpkg-deb`; appimagetool wird bei Bedarf geladen |
| `scripts/build_windows.sh` | `dist/antatime-<version>-windows-x64.zip`, `dist/AnTaTime-<version>-windows-x64-setup.exe` | Windows (Git Bash), Visual Studio 2022 (C++), optional Inno Setup 6 |
| `scripts/build_macos.sh` | `dist/AnTaTime-<version>-macos.dmg`, `dist/AnTaTime-<version>-macos.zip` | macOS, Xcode |
| `scripts/build_all.sh` | alles, was auf dem System möglich ist | |

Optionen über Umgebungsvariablen:

- `FLUTTER=/pfad/zu/flutter` – anderes Flutter-Binary verwenden (ohne Angabe: `flutter` aus dem `PATH`, sonst das SDK aus `android/local.properties`)
- `SYNC_URL=antatime.de` – Sync-Server, der beim Einrichten der Synchronisation vorausgefüllt ist (in GitHub Actions aus der Repository-Variable `SYNC_URL`)
- `UPDATE_REPO=besitzer/name` – GitHub-Repository, in dessen Releases die App nach Updates sucht (Standard: `lotterfriends/antatime`, nur für Forks nötig)
- `UPDATE_URL=antatime.de` – Updates statt von GitHub von einem AnTaTime-Server holen (dessen `UPDATES_DIR`), z. B. bei einem privaten Repository
- `BASE_HREF=/antatime/` – Unterpfad für die Web-App (z. B. GitHub Pages)
- `SKIP_DEB=1`, `SKIP_APPIMAGE=1` – einzelne Linux-Pakete auslassen
- `IOS_SIGN=1` – signiertes IPA über `flutter build ipa` (Apple-Developer-Account in Xcode nötig)
- Android-Release-Signatur: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` (oder eigene `android/key.properties`). Ohne diese wird mit dem Debug-Key signiert.

**Zwei Android-Varianten** (Flavors in `android/app/build.gradle.kts`), `scripts/build_android.sh` baut beide:

| Variante | Anwendungs-ID | Ausgabe | Updates |
| --- | --- | --- | --- |
| `github` | `com.lotterfriends.antatime` | APK für die GitHub-Releases | lädt und installiert die App selbst (`REQUEST_INSTALL_PACKAGES`, `android/app/src/github`) |
| `play` | `de.antatime` | App Bundle (`.aab`) für die Play Console | nur über den Play Store; ohne die Berechtigung. Die App fragt den Store, ob es eine neuere Version gibt (In-App-Update-API, `android/app/src/play`, `lib/update/store_update.dart`), und führt zum Aktualisieren dorthin |

Nur eine Variante bauen: `ANDROID_VARIANTS=play scripts/build_android.sh`. Beide werden mit demselben Release-Key signiert; Texte, Grafiken und Erklärungen für den Store-Eintrag liegen unter `store/play/`. Wegen der Flavors braucht `flutter run`/`flutter build apk` unter Android immer `--flavor github` oder `--flavor play`.

Lokal signierte APKs bauen: Vorlage kopieren und ausfüllen – `signing.env` ist in `.gitignore` und wird nicht eingecheckt. `scripts/build_android.sh` lädt die Datei automatisch. Statt des base64-kodierten Keystores genügt dort der Pfad (`ANDROID_KEYSTORE_FILE`). Die Werte sind dieselben wie die Repository-Secrets; GitHub gibt Secrets aber nicht wieder heraus, also Keystore und Passwörter aus der eigenen Ablage nehmen. Passwörter mit Sonderzeichen in einfache Anführungszeichen setzen.

```bash
cp signing.env.example signing.env
scripts/build_android.sh   # -> dist/antatime-<version>.apk, mit dem Release-Key signiert
```

Keystore erzeugen und für das Secret kodieren:

Ohne Java geht es auch mit OpenSSL (PKCS12, Alias `antatime`, Key-Passwort = Keystore-Passwort):

```bash
openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 10950 -subj "/CN=AnTaTime"
openssl pkcs12 -export -inkey key.pem -in cert.pem -name antatime -out release.keystore
rm key.pem cert.pem
```

```bash
keytool -genkey -v -keystore release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias antatime
base64 -w0 release.jks   # Inhalt als Secret ANDROID_KEYSTORE_BASE64 hinterlegen
```

## GitHub Actions

`.github/workflows/build.yml` läuft bei Push auf `main`, Pull Requests, Tags `v*` und manuell:

1. **test** – `scripts/test.sh`
2. **android** – APK als Artefakt `android-apk`
3. **web** – Web-Build als Artefakt `web`
4. **ios** – unsigniertes IPA als Artefakt `ios-unsigned-ipa` (macOS-Runner). **Optional:** schlägt der Job fehl (z. B. weil GitHub keinen macOS-Runner bereitstellt), bleibt der Lauf grün und das Release wird ohne IPA erstellt. Mit der Repository-Variable `SKIP_IOS=true` wird iOS ganz übersprungen
5. **linux** – tar.gz, .deb und AppImage als Artefakt `linux`
6. **windows** – Installer und Zip als Artefakt `windows`
7. **macos** – DMG und Zip als Artefakt `macos` (unsigniert). Wie iOS **optional**; abschalten mit `SKIP_MACOS=true`
8. **release** – bei Tags `v*` ein GitHub-Release mit allen Paketen (Android, Web, Linux und Windows müssen erfolgreich sein)
9. **pages** (optional) – Web-App auf GitHub Pages: unter *Settings → Pages* die Quelle „GitHub Actions“ wählen und die Repository-Variable `DEPLOY_PAGES=true` setzen

Für signierte Android-Releases die vier `ANDROID_*`-Werte als Repository-Secrets anlegen. **Wichtig:** Ohne diese Secrets signiert jeder CI-Lauf mit einem neuen Debug-Key – eine bereits installierte App lässt sich dann nicht per Update überschreiben (nur deinstallieren und neu installieren, Daten vorher exportieren). Der `versionCode` wird lokal wie in CI aus der Zeit gesetzt (Sekunden seit 2025-01-01), sodass sich jede neu gebaute APK über die vorige installieren lässt – auch abwechselnd lokal und aus CI gebaut.

## Updates ohne Store

Android (als APK installiert), Linux, Windows und macOS holen neue Versionen direkt aus den **GitHub-Releases** dieses Repositorys – also genau die Pakete, die der `release`-Job bei einem Tag `v*` anhängt. Mehr als das Tag ist für ein Update nicht nötig.

Die App (`lib/update/`) fragt `https://api.github.com/repos/lotterfriends/antatime/releases/latest` ab – beim Start und danach höchstens alle 12 Stunden, abschaltbar unter Einstellungen → Über AnTaTime; dort lässt sich auch von Hand suchen. Entwürfe und Vorabversionen (Pre-Releases) nennt GitHub dort nicht, sie werden also nicht verteilt. Hat das Release ein Paket für diese Installation mit höherer Version, erscheinen ein Hinweis und ein Punkt an „Einstellungen“. Installiert wird erst nach Bestätigung; der Download wird mit der Größe und dem SHA-256 geprüft, die GitHub zu jedem Anhang nennt.

Voraussetzungen: Das Repository ist öffentlich (die Abfrage läuft ohne Anmeldung; GitHub erlaubt so 60 Abfragen pro Stunde und Internetanschluss), und die Anhänge heißen so, wie die Build-Skripte sie nennen. Ein Release ohne das passende Paket (z. B. wenn der macOS-Job ausfiel) wird für diese Plattform einfach nicht angeboten.

| Installation | Ablauf |
| --- | --- |
| Android | Die APK wird dem Paketinstaller des Systems übergeben, der noch einmal nachfragt. Beim ersten Mal muss AnTaTime das Installieren von Apps erlaubt werden. Android nimmt nur APKs an, die mit demselben Schlüssel signiert sind – also immer mit der Release-Signatur bauen (siehe oben) |
| AppImage | Die neue Datei ersetzt die alte (das Verzeichnis muss beschreibbar sein), danach startet die App neu |
| .deb | Installation über `pkexec apt-get install` – das System fragt nach dem Passwort –, danach Neustart |
| tar.gz | Das Programmverzeichnis wird durch das neue ersetzt (das übergeordnete Verzeichnis muss beschreibbar sein), danach Neustart |
| Windows, Installer | Erkannt an `unins000.exe` neben `antatime.exe`. Ein PowerShell-Helfer wartet, bis die App beendet ist, führt das Setup still aus (`/SILENT`, gleiche Art wie die vorhandene Installation; bei „für alle Benutzer“ fragt Windows nach) und startet die App wieder |
| Windows, Zip | Das Zip wird entpackt; der Helfer kopiert die Dateien nach dem Beenden der App über die alten (das Verzeichnis muss beschreibbar sein) und startet sie wieder |
| iOS | Die App kann sich nicht selbst ersetzen. „Herunterladen“ öffnet das unsignierte IPA im Browser; eingespielt wird es wie bei der ersten Installation (signiert, z. B. mit AltStore oder Sideloadly). Nur Release-Builds suchen nach Updates; ein eigener Update-Server (`UPDATE_URL`) kennt das IPA noch nicht |
| macOS | Die App läuft in der Sandbox und kann sich nicht selbst ersetzen. „Herunterladen“ öffnet das Disk-Image im Browser; danach AnTaTime beenden und die App in „Programme“ von Hand ersetzen. Da die App nicht notarisiert ist, gilt für die neue Version wieder der Hinweis zum ersten Start (siehe unten) |

Verglichen wird die Versionsnummer aus der `pubspec.yaml` (`1.6.0`), nicht die Build-Nummer: Ein Update wird erst angeboten, wenn die Version erhöht wurde. Die Quelle steht beim Build fest; ein in der App eingetragener eigener Sync-Server wird nicht nach Updates gefragt. Entwicklungs-Builds (`flutter run`, direkt aus `build/` gestartet) aktualisieren sich nicht. Die Web-App ist nicht angebunden.

**Eigener Server statt GitHub:** Mit `UPDATE_URL` fragt die App den [AnTaTime-Server](../antatime-server#app-updates), in dessen `UPDATES_DIR` die Pakete aus `dist/` liegen. So lässt sich der Ablauf auch lokal ausprobieren: Server mit `UPDATES_DIR=../antatime-app/dist` starten und die App mit `UPDATE_URL=http://localhost:8080 scripts/build_linux.sh` bauen (unverschlüsselt ist nur `localhost` erlaubt), dann die Version in der `pubspec.yaml` erhöhen und noch einmal bauen.

## Plattform-Hinweise

- **Android:** Eigene Benachrichtigung (nativ, `android/app/src/main/kotlin/…`): „Derzeit“ und „Heute“ laufen live mit, Start/Pause und Feierabend (■) als Symbol-Schaltflächen. In der Statusleiste steht bei laufender Zeit eine Uhr mit Pfeil, pausiert erscheint eine Stoppuhr mit Pause-Symbol. Auf Wunsch dreht sich der Pfeil (Einstellungen → Benachrichtigungen → „Animiertes Symbol“, nur dieses Gerät, Standard: aus) – dann zeichnet Android die Statusleiste ständig neu, was spürbar Leistung und Akku kostet. „Feierabend“ beendet die laufende Zeit und blendet die Benachrichtigung bis zum nächsten Start aus. Ab Android 13 fragt die App beim ersten Start nach der Benachrichtigungs-Berechtigung.
- **Android, Arbeitsort und Arbeits-WLAN** (`Presence.kt`, `lib/presence.dart`, `lib/widgets/presence_tiles.dart`): Ausgewertet wird nativ, damit es ohne laufende App funktioniert.
  - *Arbeitsort:* Geofence der Google-Play-Dienste (`play-services-location`, in beiden Varianten; ohne Play-Dienste nicht verfügbar). Android meldet nur „betreten“ und „verlassen“; die App fragt den Standort nicht laufend ab. Zonen unter etwa 100 m Radius erkennt Android oft nicht zuverlässig, und je nach Gerät kommt das Ereignis mit ein, zwei Minuten Verzögerung.
  - *Arbeits-WLAN:* Beim Verbinden weckt Android die App (`registerNetworkCallback` mit PendingIntent). Das **Trennen** meldet Android einer beendeten App nicht: Solange das Gerät im Arbeits-WLAN ist und die Zeit läuft, sieht die App deshalb etwa alle 5 Minuten nach (sonst alle 15) – die Arbeitszeit endet dann mit dem Zeitpunkt, zu dem es auffällt. Läuft die App (geöffnet oder Sync im Hintergrund aktiv), kommt das Trennen sofort an.
  - *Berechtigungen:* Für beides verlangt Android den genauen Standort „Immer zulassen“ (`ACCESS_FINE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`) – beim WLAN, weil Android dessen Namen sonst nicht nennt – sowie eingeschaltete Ortungsdienste. Gefragt wird erst beim Einschalten einer Reaktion (oder bei „Aktuellen Standort/Verbundenes WLAN übernehmen“, dann nur für die Nutzung der App), nach einem Dialog, der Zweck und Umgang mit den Daten erklärt. Wird die Berechtigung später entzogen oder der Standort ausgeschaltet, steht in den Einstellungen ein Hinweis.
  - *Verhalten:* Nach dem Einschalten gilt der momentane Ort als Ausgangslage (kein sofortiger Start am Arbeitsplatz). „Automatisch beenden“ entspricht „Feierabend“; wer zurückkommt, startet wieder. Jede automatische Aktion wird per Benachrichtigung angezeigt. Nach Neustart des Geräts und App-Update richtet die App Zone und WLAN-Beobachtung neu ein.
- **iOS, Arbeitsort** (`WorkPlace` in `ios/Runner/AppDelegate.swift`, `lib/presence_events.dart`): iOS überwacht die Zone selbst (Region Monitoring) und weckt die App beim Betreten und Verlassen – auch wenn sie beendet ist. Läuft die Oberfläche, bekommt sie das Ereignis direkt; sonst startet eine eigene Engine ohne Oberfläche (`presenceBackground` in `lib/main.dart`). Nötig ist der genaue Standort mit „Immer“; gefragt wird wie unter Android erst beim Einschalten, nach der Erklärung. iOS meldet die Ereignisse meist erst nach etwa 20 Sekunden bis einigen Minuten und nur bei ausreichend großer Zone (etwa ab 100–200 m). Wird die App im App-Umschalter weggewischt, meldet iOS weiterhin; nach einem Neustart des Geräts erst, nachdem es einmal entsperrt wurde.
- **Widget auf dem Startbildschirm, Android** (`TrackingWidget.kt`): liest den Zustand nativ wie die Benachrichtigung und schaltet über denselben Weg um (`NotificationActionReceiver`), also ohne laufende App. „Heute“ ist eine Live-Uhr (Chronometer); neu gezeichnet wird bei jeder Änderung, um Mitternacht und wenn ein Stillstand durch Pausenabzug endet.
- **Zeit-Widget, Android** (`TimeWidget.kt`): dasselbe wie das Widget ohne Knopf und Zustand. Gezeichnet und getaktet wird gemeinsam mit `TrackingWidget` in `TrackingWidget.refresh`, sodass beide dieselbe Zeit zeigen und der Tick um Mitternacht auch für das Zeit-Widget allein läuft. Unter iOS ist es ein zweites Widget derselben Erweiterung (`TimeOnlyWidget`, eigene Art `AnTaTimeTime`) mit derselben Zeitleiste.
- **Projekt-Widget, Android** (`ProjectsWidget.kt`): eine Liste (`RemoteViewsService`), deren Zeilen `TrackingStore.projectRows` nativ aus den gespeicherten Projekten und Einstellungen liest (Reihenfolge, Archiv, Gruppen, Farben wie `AppData.projectSections` in Dart). Die Knöpfe gehen über `NotificationActionReceiver` (`ACTION_PROJECT` → `TrackingStore.startProject`, wie Start mit Projektwahl bzw. `AppState.switchProject`: unter einer Minute Laufzeit wird umgebucht statt geteilt). Neu gezeichnet wird bei jeder Änderung des Zustands und, wenn die App Projekte ändert, über `refreshProjects`.
- **Kachel in den Schnelleinstellungen, Android** (`TrackingTile.kt`): ein `TileService`, der wie das Widget nativ liest und über `NotificationActionReceiver` umschaltet. Android fragt den Stand beim Aufziehen der Schnelleinstellungen ab; Änderungen, während sie offen sind, meldet `TrackingNotification.refresh` über `requestListeningState`. Verweigert Android aus dem Hintergrund den Start des Sync-Dienstes (`SyncKeepAliveService`), gleicht stattdessen einmal `BackgroundSync.syncSoon` per WorkManager ab.
- **Widget auf dem Startbildschirm, iOS** (`ios/AnTaTimeWidget`, `ios/Runner/HomeWidgetChannel.swift`, `lib/home_widget.dart`): eine WidgetKit-Erweiterung. Die App schreibt nach jeder Änderung den Stand in die **App Group** `group.com.lotterfriends.antatime`, das Widget rechnet daraus live weiter und beginnt um Mitternacht neu. Der Knopf (ab iOS 17, `ToggleTrackingIntent`) läuft im Prozess der App: Ist die Oberfläche offen, schaltet sie um, sonst eine Engine ohne Oberfläche (`widgetBackground` in `lib/main.dart`) – wie die Aktionen der Benachrichtigung ohne Sync, der folgt beim nächsten Öffnen. Zum Signieren braucht die App Group in beiden Targets (Runner und AnTaTimeWidgetExtension) das Recht „App Groups“ im Apple-Developer-Konto; bei Sideloading-Werkzeugen, die die Gruppen-ID umschreiben, bleibt das Widget ohne Stand („App einmal öffnen“).
- **iOS, nicht möglich:** Arbeits-WLAN (keine Meldung über Verbinden/Trennen), Sync im Hintergrund (keine dauerhafte Verbindung, daher aktualisiert sich die Benachrichtigung nur bei laufender App) und das animierte Symbol bzw. die Live-Uhr in der Benachrichtigung.
- **iOS:** Start/Pause über die Aktion der Benachrichtigung (lange drücken bzw. aufziehen). Eine Live-Uhr in der Benachrichtigung ist auf iOS nicht möglich. Für die Installation auf einem iPhone muss das IPA signiert werden.
- **Web:** Kein Benachrichtigungsbereich, die Steuerung erfolgt in der App.
- **Desktop (Linux, Windows, macOS):** Steuerung über ein Symbol im **Infobereich** (Tray, `lib/tray_service.dart`), ohne Animationen: laufend Uhr mit Pfeil (grün), pausiert Stoppuhr mit Pause (grau; macOS: Symbol passend zur Menüleiste). Das Menü zeigt „Derzeit“ bzw. „Pause“ und „Heute … von …“ (minutengenau) und bietet Start/Pause, Feierabend, Öffnen und Beenden. Unter Windows öffnet ein Linksklick das Fenster, ein Rechtsklick das Menü. Solange das Symbol aktiv ist, schließt das Fenster nur in den Infobereich; beendet wird über „Beenden“. Abschaltbar unter Einstellungen → Darstellung → „Symbol im Infobereich“ (dann beendet das Schließen die App).
- **Autostart (Desktop):** Einstellungen → Automatik → „Mit dem System starten“ (`lib/desktop/autostart_io.dart`). Linux legt `~/.config/autostart/com.lotterfriends.antatime.desktop` an (beim AppImage mit Pfad zur AppImage-Datei), Windows einen Eintrag unter `HKCU\…\CurrentVersion\Run`, macOS (ab 13) ein Anmeldeobjekt. Beim Autostart startet die App nur im Infobereich (ohne Tray-Symbol mit Fenster) und fragt per Benachrichtigung „Zeiterfassung starten?“ – „Jetzt starten“ startet die Arbeitszeit direkt, ein Klick auf die Benachrichtigung öffnet das Fenster (`lib/desktop/start_prompt.dart`). macOS kann Anmeldeobjekten keine Argumente mitgeben; dort gilt ein Start in den ersten 5 Minuten nach dem Hochfahren als Autostart.
- **Zeiterfassung beim Start beginnen (Desktop, standardmäßig aus):** Einstellungen → Automatik. Beim Öffnen der App startet die Arbeitszeit automatisch an Arbeitstagen (nicht an Feiertagen, bei Abwesenheit und nach Feierabend), mit „Immer beginnen“ bei jedem Start. Mit „Nur bis“ lässt sich eine Uhrzeit festlegen, nach der an Arbeitstagen nicht mehr automatisch gestartet wird; „Immer beginnen“ gilt unabhängig davon. Beim Einschalten von „Mit dem System starten“ fragt die App, ob die Zeiterfassung dann auch gleich beginnen soll; die Startfrage per Benachrichtigung entfällt in dem Fall. Gilt je Gerät und wird nicht synchronisiert (`lib/auto_track.dart`).
- **Einfarbige Tray-Symbole (Linux, Windows):** Einstellungen → Darstellung → „Darstellung des Symbols“: farbig (Standard), einfarbig hell für dunkle oder einfarbig dunkel für helle Leisten. Gilt je Gerät (`lib/tray_icon_style.dart`).
  - Linux nutzt AppIndicator (KDE, Xfce, Cinnamon, MATE, Ubuntu). Unter GNOME ohne Ubuntu-Anpassungen ist dafür die Erweiterung „AppIndicator and KStatusNotifierItem Support“ nötig. Ein erneuter Start der App holt das versteckte Fenster immer zurück.
  Installation:
  - **Linux:** `sudo apt install ./antatime_<version>_amd64.deb` (Debian/Ubuntu/Mint), oder auf jeder Distribution das AppImage ausführbar machen und starten (`chmod +x AnTaTime-*.AppImage`), oder das tar.gz entpacken und `antatime/antatime` starten.
  - **Windows:** `AnTaTime-<version>-windows-x64-setup.exe` ausführen (ohne Administratorrechte möglich) oder das Zip entpacken und `antatime.exe` starten. Da der Installer nicht signiert ist, warnt SmartScreen beim ersten Start („Weitere Informationen → Trotzdem ausführen“).
  - **macOS:** DMG öffnen und AnTaTime in „Programme“ ziehen. Die App ist nicht notarisiert: beim ersten Start Rechtsklick → „Öffnen“ oder `xattr -dr com.apple.quarantine /Applications/AnTaTime.app`.
