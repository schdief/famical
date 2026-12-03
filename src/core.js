export const DEFAULT_MEMBERS = [
  { id: 'all', name: 'Alle', color: '#4a8d87', aliases: ['alle', 'familie', 'all'] },
  { id: 'adrian', name: 'Adrian', color: '#e38b61', aliases: ['adrian', 'adri'] },
  { id: 'keno', name: 'Keno', color: '#5686a5', aliases: ['keno'] },
  { id: 'papa', name: 'Papa', color: '#927db0', aliases: ['papa', 'ich', 'me'] },
  { id: 'mama', name: 'Mama', color: '#c86e81', aliases: ['mama', 'frau', 'wife'] },
  { id: 'sienna', name: 'Sienna', color: '#bd9a4c', aliases: ['sienna'] },
]

const DAY_MS = 86400000

export function dateKey(date) {
  const d = new Date(date)
  return [d.getFullYear(), String(d.getMonth() + 1).padStart(2, '0'), String(d.getDate()).padStart(2, '0')].join('-')
}

export function startOfDay(date) {
  const d = new Date(date)
  d.setHours(0, 0, 0, 0)
  return d
}

export function assignPeople(text, members = DEFAULT_MEMBERS, defaults = []) {
  const value = String(text || '').toLocaleLowerCase('de')
  const matches = []
  for (const member of members) {
    const aliases = [member.name, ...(member.aliases || []), member.id]
    if (aliases.some(alias => alias && new RegExp(`(^|[^\\p{L}\\p{N}])${escapeRegExp(alias)}([^\\p{L}\\p{N}]|$)`, 'iu').test(value))) {
      matches.push(member.id)
    }
  }
  if (matches.includes('all')) return ['all']
  if (matches.length) return matches
  const knownDefaults = defaults.filter(id => members.some(member => member.id === id))
  return knownDefaults.length ? knownDefaults : ['all']
}

function escapeRegExp(value) {
  return String(value).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
}

function parseIcsDate(value, params = {}) {
  const raw = value.trim()
  const dateOnly = /^\d{8}$/.test(raw)
  const match = raw.match(/^(\d{4})(\d{2})(\d{2})T?(\d{2})?(\d{2})?(\d{2})?(Z)?$/)
  if (!match) return null
  const [, y, mo, d, h = '0', mi = '0', s = '0', utc] = match
  if (dateOnly) return { date: new Date(Number(y), Number(mo) - 1, Number(d)), allDay: true }
  if (utc) return { date: new Date(Date.UTC(+y, +mo - 1, +d, +h, +mi, +s)), allDay: false }
  const tzid = params.TZID
  if (tzid) {
    const desired = Date.UTC(+y, +mo - 1, +d, +h, +mi, +s)
    let result = new Date(desired)
    for (let i = 0; i < 2; i += 1) {
      const parts = new Intl.DateTimeFormat('en-CA', {
        timeZone: tzid,
        year: 'numeric',
        month: '2-digit',
        day: '2-digit',
        hour: '2-digit',
        minute: '2-digit',
        second: '2-digit',
        hourCycle: 'h23',
      }).formatToParts(result)
      const part = key => Number(parts.find(item => item.type === key).value)
      const represented = Date.UTC(part('year'), part('month') - 1, part('day'), part('hour'), part('minute'), part('second'))
      result = new Date(result.getTime() + desired - represented)
    }
    return { date: result, allDay: false }
  }
  return { date: new Date(+y, +mo - 1, +d, +h, +mi, +s), allDay: false }
}

function unfoldedLines(source) {
  return String(source || '').replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n').reduce((lines, line) => {
    if (/^[ \t]/.test(line) && lines.length) lines[lines.length - 1] += line.slice(1)
    else lines.push(line)
    return lines
  }, [])
}

