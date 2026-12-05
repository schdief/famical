import { readFile, writeFile } from 'node:fs/promises'

const inputPath = process.argv[2]
const outputPath = process.argv[3]
if (!inputPath || !outputPath) {
  throw new Error('Usage: node scripts/generate-altstore-source.mjs <releases.json> <output.json>')
}

const releases = JSON.parse(await readFile(inputPath, 'utf8'))
const versions = releases
  .filter(release => /^ios-v\d/.test(release.tag_name || ''))
  .map(release => {
    const ipa = (release.assets || []).find(asset => asset.name === 'Famical.ipa')
    if (!ipa) return null
    const version = release.tag_name.slice('ios-v'.length)
    const buildVersion = release.body?.match(/Build\s*:\s*(\d+)/i)?.[1] || '1'
    return {
      version,
      buildVersion,
      date: release.published_at || release.created_at,
      localizedDescription: release.body || `Famical ${version} für iPadOS 15 und neuer.`,
      downloadURL: ipa.browser_download_url,
      size: ipa.size,
      minOSVersion: '15.0',
      appPermissions: {
        entitlements: [],
        privacy: [
          { name: 'NSCalendarsUsageDescription', usageDescription: 'Famical zeigt Apple-Kalendertermine lokal auf dem iPad an.' },
          { name: 'NSRemindersUsageDescription', usageDescription: 'Famical zeigt Erinnerungen an und kann sie lokal abhaken.' }
        ]
      }
    }
  })
  .filter(Boolean)
  .sort((a, b) => Date.parse(b.date) - Date.parse(a.date))

const source = {
  name: 'Famical',
  identifier: 'io.github.schdief.famical.source',
  subtitle: 'Familienkalender & Erinnerungen für das iPad',
  apps: [{
    bundleIdentifier: 'io.github.schdief.famical',
    name: 'Famical',
    developerName: 'schdief',
    iconURL: 'https://schdief.github.io/famical/icons/icon-512.png',
    tintColor: '#2F6F5E',
    versions
  }]
}

await writeFile(outputPath, `${JSON.stringify(source, null, 2)}\n`)
