import { registerSW } from 'virtual:pwa-register'
import { DEFAULT_MEMBERS, assignPeople, createDemoData, dateKey, parseIcs, startOfDay, visibleDates } from './core.js'
import { decryptPayload } from './crypto.js'
import './styles.css'

const BASE = import.meta.env.BASE_URL
const KEYS = { settings: 'famical.settings.v1', events: 'famical.events.v1', anchor: 'famical.anchor.v1' }
const DONE_KEY = 'famical.reminders.done.v1'
const dateLabel = new Intl.DateTimeFormat('de-DE', { weekday: 'short', day: 'numeric', month: 'short' })
const timeLabel = new Intl.DateTimeFormat('de-DE', { hour: '2-digit', minute: '2-digit' })
const monthLabel = new Intl.DateTimeFormat('de-DE', { month: 'long', year: 'numeric' })
const $ = selector => document.querySelector(selector)
const app = $('#app')
const local = {
  get(key, fallback) {
    try { return JSON.parse(localStorage.getItem(key)) ?? fallback } catch { return fallback }
  },
  set(key, value) { localStorage.setItem(key, JSON.stringify(value)) },
}

const settings = Object.assign({
  members: DEFAULT_MEMBERS,
  range: '7',
  view: 'columns',
  theme: 'light',
  demo: true,
  bundleMulti: false,
  refreshMinutes: 60,
  sources: [],
  workerUrl: '',
  workerToken: '',
  passphrase: '',
  githubToken: '',
}, local.get(KEYS.settings, {}))

let data = local.get(KEYS.events, null)
let anchor = new Date()
let now = new Date()
let busy = false
let notice = ''
let updateSW = null
let waitingUpdate = false
let refreshTimer = null
let idleTimer = null

