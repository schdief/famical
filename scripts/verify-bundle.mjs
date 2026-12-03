import { readdir, readFile } from 'node:fs/promises'
import { resolve } from 'node:path'

const root = resolve('dist/assets')
const files = await readdir(root)
const targets = files.filter(file => /\.(js|css)$/.test(file))
if (!targets.length) throw new Error('No compiled JS/CSS files found in dist/assets.')
const forbidden = [/\(\?<=[^)]/, /\(\?<![^)]/, /oklch\s*\(/i, /color-mix\s*\(/i, /@property\b/i, /AbortSignal\.timeout\s*\(/]
const errors = []
for (const file of targets) {
  const content = await readFile(resolve(root, file), 'utf8')
  for (const pattern of forbidden) if (pattern.test(content)) errors.push(`${file} contains ${pattern}`)
}
if (errors.length) throw new Error(`Safari 15 compatibility check failed:\n${errors.join('\n')}`)
console.log(`Safari 15 compatibility verified across ${targets.length} compiled assets.`)
