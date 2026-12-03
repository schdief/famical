import { mkdir, rm, writeFile } from 'node:fs/promises'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { parseIcs } from '../src/core.js'
import { encryptPayload } from '../src/crypto.js'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const publicData = resolve(root, 'public/data')
const feedPath = resolve(publicData, 'feed.enc.json')
const metaPath = resolve(publicData, 'meta.json')

function decodeXml(value) {
  return value.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, '&')
}

function xmlValues(text, tag) {
  const result = []
  const regex = new RegExp(`<[^>]*:?${tag}[^>]*>([\\s\\S]*?)<\\/[^>]*:?${tag}\\s*>`, 'gi')
  let match
  while ((match = regex.exec(text))) result.push(decodeXml(match[1].trim()))
  return result
}

function authHeaders(source) {
  if (!source.username || !source.password) return {}
  return { Authorization: `Basic ${Buffer.from(`${source.username}:${source.password}`).toString('base64')}` }
}

async function request(url, source, method = 'GET', body = undefined, headers = {}) {
  const response = await fetch(url, { method, body, headers: { ...authHeaders(source), ...headers } })
  if (!response.ok) throw new Error(`${method} ${url} antwortete mit HTTP ${response.status}`)
  return response
}

async function fetchCalDav(source) {
  const base = source.url || 'https://caldav.icloud.com/'
  const propfind = `<?xml version="1.0"?><d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop><d:current-user-principal/><d:calendar-home-set/></d:prop></d:propfind>`
  const initial = await request(base, source, 'PROPFIND', propfind, { Depth: '0', 'Content-Type': 'application/xml; charset=utf-8' })
  let xml = await initial.text()
  let home = xmlValues(xml, 'calendar-home-set')[0]
  if (!home) {
    const principal = xmlValues(xml, 'href')[0]
    if (!principal) throw new Error('CalDAV konnte keinen Principal ermitteln.')
    const principalUrl = new URL(principal, base).toString()
    const result = await request(principalUrl, source, 'PROPFIND', propfind, { Depth: '0', 'Content-Type': 'application/xml; charset=utf-8' })
    xml = await result.text()
    home = xmlValues(xml, 'calendar-home-set')[0]
  }
  if (!home) throw new Error('CalDAV calendar-home-set fehlt.')
  const homeUrl = new URL(xmlValues(home, 'href')[0] || home, base).toString()
  const listXml = await (await request(homeUrl, source, 'PROPFIND', `<?xml version="1.0"?><d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop><d:resourcetype/><d:displayname/></d:prop></d:propfind>`, { Depth: '1', 'Content-Type': 'application/xml; charset=utf-8' })).text()
  const responses = listXml.split(/<[^>]*:?response[^>]*>/i).slice(1)
  const urls = responses.map(item => xmlValues(item, 'href')[0]).filter(Boolean).map(href => new URL(href, homeUrl).toString())
  const result = []
  const report = `<?xml version="1.0"?><c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop><d:getetag/><c:calendar-data/></d:prop><c:filter><c:comp-filter name="VCALENDAR"/></c:filter></c:calendar-query>`
  for (const calendarUrl of urls) {
    const response = await request(calendarUrl, source, 'REPORT', report, { Depth: '1', 'Content-Type': 'application/xml; charset=utf-8' })
    const body = await response.text()
    result.push(...xmlValues(body, 'calendar-data'))
  }
  return result
}

async function sourceContent(source) {
  if (source.type === 'caldav') return fetchCalDav(source)
  const url = String(source.url || '').replace(/^webcal:\/\//i, 'https://')
  if (!url) throw new Error(`Quelle "${source.name || 'ohne Namen'}" benötigt eine URL.`)
  const response = await request(url, source)
  const content = await response.text()
  if (source.type === 'json' || source.type === 'reminders') {
    const value = JSON.parse(content)
    return { json: Array.isArray(value) ? value : value.events || value.reminders || [] }
  }
  return [content]
}

function normalizeJson(rows, source, index) {
  return rows.map((item, rowIndex) => ({
    id: item.id || `${source.name || 'quelle'}-${index}-${rowIndex}`,
    title: item.title || item.summary || 'Erinnerung',
    notes: item.notes || item.description || '',
    start: item.start || item.due || item.dueDate || new Date().toISOString(),
    end: item.end || item.start || item.due || item.dueDate || null,
    due: item.due || item.dueDate || null,
    allDay: Boolean(item.allDay),
    people: item.people || source.people || (source.person ? [source.person] : ['all']),
    reminder: item.reminder ?? (source.type === 'reminders'),
  }))
}

async function main() {
  await mkdir(publicData, { recursive: true })
  const configText = process.env.FAMICAL_SOURCES_JSON
  const passphrase = process.env.FAMICAL_PASSPHRASE
  if (!configText || !passphrase) {
    await rm(feedPath, { force: true })
    await writeFile(metaPath, `${JSON.stringify({ configured: false, updatedAt: null, message: 'Demo-Modus: Kalenderquellen noch nicht eingerichtet.' }, null, 2)}\n`)
    console.log('No encrypted feed secrets found; built without private calendar data.')
    return
  }
  const parsed = JSON.parse(configText)
  const sources = Array.isArray(parsed) ? parsed : parsed.sources || []
  const members = Array.isArray(parsed) ? undefined : parsed.members
  if (!sources.length) throw new Error('FAMICAL_SOURCES_JSON muss mindestens eine Quelle enthalten.')
  const today = new Date()
  const until = new Date(today)
  until.setDate(until.getDate() + 45)
  const events = []
  for (const [index, source] of sources.entries()) {
    const contents = await sourceContent(source)
    if (!Array.isArray(contents)) {
      events.push(...normalizeJson(contents.json, source, index))
    } else {
      for (const content of contents) {
        events.push(...parseIcs(content, {
          members,
          defaultPeople: source.people || (source.person ? [source.person] : ['all']),
          rangeStart: today,
          rangeEnd: until,
        }))
      }
    }
    console.log(`Fetched source ${index + 1}/${sources.length}: ${source.name || source.type || 'calendar'}`)
  }
  const payload = { updatedAt: new Date().toISOString(), events }
  const encrypted = await encryptPayload(payload, passphrase)
  await writeFile(feedPath, `${JSON.stringify(encrypted)}\n`)
  await writeFile(metaPath, `${JSON.stringify({ configured: true, updatedAt: payload.updatedAt }, null, 2)}\n`)
  console.log(`Wrote encrypted feed with ${events.length} entries.`)
}

main().catch(error => {
  console.error(error)
  process.exitCode = 1
})
