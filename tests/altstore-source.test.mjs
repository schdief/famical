import assert from 'node:assert/strict'
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { spawnSync } from 'node:child_process'
import test from 'node:test'

const generator = resolve('scripts/generate-altstore-source.mjs')
const plistPath = resolve('ios/Famical/Info.plist')

async function generate(releases) {
  const directory = await mkdtemp(join(tmpdir(), 'famical-source-'))
  try {
    const input = join(directory, 'releases.json')
    const output = join(directory, 'altstore-source.json')
    await writeFile(input, JSON.stringify(releases))
    const result = spawnSync(process.execPath, [generator, input, output], { encoding: 'utf8' })
    assert.equal(result.status, 0, result.stderr)
    return JSON.parse(await readFile(output, 'utf8'))
  } finally {
    await rm(directory, { recursive: true, force: true })
  }
}

test('generates a valid Famical source version from an iOS release asset', async () => {
  const source = await generate([{
    tag_name: 'ios-v1.2.0',
    published_at: '2026-01-02T00:00:00Z',
    body: 'Version: 1.2.0\nBuild: 12',
    assets: [{
      name: 'Famical.ipa',
      browser_download_url: 'https://github.com/schdief/famical/releases/download/ios-v1.2.0/Famical.ipa',
      size: 4096
    }]
  }])

  assert.equal(source.identifier, 'io.github.schdief.famical.source')
  assert.equal(source.description, 'Offizielle Famical-Quelle für SideStore und AltStore Classic.')
  assert.equal(source.website, 'https://schdief.github.io/famical/')
  assert.equal(source.iconURL, 'https://schdief.github.io/famical/icons/icon-512.png')
  assert.equal(source.tintColor, '#2F6F5E')
  assert.deepEqual(source.news, [])
  assert.equal(source.apps[0].bundleIdentifier, 'io.github.schdief.famical')
  assert.equal(source.apps[0].localizedDescription, 'Famical zeigt die kommenden Tage für die ganze Familie (Alle, Adrian, Keno, Papa, Mama, Sienna) direkt aus deinen Apple-Kalendern und Erinnerungen an – mit Spalten-, Personen- und Zeitleisten-Ansicht.')
  assert.equal(source.apps[0].category, 'utilities')
  assert.equal(source.apps[0].beta, false)
  assert.equal(source.apps[0].versions[0].version, '1.2.0')
  assert.equal(source.apps[0].versions[0].buildVersion, '12')
  assert.equal(source.apps[0].versions[0].size, 4096)
  assert.equal(source.apps[0].versions[0].minOSVersion, '15.0')
  assert.equal(source.apps[0].versions[0].appPermissions, undefined)
  assert.equal(source.apps[0].version, source.apps[0].versions[0].version)
  assert.equal(source.apps[0].versionDate, source.apps[0].versions[0].date)
  assert.equal(source.apps[0].versionDescription, source.apps[0].versions[0].localizedDescription)
  assert.equal(source.apps[0].downloadURL, source.apps[0].versions[0].downloadURL)
  assert.equal(source.apps[0].size, source.apps[0].versions[0].size)

  const plist = await readFile(plistPath, 'utf8')
  const plistPrivacy = Object.fromEntries([...plist.matchAll(/<key>([^<]*UsageDescription)<\/key>\s*<string>([^<]*)<\/string>/g)]
    .map(([, key, value]) => [key, value]))
  assert.deepEqual(source.apps[0].appPermissions.privacy, plistPrivacy)
  assert.equal(typeof source.apps[0].appPermissions.privacy, 'object')
  assert.equal(Array.isArray(source.apps[0].appPermissions.privacy), false)
})

test('generates an empty versions list before the first iOS release', async () => {
  const source = await generate([])
  assert.deepEqual(source.apps[0].versions, [])
  assert.equal(source.apps[0].localizedDescription.length > 0, true)
  assert.equal(source.apps[0].version, undefined)
  assert.deepEqual(Object.keys(source.apps[0].appPermissions.privacy).sort(), [
    'NSCalendarsFullAccessUsageDescription',
    'NSCalendarsUsageDescription',
    'NSLocalNetworkUsageDescription',
    'NSLocationWhenInUseUsageDescription',
    'NSRemindersFullAccessUsageDescription',
    'NSRemindersUsageDescription'
  ])
})
