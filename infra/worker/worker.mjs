function json(body, status = 200, headers = {}) {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json; charset=utf-8', ...headers } })
}

function corsHeaders(request, env) {
  const origin = request.headers.get('Origin') || ''
  const allowed = env.CORS_ORIGIN || '*'
  return {
    'Access-Control-Allow-Origin': allowed === '*' ? '*' : (origin === allowed ? origin : allowed),
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Authorization, Content-Type',
    'Access-Control-Max-Age': '86400',
    'Vary': 'Origin',
  }
}

function authorized(request, env) {
  const token = env.API_TOKEN
  return Boolean(token && request.headers.get('Authorization') === `Bearer ${token}`)
}

function sourceList(env) {
  try {
    const value = JSON.parse(env.FAMICAL_SOURCES_JSON || '[]')
    return Array.isArray(value) ? value : value.sources || []
  } catch {
    throw new Error('FAMICAL_SOURCES_JSON ist kein gültiges JSON.')
  }
}

function decodeXml(value) {
  return value.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, '&')
}

function xmlValues(text, tag) {
  const expression = new RegExp(`<[^>]*:?${tag}[^>]*>([\\s\\S]*?)<\\/[^>]*:?${tag}\\s*>`, 'gi')
  const values = []
  let match
  while ((match = expression.exec(text))) values.push(decodeXml(match[1].trim()))
  return values
}

function caldavHeaders(source) {
  const headers = { 'Content-Type': 'application/xml; charset=utf-8' }
  if (source.username && source.password) headers.Authorization = `Basic ${btoa(`${source.username}:${source.password}`)}`
  return headers
}

async function fetchCalDav(source) {
  const base = source.url || 'https://caldav.icloud.com/'
  const headers = caldavHeaders(source)
  const propfind = `<?xml version="1.0"?><d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop><d:current-user-principal/><c:calendar-home-set/></d:prop></d:propfind>`
  const request = async (target, method, body, extraHeaders = {}) => {
    const response = await fetch(target, { method, body, headers: { ...headers, ...extraHeaders } })
    if (!response.ok) throw new Error(`CalDAV replied with HTTP ${response.status}`)
    return response.text()
  }
  let xml = await request(base, 'PROPFIND', propfind, { Depth: '0' })
  let home = xmlValues(xml, 'calendar-home-set')[0]
  if (!home) {
    const principal = xmlValues(xml, 'href')[0]
    if (!principal) throw new Error('CalDAV principal was not found.')
    xml = await request(new URL(principal, base).toString(), 'PROPFIND', propfind, { Depth: '0' })
    home = xmlValues(xml, 'calendar-home-set')[0]
  }
  if (!home) throw new Error('CalDAV calendar-home-set was not found.')
  const homeUrl = new URL(xmlValues(home, 'href')[0] || home, base).toString()
  const listing = await request(homeUrl, 'PROPFIND', `<?xml version="1.0"?><d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop><d:resourcetype/><d:displayname/></d:prop></d:propfind>`, { Depth: '1' })
  const calendars = listing.split(/<[^>]*:?response[^>]*>/i).slice(1).map(item => xmlValues(item, 'href')[0]).filter(Boolean)
  const report = `<?xml version="1.0"?><c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop><d:getetag/><c:calendar-data/></d:prop><c:filter><c:comp-filter name="VCALENDAR"/></c:filter></c:calendar-query>`
  const feeds = []
  for (const href of calendars) {
    const body = await request(new URL(href, homeUrl).toString(), 'REPORT', report, { Depth: '1' })
    feeds.push(...xmlValues(body, 'calendar-data'))
  }
  return feeds.join('\r\n')
}

export default {
  async fetch(request, env) {
    const headers = corsHeaders(request, env)
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
    const url = new URL(request.url)
    if (!url.pathname.startsWith('/api/')) return json({ error: 'Nicht gefunden' }, 404, headers)
    if (!authorized(request, env)) return json({ error: 'Nicht autorisiert' }, 401, headers)

    try {
      if (url.pathname === '/api/calendar' && request.method === 'GET') {
        const index = Number(url.searchParams.get('source'))
        const sources = sourceList(env)
        const source = sources[index]
        if (!Number.isInteger(index) || !source || !source.url) return json({ error: 'Kalenderquelle nicht gefunden' }, 404, headers)
        const target = String(source.url || 'https://caldav.icloud.com/').replace(/^webcal:\/\//i, 'https://')
        const targetUrl = new URL(target)
        if (targetUrl.protocol !== 'https:' || !['icloud.com', 'calendar.google.com', 'outlook.live.com', 'office365.com'].some(domain => targetUrl.hostname === domain || targetUrl.hostname.endsWith(`.${domain}`))) {
          return json({ error: 'Nur konfigurierte HTTPS-Kalenderhosts sind erlaubt.' }, 400, headers)
        }
        const content = source.type === 'caldav'
          ? await fetchCalDav(source)
          : await (async () => {
            const response = await fetch(target, { headers: { Accept: 'text/calendar, application/ics;q=0.9, */*;q=0.5' }, redirect: 'follow' })
            if (!response.ok) throw new Error(`Calendar source returned HTTP ${response.status}`)
            return response.text()
          })()
        return new Response(content, { status: 200, headers: { ...headers, 'Content-Type': 'text/calendar; charset=utf-8', 'Cache-Control': 'no-store' } })
      }

      if (url.pathname === '/api/reminders' && request.method === 'GET') {
        const reminders = await env.FAMILY_DATA.get('reminders', 'json') || []
        return json({ reminders, updatedAt: await env.FAMILY_DATA.get('reminders-updated') }, 200, headers)
      }

      if (url.pathname === '/api/reminders' && request.method === 'POST') {
        let body
        try { body = await request.json() } catch { return json({ error: 'Der Request enthält kein gültiges JSON.' }, 400, headers) }
        const reminders = Array.isArray(body) ? body : body.reminders
        if (!Array.isArray(reminders) || reminders.length > 2000) return json({ error: 'Erwartet wird eine Liste mit höchstens 2000 Erinnerungen.' }, 400, headers)
        const clean = []
        for (const [index, item] of reminders.entries()) {
          if (!item || typeof item.title !== 'string' || item.title.length > 500) return json({ error: `Ungültige Erinnerung an Position ${index}.` }, 400, headers)
          clean.push({
            id: String(item.id || `reminder-${index}`).slice(0, 200),
            title: item.title,
            notes: typeof item.notes === 'string' ? item.notes.slice(0, 3000) : '',
            due: item.due || item.dueDate || null,
            people: Array.isArray(item.people) ? item.people.filter(person => typeof person === 'string').slice(0, 6) : ['all'],
            reminder: true,
          })
        }
        const updatedAt = new Date().toISOString()
        await env.FAMILY_DATA.put('reminders', JSON.stringify(clean))
        await env.FAMILY_DATA.put('reminders-updated', updatedAt)
        return json({ saved: clean.length, updatedAt }, 200, headers)
      }
      return json({ error: 'Nicht gefunden' }, 404, headers)
    } catch (error) {
      return json({ error: error.message || 'Interner Fehler' }, 500, headers)
    }
  },
}
