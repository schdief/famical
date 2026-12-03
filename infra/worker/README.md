# Famical Cloudflare Worker

Der Worker stellt konfigurierte ICS-Kalender (öffentlich oder CalDAV mit Zugangsdaten) live bereit und bietet eine geschützte KV-Schnittstelle für Apple-Erinnerungen. Er ist absichtlich kein offener URL-Proxy: Kalender-URLs kommen ausschließlich aus `FAMICAL_SOURCES_JSON`, und jede API-Anfrage benötigt `API_TOKEN`.

## Einrichten

1. Installiere Wrangler (`npm install --global wrangler`) und melde dich mit `wrangler login` an.
2. Erstelle eine KV-Namespace: `wrangler kv namespace create FAMILY_DATA`. Ersetze in `wrangler.toml` die Platzhalter-ID und verbinde sie mit `FAMILY_DATA`.
3. Lege in Cloudflare Worker Settings die Secrets `API_TOKEN` (langes zufälliges Token) und `FAMICAL_SOURCES_JSON` an. Optional: `CORS_ORIGIN` auf `https://schdief.github.io` setzen.
4. Quellen werden als JSON-Liste konfiguriert, z. B. `[{"name":"Familienkalender","url":"https://pXX-caldav.icloud.com/published/2/...","people":["all"]}]`. Für private iCloud-CalDAV-Kalender nutze `{"name":"iCloud","type":"caldav","url":"https://caldav.icloud.com/","username":"APPLE_ID","password":"APP_SPEZIFISCHES_PASSWORT","people":["all"]}`. Der Worker erlaubt nur HTTPS-URLs auf iCloud-, Google- und Outlook-Kalenderhosts.
5. In diesem Verzeichnis `wrangler deploy` ausführen. In Famical unter Einstellungen Worker-URL und Token eintragen.

## Erinnerungen per Apple Kurzbefehl

Erstelle auf iPhone/iPad den Kurzbefehl **Erinnerungen exportieren**:

1. „Erinnerungen suchen“ mit Filter „Abgeschlossen ist falsch“ ausführen.
2. Für jede Erinnerung Titel, Notizen, Fälligkeitsdatum und Listenname in ein Wörterbuch übernehmen; optional ein Familienmitglied in `people` setzen.
3. Die Wörterbücher als JSON-Liste an `POST https://<worker>/api/reminders` senden. Header `Authorization: Bearer <API_TOKEN>` und `Content-Type: application/json` setzen.
4. Famical liest die Liste über `GET /api/reminders`. Das Token liegt nur lokal im Browser-Speicher; richte auf dem iPad einen Gerätecode ein.

Lege CalDAV-Zugangsdaten ausschließlich als Bestandteil des Worker-Secrets `FAMICAL_SOURCES_JSON` ab, niemals in der Browser-Einstellung. Teile API-Token und ICS-Adressen nicht öffentlich.
