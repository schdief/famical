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
      minOSVersion: '15.0'
    }
  })
  .filter(Boolean)
  .sort((a, b) => Date.parse(b.date) - Date.parse(a.date))

const app = {
  name: 'Famical',
  bundleIdentifier: 'io.github.schdief.famical',
  developerName: 'schdief',
  subtitle: 'Familienkalender & Erinnerungen direkt aus Apple Kalender',
  localizedDescription: 'Famical zeigt die kommenden Tage für die ganze Familie (Alle, Adrian, Keno, Papa, Mama, Sienna) direkt aus deinen Apple-Kalendern und Erinnerungen an – mit Spalten-, Personen- und Zeitleisten-Ansicht.',
  iconURL: 'https://schdief.github.io/famical/icons/icon-512.png',
  tintColor: '#2F6F5E',
  category: 'utilities',
  beta: false,
  versions,
  appPermissions: {
    entitlements: [],
    privacy: {
      NSCalendarsUsageDescription: 'Famical zeigt deine Apple-Kalendertermine auf dem Familien-iPad an.',
      NSRemindersUsageDescription: 'Famical zeigt deine Apple-Erinnerungen an und kann sie auf dem iPad abhaken.',
      NSCalendarsFullAccessUsageDescription: 'Famical benötigt Kalenderzugriff, um Termine aller ausgewählten Kalender anzuzeigen.',
      NSRemindersFullAccessUsageDescription: 'Famical benötigt Erinnerungszugriff, um ausgewählte Listen anzuzeigen und Erinnerungen abzuhaken.',
      NSLocationWhenInUseUsageDescription: 'Famical verwendet deinen aktuellen Standort, um den Wetterbericht in den Kalender einzublenden.',
      NSLocalNetworkUsageDescription: 'Famical fragt optional den Status deiner lokalen Wolfmon-Wärmepumpen-Überwachung im Heimnetz ab.'
    }
  }
}

if (versions.length > 0) {
  const latest = versions[0]
  Object.assign(app, {
    version: latest.version,
    versionDate: latest.date,
    versionDescription: latest.localizedDescription,
    downloadURL: latest.downloadURL,
    size: latest.size
  })
}

const source = {
  name: 'Famical',
  identifier: 'io.github.schdief.famical.source',
  subtitle: 'Familienkalender & Erinnerungen für das iPad',
  description: 'Offizielle Famical-Quelle für SideStore und AltStore Classic.',
  website: 'https://schdief.github.io/famical/',
  iconURL: 'https://schdief.github.io/famical/icons/icon-512.png',
  tintColor: '#2F6F5E',
  apps: [app],
  news: []
}

await writeFile(outputPath, `${JSON.stringify(source, null, 2)}\n`)