function readProperty(line) {
  const colon = line.indexOf(':')
  if (colon < 0) return null
  const [name, ...paramParts] = line.slice(0, colon).split(';')
  const params = {}
  for (const part of paramParts) {
    const index = part.indexOf('=')
    if (index >= 0) params[part.slice(0, index).toUpperCase()] = part.slice(index + 1).replace(/^"|"$/g, '')
  }
  return { name: name.toUpperCase(), params, value: line.slice(colon + 1) }
}

function parseComponents(source) {
  const components = []
  let current = null
  for (const line of unfoldedLines(source)) {
    const clean = line.trim()
    if (clean === 'BEGIN:VEVENT' || clean === 'BEGIN:VTODO') {
      current = { type: clean.slice(6), props: {} }
    } else if (clean === 'END:VEVENT' || clean === 'END:VTODO') {
      if (current) components.push(current)
      current = null
    } else if (current) {
      const property = readProperty(clean)
      if (!property) continue
      if (!current.props[property.name]) current.props[property.name] = []
      current.props[property.name].push(property)
    }
  }
  return components
}

function prop(component, name) {
  return (component.props[name] || [])[0]
}

function decodeText(value) {
  return String(value || '').replace(/\\[nN]/g, ' ').replace(/\\,/g, ',').replace(/\\;/g, ';').replace(/\\\\/g, '\\')
}

function eventPeople(title, notes, members, defaults) {
  return assignPeople(`${title} ${notes}`, members, defaults)
}

function recurrenceDates(start, rule, rangeStart, rangeEnd) {
  if (!rule) return [start]
  const options = Object.fromEntries(rule.split(';').map(part => {
    const index = part.indexOf('=')
    return index > -1 ? [part.slice(0, index).toUpperCase(), part.slice(index + 1)] : ['', '']
  }).filter(part => part[0]))
  const freq = options.FREQ
  const interval = Math.max(1, Number(options.INTERVAL || 1))
  const count = Number(options.COUNT || 500)
  const untilProp = options.UNTIL ? parseIcsDate(options.UNTIL) : null
  const weekdays = ['SU', 'MO', 'TU', 'WE', 'TH', 'FR', 'SA']
  const byDay = options.BYDAY ? options.BYDAY.split(',').map(value => {
    const match = value.match(/^(-?\d+)?(SU|MO|TU|WE|TH|FR|SA)$/)
    return match ? { ordinal: match[1] ? Number(match[1]) : null, weekday: match[2] } : null
  }).filter(Boolean) : null
  const byMonthDays = options.BYMONTHDAY ? options.BYMONTHDAY.split(',').map(Number) : [start.getDate()]
  const byMonths = options.BYMONTH ? options.BYMONTH.split(',').map(Number) : [start.getMonth() + 1]
  const ordinalMatches = (date, ordinal) => {
    if (!ordinal) return true
    const lastDate = new Date(date.getFullYear(), date.getMonth() + 1, 0).getDate()
    if (ordinal > 0) return Math.ceil(date.getDate() / 7) === ordinal
    return -Math.floor((lastDate - date.getDate()) / 7) - 1 === ordinal
  }
  const dates = []
  const cursor = new Date(start)
  let iteration = 0
  const limit = new Date(rangeEnd)
  limit.setDate(limit.getDate() + 1)
  const startDay = start.getDay()
  while (cursor <= limit && iteration < count && dates.length < 500) {
    const diffDays = Math.floor((startOfDay(cursor) - startOfDay(start)) / DAY_MS)
    const diffMonths = (cursor.getFullYear() - start.getFullYear()) * 12 + cursor.getMonth() - start.getMonth()
    const diffYears = cursor.getFullYear() - start.getFullYear()
    let matches = false
    if (freq === 'DAILY') matches = diffDays >= 0 && diffDays % interval === 0 && (!byDay || byDay.some(day => day.weekday === weekdays[cursor.getDay()]))
    if (freq === 'WEEKLY') {
      const week = Math.floor((diffDays + startDay) / 7)
      matches = week >= 0 && week % interval === 0 && (byDay ? byDay.some(day => day.weekday === weekdays[cursor.getDay()]) : cursor.getDay() === startDay)
    }
    if (freq === 'MONTHLY') {
      const monthDays = byMonthDays.some(day => day > 0 ? cursor.getDate() === day : cursor.getDate() === new Date(cursor.getFullYear(), cursor.getMonth() + 1, 0).getDate() + day + 1)
      const weekdaysMatch = byDay?.some(day => day.weekday === weekdays[cursor.getDay()] && ordinalMatches(cursor, day.ordinal))
      const defaultMonthDay = cursor.getDate() === start.getDate()
      matches = diffMonths >= 0 && diffMonths % interval === 0
        && (byDay ? weekdaysMatch : (options.BYMONTHDAY ? true : defaultMonthDay))
        && (options.BYMONTHDAY ? monthDays : true)
    }
    if (freq === 'YEARLY') {
      const monthDays = byMonthDays.some(day => day > 0 ? cursor.getDate() === day : cursor.getDate() === new Date(cursor.getFullYear(), cursor.getMonth() + 1, 0).getDate() + day + 1)
      const weekdaysMatch = byDay?.some(day => day.weekday === weekdays[cursor.getDay()] && ordinalMatches(cursor, day.ordinal))
      const defaultMonthDay = cursor.getDate() === start.getDate()
      matches = diffYears >= 0 && diffYears % interval === 0 && byMonths.includes(cursor.getMonth() + 1)
        && (byDay ? weekdaysMatch : (options.BYMONTHDAY ? true : defaultMonthDay))
        && (options.BYMONTHDAY ? monthDays : true)
    }
    if (matches && (!untilProp || cursor <= untilProp.date)) {
      iteration += 1
      if (cursor >= rangeStart && cursor <= rangeEnd) dates.push(new Date(cursor))
    }
    cursor.setDate(cursor.getDate() + 1)
  }
  return dates
}

