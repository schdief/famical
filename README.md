# Famical

Deutscher Familienkalender als installierbare PWA für den Flur-iPad-Bildschirm. GitHub Pages: <https://schdief.github.io/famical/>.

## Lokal entwickeln

```sh
npm ci
npm run dev
npm test
npm run build
npm run verify:bundle
npm run test:e2e
```

Die UI ist auf Safari 15 (iPadOS 15) ausgelegt. `npm run icons` erzeugt die PNG-App-Icons; `npm run test:e2e` nutzt Playwright/Chromium.

## Apple-Kalenderdaten

Ohne Quelle läuft die App mit dynamischen Familiendemo-Terminen. iCloud-ICS-, JSON- und Erinnerungsquellen können in **Einstellungen** im Browser konfiguriert werden. Quellen akzeptieren `url`, `type` (`ics`, `json` oder `reminders`) und Standardpersonen (`people`, z. B. `["adrian"]`). Ereignistitel, Kategorien und Notizen werden zusätzlich auf Familiennamen/Aliase geprüft.

Für den stündlich aktualisierten verschlüsselten Feed lege in den Repository-Secrets `FAMICAL_SOURCES_JSON` und `FAMICAL_PASSPHRASE` an. Beispiel:

```json
{
  "members": [
    { "id": "all", "name": "Alle", "color": "#4a8d87", "aliases": ["familie"] },
    { "id": "adrian", "name": "Adrian", "color": "#e38b61", "aliases": ["adri"] }
  ],
  "sources": [
    { "name": "Familie", "type": "ics", "url": "webcal://pXX-caldav.icloud.com/published/...", "people": ["all"] },
    { "name": "Erinnerungen", "type": "json", "url": "https://example.invalid/reminders.json", "people": ["papa"] }
  ]
}
```

`scripts/sync-apple.mjs` supports public ICS URLs and iCloud CalDAV (`type: "caldav"`, with `username` and Apple app-specific `password` in the GitHub secret), plus JSON feeds. It normalizes calendar entries and writes only AES-256-GCM ciphertext to `public/data/feed.enc.json`. The passphrase is entered locally on the iPad and never deployed. Without both secrets, the build removes any stale encrypted feed and deploys a clean demo-mode metadata file.

The GitHub Actions workflow deploys on pushes to `main`, manual dispatch, and hourly. The optional GitHub PAT in Settings can dispatch the workflow; grant it only `actions: write` for this repository. For direct live ICS/Reminders integration, deploy `infra/worker` using the German setup guide there. Keep calendar URLs, Apple credentials, Worker tokens and passphrases private.

## Native iPad-/iPhone-App installieren

Die native SwiftUI-App unterstützt iOS/iPadOS 15 und neuer. GitHub Actions erstellt ein unsigniertes IPA; die aktuelle Version findest du unter [GitHub Releases](https://github.com/schdief/famical/releases). Die AltStore-/SideStore-Quelle lautet <https://schdief.github.io/famical/altstore-source.json>.

### Installation auf iPad / iPhone (From Scratch)

Für diesen Ablauf brauchst du einen Mac nur für die erstmalige SideStore-Einrichtung. Ein kostenpflichtiger Apple Developer Account ist nicht erforderlich.

1. **Voraussetzungen:** Mac, USB-Kabel, kostenloser Apple-Account und iPhone/iPad mit iOS/iPadOS 15 oder neuer. Bei aktiver Kindersicherung/Bildschirmzeit kann es nötig sein, diese für die Einrichtung vorübergehend zu deaktivieren.
2. **LocalDevVPN installieren:** Installiere **LocalDevVPN** aus dem App Store auf dem Gerät und erlaube das lokale VPN-Profil, wenn iOS danach fragt.
3. **SideStore mit `iloader` installieren:** Lade `iloader` von [sidestore.io](https://sidestore.io/) auf den Mac und starte es. Verbinde das iPhone/iPad per USB, entsperre es und bestätige **Diesem Computer vertrauen**. Folge in `iloader` den Schritten zum Installieren von SideStore und zum Erzeugen/Übertragen der Pairing-Datei.
4. **Entwicklerprofil vertrauen:** Auf dem Gerät **Einstellungen → Allgemein → VPN & Geräteverwaltung** öffnen und dem eigenen Apple-Account bzw. Entwicklerprofil vertrauen. Der Eintrag erscheint erst nach der SideStore-Installation. Ab iOS/iPadOS 16 zusätzlich **Einstellungen → Datenschutz & Sicherheit → Entwicklermodus** einschalten und das Gerät neu starten. Auf iOS/iPadOS 15 gibt es diesen Schalter nicht; dort ist er nicht nötig.
5. **LocalDevVPN verbinden und SideStore anmelden:** Schalte LocalDevVPN ein. Es muss eingeschaltet sein, wenn SideStore Apps installiert, aktualisiert oder verlängert. Öffne SideStore, wähle bei Bedarf die übertragene Pairing-Datei und melde dich mit deinem Apple-Account an.

   **Anisette-Fehler beheben:** Falls SideStore `ADI native error (-45063)` oder `HTTP error (401)` meldet, öffne **SideStore → Settings → Anisette**, schalte **On-Device Anisette** aus und trage einen externen Anisette-Server ein (zum Beispiel `https://mac-ani.jkcoxson.com`). Falls erforderlich, danach **Fetch & Save Overrides** ausführen. Dabei wird ein externer Dienst verwendet; prüfe, ob du diesem Dienst vertraust, bevor du ihn mit deinem Apple-Account verwendest.
6. **Famical-Quelle hinzufügen:** In SideStore **Sources → +** wählen, `https://schdief.github.io/famical/altstore-source.json` einfügen und die Quelle hinzufügen. Öffne **Famical** in der Quelle und tippe auf **Installieren**.
7. **Famical einrichten:** Starte Famical und tippe **Verbinden**, um Zugriff auf Apple Kalender und Erinnerungen zu erlauben. Den Standortzugriff kannst du optional für den Mini-Wetterbericht erlauben. Über das Zahnrad lassen sich Kalender, Standardpersonen, Ansicht und Zeitraum einstellen.
8. **Updates und 7-Tage-Refresh:** Schalte LocalDevVPN ein, öffne **SideStore → My Apps** und ziehe die Liste zum Aktualisieren nach unten. Tippe bei Famical auf **Update** oder auf **Refresh All**. Bei kostenlosen Apple-Accounts müssen Apps spätestens alle 7 Tage erneuert werden. Optional lässt sich **Refresh All** über eine Kurzbefehle-Automation regelmäßig anstoßen.

### Andere Installationswege

- **AltStore Classic:** Quelle über **Browse → Sources → +** hinzufügen und Famical daraus installieren. Alternativ `Famical.ipa` aus den Releases in AltStore importieren.
- **TrollStore:** `Famical.ipa` laden, im Teilen-Menü TrollStore auswählen und installieren (nur auf unterstützten iOS/iPadOS-Versionen).