function saveSettings() { local.set(KEYS.settings, settings) }
function saveData() { local.set(KEYS.events, data) }
function escaped(value) {
  return String(value ?? '').replace(/[&<>"']/g, char => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[char])
}
function member(id) { return settings.members.find(item => item.id === id) || DEFAULT_MEMBERS.find(item => item.id === id) || { id, name: id, color: '#72827f' } }
function namesFor(ids) { return (ids || ['all']).map(id => member(id).name).join(' + ') }
function timeText(event) {
  if (event.allDay) return 'Ganztägig'
  if (event.reminder) return event.due ? `Fällig ${timeLabel.format(new Date(event.due))}` : 'Erinnerung'
  return `${timeLabel.format(new Date(event.start))}${event.end && new Date(event.end).getTime() !== new Date(event.start).getTime() ? `–${timeLabel.format(new Date(event.end))}` : ''}`
}
function eventStatus(event) {
  if (event.reminder || event.allDay || !isSameDay(event.start, now)) return ''
  const entries = Array.isArray(data) ? data : data?.events || []
  const todayEvents = entries.filter(item => !item.reminder && !item.allDay && isSameDay(item.start, now)).sort((a, b) => new Date(a.start) - new Date(b.start))
  const current = todayEvents.find(item => new Date(item.start) <= now && new Date(item.end || item.start) >= now)
  const next = todayEvents.find(item => new Date(item.start) > now)
  if (current?.id === event.id) return 'Jetzt'
  if (next?.id === event.id) return 'Als Nächstes'
  return ''
}
function daysForView() {
  if (settings.view === 'week' || settings.view === '3' || settings.view === '7') return visibleDates(settings.view, anchor)
  return visibleDates(settings.range, anchor)
}
function isSameDay(a, b) { return dateKey(a) === dateKey(b) }
function eventsOn(day) {
  const start = startOfDay(day)
  const end = new Date(start.getTime() + 86400000)
  const entries = Array.isArray(data) ? data : data?.events || []
  const completed = new Set(local.get(DONE_KEY, []))
  return entries.filter(event => !event.reminder || !completed.has(reminderKey(event))).filter(event => {
    const date = new Date(event.start || event.due)
    if (event.reminder) return date < end && (date >= start || (isSameDay(day, now) && date < start))
    const finish = new Date(event.end || event.start)
    return date < end && finish > start
  }).filter(event => {
    const active = selectedPeople()
    return !active.length || active.some(id => (event.people || ['all']).includes(id) || (event.people || []).includes('all'))
  }).sort((a, b) => {
    const aReminder = a.reminder ? -1 : 0
    const bReminder = b.reminder ? -1 : 0
    return aReminder - bReminder || new Date(a.start || a.due) - new Date(b.start || b.due)
  })
}
function selectedPeople() {
  return Array.from(document.querySelectorAll('.person-filter[aria-pressed="true"]')).map(button => button.dataset.person).filter(id => id !== 'all')
}
function personChips(ids) {
  return `<span class="person-chips">${(ids || ['all']).map(id => `<span class="person-chip" style="--person:${escaped(member(id).color)}">${escaped(member(id).name)}</span>`).join('')}</span>`
}
function eventCard(event, compact = false) {
  const color = member((event.people || ['all'])[0]).color
  const status = eventStatus(event)
  return `<article class="event-card${event.reminder ? ' reminder-card' : ''}${compact ? ' compact' : ''}" style="--event-color:${escaped(color)}" data-event="${escaped(event.id)}">
    <div class="event-topline"><div class="event-time">${status ? `<span class="event-status">${escaped(status)}</span>` : ''}${escaped(timeText(event))}</div>
    ${event.reminder ? `<button class="done-button" data-done="${escaped(event.id)}" aria-label="Erinnerung erledigt">○</button>` : ''}</div>
    <div class="event-title">${escaped(event.title)}</div>
    ${personChips(event.people)}
    ${event.notes && !compact ? `<div class="event-note">${escaped(event.notes)}</div>` : ''}
  </article>`
}
function reminderKey(event) { return `${event.id}|${dateKey(event.due || event.start)}` }
function completeReminder(id) {
  const entries = Array.isArray(data) ? data : data?.events || []
  const reminder = entries.find(event => event.id === id && event.reminder)
  if (!reminder) return
  const completed = new Set(local.get(DONE_KEY, []))
  completed.add(reminderKey(reminder))
  local.set(DONE_KEY, Array.from(completed))
  render()
}

function render() {
  document.documentElement.dataset.theme = settings.theme
  app.innerHTML = `
    <main class="shell">
      <header class="topbar">
        <div class="brand"><div class="brand-mark">F</div><div><h1>Famical</h1><p>${escaped(monthLabel.format(now))}</p></div></div>
        <div class="header-actions">
          ${data?.demo ? '<span class="demo-badge">Demo</span>' : ''}
          <button class="icon-button theme-toggle" aria-label="Darstellung wechseln" title="Hell/Dunkel">◐</button>
          <button class="icon-button" id="settings-open" aria-label="Einstellungen" title="Einstellungen">⚙</button>
          <button class="refresh-button" id="refresh" ${busy ? 'disabled' : ''}><span class="${busy ? 'spin' : ''}">↻</span><span>Aktualisieren</span></button>
        </div>
      </header>
      <section class="toolbar" aria-label="Kalenderansicht">
        <div class="date-controls">
          <button class="nav-button" data-nav="-1" aria-label="Zurück">‹</button>
          <button class="today-button" data-today>Heute</button>
          <button class="nav-button" data-nav="1" aria-label="Weiter">›</button>
          <div class="segmented range-switch" aria-label="Zeitraum">
            <button data-range="7" class="${settings.range === '7' ? 'active' : ''}">7 Tage</button>
            <button data-range="3" class="${settings.range === '3' ? 'active' : ''}">3 Tage</button>
            <button data-range="week" class="${settings.range === 'week' ? 'active' : ''}">Woche</button>
          </div>
        </div>
        <div class="segmented view-switch" aria-label="Ansicht">
          <button data-view="columns" class="${settings.view === 'columns' ? 'active' : ''}">Spalten</button>
          <button data-view="people" class="${settings.view === 'people' ? 'active' : ''}">Personen</button>
          <button data-view="timeline" class="${settings.view === 'timeline' ? 'active' : ''}">Zeitleiste</button>
        </div>
      </section>
      <section class="filter-row">
        <span class="filter-label">Für wen</span>
        <div class="person-filters">
          ${settings.members.map(item => `<button class="person-filter ${item.id === 'all' ? 'selected' : ''}" data-person="${escaped(item.id)}" aria-pressed="${item.id === 'all' ? 'true' : 'false'}" style="--person:${escaped(item.color)}">${escaped(item.name)}</button>`).join('')}
        </div>
        <span class="sync-time">${data?.updatedAt ? `Aktualisiert ${timeLabel.format(new Date(data.updatedAt))}` : 'Noch nicht synchronisiert'}</span>
      </section>
      ${notice ? `<div class="notice" role="status">${escaped(notice)}<button id="notice-close" aria-label="Meldung schließen">×</button></div>` : ''}
      ${waitingUpdate ? '<div class="update-banner"><strong>Neue Version verfügbar</strong><span>Famical wurde aktualisiert.</span><button id="apply-update">Jetzt laden</button><button id="later-update" class="quiet-button">Später</button></div>' : ''}
      <section id="calendar" class="calendar ${settings.view}" aria-label="Familienkalender">${renderCalendar()}</section>
      <footer class="footer"><span>Famical · Familienzeit im Blick</span><button id="footer-settings">Einrichtung & Hilfe</button><span class="clock">${new Intl.DateTimeFormat('de-DE', { hour: '2-digit', minute: '2-digit' }).format(now)}</span></footer>
    </main>
    <dialog id="settings-dialog" class="settings-dialog">${renderSettings()}</dialog>
  `
  bindUI()
}

function renderCalendar() {
  const days = daysForView()
  if (settings.view === 'people') return renderPeople(days)
  if (settings.view === 'timeline') return renderTimeline(days)
  return `<div class="day-columns">${days.map((day, index) => {
    const events = eventsOn(day)
    const spotlight = isSameDay(day, now)
    const reminders = events.filter(event => event.reminder)
    return `<section class="day-column ${spotlight ? 'spotlight' : ''}" data-day="${dateKey(day)}">
      <header class="day-heading"><span class="day-name">${spotlight ? 'Heute' : escaped(dateLabel.format(day))}</span><strong>${day.getDate()}</strong>${spotlight ? `<span class="live-time">${timeLabel.format(now)}</span>` : ''}</header>
      ${spotlight && reminders.length ? `<div class="today-reminders"><div class="section-label">Erinnerungen <span>${reminders.length}</span></div>${reminders.map(event => eventCard(event, true)).join('')}</div>` : ''}
      <div class="day-events">${events.filter(event => !spotlight || !event.reminder).map(event => eventCard(event, index > 2)).join('') || '<div class="empty-day">Noch nichts geplant</div>'}</div>
    </section>`
  }).join('')}</div>`
}

function renderPeople(days) {
  const visibleMembers = settings.members.filter(item => item.id !== 'all')
  const rows = [{ id: 'all', name: 'Alle', shared: true }, ...visibleMembers]
  return `<div class="matrix-scroll"><div class="people-matrix" style="--day-count:${days.length}">
    <div class="matrix-corner">Person</div>${days.map(day => `<div class="matrix-day">${isSameDay(day, now) ? 'Heute' : escaped(dateLabel.format(day))}<strong>${day.getDate()}</strong></div>`).join('')}
    ${rows.map(row => `<div class="matrix-person" style="--person:${escaped(member(row.id).color)}">${escaped(row.name)}${row.shared ? '<small>geteilt</small>' : ''}</div>${days.map(day => {
      const events = eventsOn(day).filter(event => {
        const ids = event.people || ['all']
        if (row.id === 'all') return ids.includes('all') || (settings.bundleMulti && ids.length > 1)
        if (ids.includes('all')) return false
        if (settings.bundleMulti && ids.length > 1) return false
        return ids.includes(row.id)
      })
      return `<div class="matrix-cell">${events.map(event => eventCard(event, true)).join('') || '<span class="matrix-empty">—</span>'}</div>`
    }).join('')}`).join('')}
  </div></div><div class="matrix-options"><label><input id="bundle-multi" type="checkbox" ${settings.bundleMulti ? 'checked' : ''}> Mehrpersonen-Termine gemeinsam in „Alle“ bündeln</label></div>`
}

function renderTimeline(days) {
  const events = days.flatMap(day => eventsOn(day).filter(event => !event.reminder && !event.allDay))
  const activeHours = Array.from(new Set(events.flatMap(event => {
    const first = new Date(event.start).getHours()
    const last = Math.max(first, new Date(event.end || event.start).getHours())
    return Array.from({ length: Math.min(24, last - first + 1) }, (_, index) => first + index)
  }))).sort((a, b) => a - b)
  return `<div class="timeline-scroll"><div class="timeline-grid" style="--day-count:${days.length};--hour-count:${Math.max(1, activeHours.length)}">
    <div class="timeline-head timeline-time-head">Uhrzeit</div>${days.map(day => `<div class="timeline-head">${isSameDay(day, now) ? 'Heute' : escaped(dateLabel.format(day))}<strong>${day.getDate()}</strong>${eventsOn(day).filter(event => event.allDay || event.reminder).map(event => eventCard(event, true)).join('')}</div>`).join('')}
    ${activeHours.map(hour => {
      return `<div class="hour-label">${String(hour).padStart(2, '0')}:00</div>${days.map(day => `<div class="hour-cell">${eventsOn(day).filter(event => !event.allDay && !event.reminder && new Date(event.start).getHours() === hour).map(event => eventCard(event, true)).join('')}</div>`).join('')}`
    }).join('') || `<div class="timeline-empty" style="grid-column:1 / -1">Keine zeitgebundenen Termine in diesem Zeitraum.</div>`}
  </div></div>`
}

function renderSettings() {
  const peopleJson = JSON.stringify(settings.members, null, 2)
  return `<form method="dialog" class="settings-form">
    <header class="settings-header"><div><p class="eyebrow">PERSONALISIEREN</p><h2>Einstellungen</h2></div><button class="icon-button" value="cancel" aria-label="Schließen">×</button></header>
    <div class="settings-body">
      <section class="settings-section"><h3>Ansicht & Aktualisierung</h3>
        <label>Automatisch aktualisieren<select id="refresh-interval"><option value="15">Alle 15 Minuten</option><option value="30">Alle 30 Minuten</option><option value="60">Stündlich</option></select></label>
        <label class="check-line"><input id="demo-mode" type="checkbox" ${settings.demo ? 'checked' : ''}> Demo-Daten anzeigen</label>
        <label class="check-line"><input id="dark-mode" type="checkbox" ${settings.theme === 'dark' ? 'checked' : ''}> Dunkles Flur-Design</label>
      </section>
      <section class="settings-section"><h3>Familie</h3><p class="help-text">Namen, Reihenfolge, Farben und Aliase lassen sich hier als JSON bearbeiten. Erkannte Namen aus Titel, Kategorien und Notizen haben Vorrang.</p><textarea id="people-config" rows="8" spellcheck="false">${escaped(peopleJson)}</textarea></section>
      <section class="settings-section"><h3>Kalender & Erinnerungen</h3><p class="help-text">JSON-Liste mit Kalender- oder Erinnerungsquellen. Beispiel: <code>[{"name":"Familie","url":"webcal://…","people":["all"]}]</code>. Kalender können Standardpersonen erhalten; erkannte Namen im Eintrag haben Vorrang. URL muss aus Safari erreichbar sein oder über einen Worker geleitet werden.</p><textarea id="sources-config" rows="5" spellcheck="false">${escaped(JSON.stringify(settings.sources, null, 2))}</textarea>
        <label>Cloudflare Worker URL<input id="worker-url" type="url" placeholder="https://famical.example.workers.dev" value="${escaped(settings.workerUrl)}"></label>
        <label>Worker-Zugriffstoken<input id="worker-token" type="password" autocomplete="off" value="${escaped(settings.workerToken)}"></label>
        <label>Lokales Passwort für den verschlüsselten Feed<input id="passphrase" type="password" autocomplete="new-password" value="${escaped(settings.passphrase)}"></label>
        <label>GitHub PAT (optional, Actions: write)<input id="github-token" type="password" autocomplete="off" value="${escaped(settings.githubToken)}"></label>
      </section>
      <details class="settings-section guide"><summary><h3>Einrichtung: Apple Kalender & Erinnerungen</h3></summary>
        <ol><li><strong>iCloud-Kalender:</strong> Aktiviere in iCloud die öffentliche Freigabe und kopiere die ICS-Adresse. Trage sie als Quelle ein (webcal:// wird unterstützt). Alternativ nutze einen Cloudflare Worker für private CalDAV-Kalender.</li>
        <li><strong>Erinnerungen:</strong> Für aktualisierte iCloud-Erinnerungen erstelle auf iPhone/iPad einen Kurzbefehl „Erinnerungen exportieren“, der offene und fällige Erinnerungen als JSON an den Worker sendet. Der Worker stellt <code>POST /api/reminders</code> bereit.</li>
        <li><strong>Verschlüsselter GitHub-Feed:</strong> Lege in GitHub die Secrets <code>FAMICAL_SOURCES_JSON</code> und <code>FAMICAL_PASSPHRASE</code> an. Das stündliche Action-Schedule lädt und verschlüsselt den Feed; gib hier dasselbe Passwort ein.</li>
        <li><strong>Live-Worker:</strong> Deploye <code>infra/worker</code> mit Wrangler, konfiguriere eine KV-Bindung und sichere Umgebungsvariablen. Hinterlege Worker-URL und Token oben. Quell-URLs bleiben dann serverseitig.</li></ol>
      </details>
      <section class="settings-section"><h3>App-Update</h3><p>Version ${escaped(__APP_VERSION__)} · Build ${escaped(__BUILD_SHA__)}</p><div class="settings-actions"><button type="button" id="check-update">Nach App-Update suchen</button><button type="button" id="clear-cache" class="quiet-button">App-Cache zurücksetzen</button></div></section>
      <p class="help-text last-sync">Letzte Aktualisierung: ${data?.updatedAt ? escaped(new Date(data.updatedAt).toLocaleString('de-DE')) : 'noch keine'}</p>
    </div>
    <footer class="settings-footer"><button type="button" id="settings-cancel" class="quiet-button">Abbrechen</button><button type="button" id="settings-save" class="primary-button">Speichern</button></footer>
  </form>`
}

function bindUI() {
  document.querySelectorAll('[data-view]').forEach(button => button.addEventListener('click', () => { settings.view = button.dataset.view; saveSettings(); render() }))
  document.querySelectorAll('[data-range]').forEach(button => button.addEventListener('click', () => { settings.range = button.dataset.range; anchor = new Date(); local.set(KEYS.anchor, anchor.toISOString()); saveSettings(); render() }))
  document.querySelectorAll('[data-nav]').forEach(button => button.addEventListener('click', () => {
    const days = settings.range === '3' ? 3 : 7
    anchor.setDate(anchor.getDate() + Number(button.dataset.nav) * days)
    local.set(KEYS.anchor, anchor.toISOString())
    render()
  }))
  document.querySelector('[data-today]')?.addEventListener('click', () => { anchor = new Date(); local.set(KEYS.anchor, anchor.toISOString()); render() })
  document.querySelectorAll('.person-filter').forEach(button => button.addEventListener('click', () => {
    if (button.dataset.person === 'all') document.querySelectorAll('.person-filter').forEach(item => item.setAttribute('aria-pressed', item.dataset.person === 'all' ? 'true' : 'false'))
    else {
      document.querySelector('.person-filter[data-person="all"]')?.setAttribute('aria-pressed', 'false')
      button.setAttribute('aria-pressed', button.getAttribute('aria-pressed') === 'true' ? 'false' : 'true')
      const selected = document.querySelectorAll('.person-filter[aria-pressed="true"]')
      if (!selected.length) document.querySelector('.person-filter[data-person="all"]')?.setAttribute('aria-pressed', 'true')
    }
    document.querySelectorAll('.person-filter').forEach(item => item.classList.toggle('selected', item.getAttribute('aria-pressed') === 'true'))
    renderCalendarInto()
  }))
  $('#refresh')?.addEventListener('click', () => refresh(true))
  $('.theme-toggle')?.addEventListener('click', () => { settings.theme = settings.theme === 'dark' ? 'light' : 'dark'; saveSettings(); render() })
  $('#settings-open')?.addEventListener('click', openSettings)
  $('#footer-settings')?.addEventListener('click', openSettings)
  $('#notice-close')?.addEventListener('click', () => { notice = ''; render() })
  $('#bundle-multi')?.addEventListener('change', event => { settings.bundleMulti = event.target.checked; saveSettings(); renderCalendarInto() })
  document.querySelectorAll('[data-done]').forEach(button => button.addEventListener('click', () => {
    completeReminder(button.dataset.done)
  }))
  $('#apply-update')?.addEventListener('click', applyUpdate)
  $('#later-update')?.addEventListener('click', () => { waitingUpdate = false; render() })
}

function renderCalendarInto() {
  const calendar = $('#calendar')
  if (calendar) calendar.innerHTML = renderCalendar()
  $('#bundle-multi')?.addEventListener('change', event => { settings.bundleMulti = event.target.checked; saveSettings(); renderCalendarInto() })
  document.querySelectorAll('[data-done]').forEach(button => button.addEventListener('click', () => completeReminder(button.dataset.done)))
}

function openSettings() {
  const dialog = $('#settings-dialog')
  dialog.showModal()
  bindSettings()
}

function bindSettings() {
  $('#settings-dialog')?.addEventListener('click', event => {
    if (event.target === event.currentTarget) event.currentTarget.close()
  }, { once: true })
  const interval = $('#refresh-interval')
  if (interval) interval.value = String(settings.refreshMinutes)
  $('#settings-save')?.addEventListener('click', () => {
    try {
      settings.refreshMinutes = Number($('#refresh-interval').value)
      settings.demo = $('#demo-mode').checked
      settings.theme = $('#dark-mode').checked ? 'dark' : 'light'
      settings.workerUrl = $('#worker-url').value.trim().replace(/\/$/, '')
      settings.workerToken = $('#worker-token').value.trim()
      settings.passphrase = $('#passphrase').value
      settings.githubToken = $('#github-token').value.trim()
      settings.sources = JSON.parse($('#sources-config').value || '[]')
      if (!Array.isArray(settings.sources)) throw new Error('Quellen müssen als JSON-Liste angegeben werden.')
      settings.members = parsePeopleConfig($('#people-config').value)
      saveSettings()
      scheduleRefresh()
      $('#settings-dialog').close()
      notice = 'Einstellungen gespeichert.'
      if (settings.demo) data = demoEnvelope()
      saveData()
      render()
    } catch (error) {
      notice = `Einstellungen nicht gespeichert: ${error.message}`
      render()
      openSettings()
    }
  }, { once: true })
  $('#settings-cancel')?.addEventListener('click', () => $('#settings-dialog').close(), { once: true })
  $('#check-update')?.addEventListener('click', async () => {
    try { await checkAppUpdate(true); notice = 'Die App ist auf dem neuesten Stand.' } catch (error) { notice = `Update-Prüfung fehlgeschlagen: ${error.message}` }
    render()
    openSettings()
  }, { once: true })
  $('#clear-cache')?.addEventListener('click', async () => {
    try {
      if ('caches' in window) {
        const names = await caches.keys()
        await Promise.all(names.filter(name => name.includes('workbox') || name.includes('vite')).map(name => caches.delete(name)))
      }
      notice = 'App-Cache geleert. Lade Famical neu, um die aktuelle Version zu laden.'
    } catch (error) { notice = `Cache konnte nicht geleert werden: ${error.message}` }
    $('#settings-dialog').close()
    render()
  }, { once: true })
}

function parsePeopleConfig(text) {
  const custom = JSON.parse(text || '[]')
  if (!Array.isArray(custom) || custom.some(item => !item.id || !item.name || !/^#[0-9a-f]{6}$/i.test(item.color) || !Array.isArray(item.aliases))) {
    throw new Error('Familienmitglieder benötigen id, name, Hex-Farbe und aliases.')
  }
  const ids = custom.map(item => item.id)
  if (new Set(ids).size !== ids.length) throw new Error('Mitglieder-IDs müssen eindeutig sein.')
  if (!custom.some(item => item.id === 'all')) custom.unshift(DEFAULT_MEMBERS[0])
  return custom
}
function demoEnvelope() { return { demo: true, updatedAt: new Date().toISOString(), events: createDemoData(new Date(), settings.members) } }

async function fetchWithTimeout(url, options = {}) {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), 15000)
  try { return await fetch(url, { ...options, signal: controller.signal, cache: 'no-store' }) }
  finally { clearTimeout(timer) }
}

async function refresh(dispatchWorkflow = false) {
  if (busy) return
  busy = true
  notice = ''
  render()
  let fetched = []
  let configured = false
  const end = new Date()
  const start = startOfDay(end)
  end.setDate(end.getDate() + 14)
  try {
    if (settings.demo) {
      data = demoEnvelope()
    } else {
      try {
        const metaResponse = await fetchWithTimeout(`${BASE}data/meta.json`)
        const meta = metaResponse.ok ? await metaResponse.json() : { configured: false }
        if (meta.configured) {
          configured = true
          const response = await fetchWithTimeout(`${BASE}data/feed.enc.json`)
          if (!response.ok) throw new Error(`Feed konnte nicht geladen werden (${response.status}).`)
          const payload = await decryptPayload(await response.json(), settings.passphrase)
          fetched = fetched.concat(payload.events || [], payload.reminders || [])
        }
      } catch (error) { if (settings.passphrase) throw error }
      for (let index = 0; index < settings.sources.length; index += 1) {
        const source = settings.sources[index]
        configured = true
        const directUrl = String(source.url || '').replace(/^webcal:\/\//i, 'https://')
        const sourceUrl = settings.workerUrl ? `${settings.workerUrl}/api/calendar?source=${index}` : directUrl
        const headers = settings.workerToken ? { Authorization: `Bearer ${settings.workerToken}` } : {}
        const response = await fetchWithTimeout(sourceUrl, { headers })
        if (!response.ok) throw new Error(`Quelle ${source.name || index + 1}: HTTP ${response.status}`)
        const content = await response.text()
        const defaults = source.people || (source.person ? [source.person] : [])
        if (/^\s*[\[{]/.test(content)) {
          const json = JSON.parse(content)
          const rows = Array.isArray(json) ? json : json.events || json.reminders || []
          fetched = fetched.concat(rows.map((item, i) => ({
            ...item,
            id: item.id || `${source.name || 'source'}-${i}`,
            start: new Date(item.start || item.due || item.dueDate || Date.now()).toISOString(),
            end: item.end ? new Date(item.end).toISOString() : item.start,
            people: item.people || assignPeople(`${item.title || item.summary || ''} ${item.notes || ''}`, settings.members, defaults),
            reminder: item.reminder ?? source.type === 'reminders',
          })))
        } else {
          fetched = fetched.concat(parseIcs(content, { members: settings.members, defaultPeople: defaults, rangeStart: start, rangeEnd: end }))
        }
      }
      if (settings.workerUrl) {
        const headers = settings.workerToken ? { Authorization: `Bearer ${settings.workerToken}` } : {}
        const response = await fetchWithTimeout(`${settings.workerUrl}/api/reminders`, { headers })
        if (!response.ok) throw new Error(`Worker-Erinnerungen: HTTP ${response.status}`)
        const json = await response.json()
        fetched = fetched.concat((json.reminders || json || []).map((item, i) => ({ ...item, id: item.id || `worker-reminder-${i}`, reminder: true, start: new Date(item.due || item.start || Date.now()).toISOString(), people: item.people || assignPeople(item.title, settings.members, item.people || ['all']) })))
      }
      if (!configured && !fetched.length) throw new Error('Keine Kalenderquelle eingerichtet. Bitte zuerst Einstellungen öffnen.')
      data = { demo: false, updatedAt: new Date().toISOString(), events: fetched }
    }
    data.events = (data.events || []).map(event => ({ ...event, start: new Date(event.start || event.due || Date.now()).toISOString(), end: event.end ? new Date(event.end).toISOString() : event.start }))
    data.updatedAt = new Date().toISOString()
    saveData()
    notice = settings.demo ? 'Demo-Daten aktualisiert.' : `Aktualisiert: ${data.events.length} Einträge geladen.`
  } catch (error) {
    notice = `Aktualisierung fehlgeschlagen: ${error.message}`
  }
  try { await checkAppUpdate(dispatchWorkflow) } catch (error) { notice = `App-Update-Prüfung fehlgeschlagen: ${error.message}` }
  busy = false
  render()
}

async function checkAppUpdate(dispatchWorkflow = false) {
  const registration = await navigator.serviceWorker?.getRegistration()
  if (registration) await registration.update()
  if (dispatchWorkflow && settings.githubToken) {
    const response = await fetchWithTimeout('https://api.github.com/repos/schdief/famical/actions/workflows/deploy.yml/dispatches', {
      method: 'POST',
      headers: { Authorization: `Bearer ${settings.githubToken}`, Accept: 'application/vnd.github+json', 'Content-Type': 'application/json' },
      body: JSON.stringify({ ref: 'main' }),
    })
    if (!response.ok) throw new Error(`GitHub Actions konnte nicht gestartet werden (${response.status}).`)
  }
}

function setupServiceWorker() {
  updateSW = registerSW({
    immediate: true,
    onNeedRefresh() { waitingUpdate = true; render() },
    onOfflineReady() { if (!notice) { notice = 'Famical ist offline verfügbar.'; render() } },
  })
}

function applyUpdate() {
  updateSW?.(true)
  setTimeout(() => {
    if (waitingUpdate && document.visibilityState === 'visible') window.location.reload()
  }, 10000)
}

function scheduleRefresh() {
  if (refreshTimer) clearInterval(refreshTimer)
  refreshTimer = setInterval(refresh, Math.max(15, Number(settings.refreshMinutes) || 60) * 60000)
}

function scheduleHomeReset() {
  if (idleTimer) clearTimeout(idleTimer)
  idleTimer = setTimeout(() => {
    anchor = new Date()
    local.set(KEYS.anchor, anchor.toISOString())
    render()
  }, 30 * 60 * 1000)
}

function tick() {
  now = new Date()
  const today = dateKey(now)
  if (tick.lastDay && tick.lastDay !== today) {
    anchor = new Date()
    local.set(KEYS.anchor, anchor.toISOString())
    settings.range = '7'
    if (data?.demo || settings.demo) { data = demoEnvelope(); saveData() }
    saveSettings()
    render()
    return
  }
  tick.lastDay = today
  const clock = $('.clock')
  if (clock) clock.textContent = new Intl.DateTimeFormat('de-DE', { hour: '2-digit', minute: '2-digit' }).format(now)
  const live = $('.live-time')
  if (live) live.textContent = timeLabel.format(now)
}
tick.lastDay = dateKey(now)

anchor = new Date(local.get(KEYS.anchor, new Date().toISOString()))
if (dateKey(anchor) !== dateKey(new Date())) anchor = new Date()
if (!data) data = demoEnvelope()
if (settings.demo) data = demoEnvelope()
render()
setupServiceWorker()
setInterval(tick, 15000)
scheduleRefresh()
scheduleHomeReset()
window.addEventListener('pointerdown', scheduleHomeReset)
window.addEventListener('keydown', scheduleHomeReset)
window.addEventListener('online', refresh)
document.addEventListener('visibilitychange', () => { if (!document.hidden) refresh() })