function parseComponent(component, members, defaults, rangeStart, rangeEnd, excluded) {
  const p = component.props
  const uid = decodeText(prop(component, 'UID')?.value || '')
  const title = decodeText(prop(component, component.type === 'VTODO' ? 'SUMMARY' : 'SUMMARY')?.value || (component.type === 'VTODO' ? 'Erinnerung' : 'Ohne Titel'))
  const notes = decodeText([...(p.DESCRIPTION || []), ...(p.CATEGORIES || [])].map(item => item.value).join(' '))
  const completed = Boolean(prop(component, 'COMPLETED')) || prop(component, 'STATUS')?.value === 'COMPLETED'
  if (component.type === 'VTODO' && completed) return []
  const startProp = component.type === 'VTODO' ? prop(component, 'DUE') || prop(component, 'DTSTART') : prop(component, 'DTSTART')
  const endProp = component.type === 'VTODO' ? startProp : prop(component, 'DTEND') || startProp
  if (!startProp) return []
  const startParsed = parseIcsDate(startProp.value, startProp.params)
  const endParsed = endProp && parseIcsDate(endProp.value, endProp.params)
  if (!startParsed) return []
  const start = startParsed.date
  const end = endParsed ? endParsed.date : new Date(start.getTime() + 3600000)
  if (component.type === 'VTODO') {
    return [{ id: `${uid || title}-${dateKey(start)}`, uid, title, notes, start, end: start, allDay: startParsed.allDay, people: eventPeople(title, notes, members, defaults), reminder: true, done: false }]
  }
  const excludedDates = (p.EXDATE || []).flatMap(item => item.value.split(',').map(value => parseIcsDate(value, item.params)?.date).filter(Boolean))
  const dates = recurrenceDates(start, prop(component, 'RRULE')?.value, rangeStart, rangeEnd)
  return dates.filter(date => !excluded.has(`${uid}|${date.toISOString()}`) && !excludedDates.some(exdate => dateKey(exdate) === dateKey(date) && exdate.getHours() === date.getHours()))
    .map(date => {
      const duration = Math.max(0, end.getTime() - start.getTime())
      return {
        id: `${uid || title}-${date.toISOString()}`,
        uid,
        title,
        notes,
        start: date,
        end: new Date(date.getTime() + duration),
        allDay: startParsed.allDay,
        people: eventPeople(title, notes, members, defaults),
        reminder: false,
      }
    })
    .filter(item => item.end >= rangeStart && item.start <= rangeEnd)
}

