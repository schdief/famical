import test from 'node:test'
import assert from 'node:assert/strict'
import worker from '../infra/worker/worker.mjs'

function makeEnv() {
  const values = new Map()
  return {
    API_TOKEN: 'test-token',
    CORS_ORIGIN: 'https://schdief.github.io',
    FAMILY_DATA: {
      async put(key, value) { values.set(key, value) },
      async get(key, type) {
        const value = values.get(key)
        if (value === undefined) return null
        return type === 'json' ? JSON.parse(value) : value
      },
    },
  }
}

test('protects reminder endpoints and stores Shortcut payloads in KV', async () => {
  const env = makeEnv()
  const denied = await worker.fetch(new Request('https://worker.example/api/reminders'), env)
  assert.equal(denied.status, 401)

  const saved = await worker.fetch(new Request('https://worker.example/api/reminders', {
    method: 'POST',
    headers: { Authorization: 'Bearer test-token', 'Content-Type': 'application/json' },
    body: JSON.stringify([{ title: 'Turnbeutel einpacken', people: ['adrian'], due: '2026-12-03' }]),
  }), env)
  assert.equal(saved.status, 200)
  assert.equal((await saved.json()).saved, 1)

  const result = await worker.fetch(new Request('https://worker.example/api/reminders', {
    headers: { Authorization: 'Bearer test-token', Origin: 'https://schdief.github.io' },
  }), env)
  assert.equal(result.status, 200)
  assert.equal(result.headers.get('Access-Control-Allow-Origin'), 'https://schdief.github.io')
  assert.deepEqual((await result.json()).reminders[0].people, ['adrian'])
})

test('rejects malformed reminder input', async () => {
  const response = await worker.fetch(new Request('https://worker.example/api/reminders', {
    method: 'POST',
    headers: { Authorization: 'Bearer test-token', 'Content-Type': 'application/json' },
    body: JSON.stringify([{ title: 12 }]),
  }), makeEnv())
  assert.equal(response.status, 400)
})
