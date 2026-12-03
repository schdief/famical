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