export function parseIcs(source, options = {}) {
  const members = options.members || DEFAULT_MEMBERS
  const defaults = options.defaultPeople || []
  const rangeStart = options.rangeStart ? new Date(options.rangeStart) : new Date(0)
  const rangeEnd = options.rangeEnd ? new Date(options.rangeEnd) : new Date('2100-01-01T00:00:00')
  const components = parseComponents(source)
  const excluded = new Set(components.filter(c => c.type === 'VEVENT' && prop(c, 'RECURRENCE-ID')).map(c => {
    const rid = prop(c, 'RECURRENCE-ID')
    return `${prop(c, 'UID')?.value || ''}|${parseIcsDate(rid.value, rid.params)?.date.toISOString() || ''}`
  }))
  return components.flatMap(component => parseComponent(component, members, defaults, rangeStart, rangeEnd, excluded))
}

export function createDemoData(now = new Date(), members = DEFAULT_MEMBERS) {
  const base = startOfDay(now)
  const at = (offset, hour, minute = 0) => {
    const value = new Date(base)
    value.setDate(value.getDate() + offset)
    value.setHours(hour, minute, 0, 0)
    return value
  }
  const people = id => members.some(member => member.id === id) ? [id] : ['all']
  const event = (id, offset, hour, minute, duration, title, ids, extra = {}) => {
    const start = at(offset, hour, minute)
    const end = at(offset, hour, minute + duration)
    if (extra.allDay) end.setDate(end.getDate() + 1)
    return { id, title, start, end, people: ids, allDay: false, ...extra }
  }
  return [
    event('breakfast', 0, 7, 30, 45, 'Gemeinsames Frühstück', people('all')),
    event('school-adrian', 0, 8, 15, 60, 'Schule', people('adrian')),
    event('kita-keno', 0, 8, 30, 45, 'Kita bringen', people('keno')),
    event('doctor', 0, 15, 0, 45, 'Kinderarzt', ['adrian', 'sienna']),
    event('dinner', 0, 19, 30, 45, 'Abendessen', people('all')),
    event('swimming', 1, 16, 0, 60, 'Schwimmkurs', ['adrian', 'keno']),
    event('garden', 2, 11, 0, 90, 'Garten & Grillen', ['papa', 'mama']),
    event('family-outing', 3, 10, 0, 120, 'Ausflug in den Zoo', people('all')),
    event('music', 4, 17, 0, 45, 'Musikschule', people('sienna')),
    event('birthday', 5, 0, 0, 0, 'Oma hat Geburtstag', people('all'), { allDay: true }),
    event('pickup', 6, 14, 30, 30, 'Abholen & Spielplatz', ['adrian', 'papa', 'sienna']),
    { ...event('reminder-today', 0, 18, 0, 0, 'Brot für morgen kaufen', people('papa')), reminder: true },
    { ...event('reminder-overdue', -1, 12, 0, 0, 'Turnbeutel einpacken', people('adrian')), reminder: true },
    { ...event('reminder-later', 2, 9, 0, 0, 'Impfpass mitnehmen', people('sienna')), reminder: true },
  ]
}

export function visibleDates(range, anchor = new Date()) {
  const today = startOfDay(anchor)
  if (range === 'week') {
    const monday = new Date(today)
    monday.setDate(today.getDate() - ((today.getDay() + 6) % 7))
    return Array.from({ length: 7 }, (_, index) => {
      const date = new Date(monday)
      date.setDate(monday.getDate() + index)
      return date
    })
  }
  const count = range === '3' ? 3 : 7
  return Array.from({ length: count }, (_, index) => {
    const date = new Date(today)
    date.setDate(today.getDate() + index)
    return date
  })
}
