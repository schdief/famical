import test from 'node:test'
import assert from 'node:assert/strict'
import { webcrypto } from 'node:crypto'
import { assignPeople, DEFAULT_MEMBERS, parseIcs, visibleDates } from '../src/core.js'
import { decryptPayload, encryptPayload } from '../src/crypto.js'

test('maps multi-person aliases from ordinary labels and tags', () => {
  assert.deepEqual(assignPeople('Adrian + Keno: Fußball', DEFAULT_MEMBERS, ['all']), ['adrian', 'keno'])
  assert.deepEqual(assignPeople('[Papa, Sienna] Kinderarzt', DEFAULT_MEMBERS, ['all']), ['papa', 'sienna'])
  assert.deepEqual(assignPeople('Alle: Ausflug #mama', DEFAULT_MEMBERS, ['papa']), ['all'])
  assert.deepEqual(assignPeople('Elternabend', DEFAULT_MEMBERS, ['mama']), ['mama'])
})

test('parses events, EXDATE, common recurrence and open reminders', () => {
  const source = [
    'BEGIN:VCALENDAR',
    'BEGIN:VEVENT',
    'UID:weekly',
    'SUMMARY:Adrian + Keno: Training',
    'DTSTART;TZID=Europe/Berlin:20261202T160000',
    'DTEND;TZID=Europe/Berlin:20261202T170000',
    'RRULE:FREQ=WEEKLY;BYDAY=WE;COUNT=4',
    'EXDATE;TZID=Europe/Berlin:20261209T160000',
    'END:VEVENT',
    'BEGIN:VTODO',
    'UID:todo1',
    'SUMMARY:#mama Milch kaufen',
    'DUE;VALUE=DATE:20261203',
    'END:VTODO',
    'END:VCALENDAR',
  ].join('\r\n')
  const parsed = parseIcs(source, {
    rangeStart: new Date('2026-12-01T00:00:00'),
    rangeEnd: new Date('2026-12-31T23:59:59'),
  })
  const events = parsed.filter(item => !item.reminder)
  assert.equal(events.length, 3)
  assert.deepEqual(events[0].people, ['adrian', 'keno'])
  assert.equal(parsed.filter(item => item.reminder).length, 1)
  assert.deepEqual(parsed.find(item => item.reminder).people, ['mama'])
  assert.equal(parsed.find(item => item.reminder).allDay, true)
})

test('expands monthly weekday and yearly calendar recurrences', () => {
  const source = [
    'BEGIN:VCALENDAR',
    'BEGIN:VEVENT',
    'UID:first-monday',
    'SUMMARY:Familienrunde',
    'DTSTART:20260105T090000',
    'DTEND:20260105T100000',
    'RRULE:FREQ=MONTHLY;BYDAY=1MO;COUNT=3',
    'END:VEVENT',
    'BEGIN:VEVENT',
    'UID:annual',
    'SUMMARY:Jahrestag',
    'DTSTART:20260115T120000',
    'DTEND:20260115T130000',
    'RRULE:FREQ=YEARLY;COUNT=3',
    'END:VEVENT',
    'END:VCALENDAR',
  ].join('\n')
  const events = parseIcs(source, {
    rangeStart: new Date('2026-01-01T00:00:00'),
    rangeEnd: new Date('2028-12-31T23:59:59'),
  })
  assert.equal(events.filter(item => item.uid === 'first-monday').length, 3)
  assert.equal(events.filter(item => item.uid === 'annual').length, 3)
})

test('encrypts and decrypts calendar data with authenticated AES-GCM', async () => {
  const original = { events: [{ title: 'Privater Termin', people: ['papa'] }] }
  const encrypted = await encryptPayload(original, 'lokales-test-passwort', webcrypto)
  assert.equal(encrypted.algorithm, 'AES-256-GCM')
  assert.deepEqual(await decryptPayload(encrypted, 'lokales-test-passwort', webcrypto), original)
  await assert.rejects(() => decryptPayload(encrypted, 'falsches-passwort', webcrypto))
})

test('creates the selected rolling, short and calendar-week windows', () => {
  const start = new Date(2026, 11, 3, 12)
  assert.equal(visibleDates('7', start).length, 7)
  assert.equal(visibleDates('3', start).length, 3)
  const week = visibleDates('week', start)
  assert.equal(week.length, 7)
  assert.equal(week[0].getDay(), 1)
})
