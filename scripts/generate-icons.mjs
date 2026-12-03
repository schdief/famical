import { mkdir, writeFile } from 'node:fs/promises'
import { deflateSync } from 'node:zlib'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../public/icons')
const crcTable = Array.from({ length: 256 }, (_, value) => {
  let crc = value
  for (let bit = 0; bit < 8; bit += 1) crc = (crc & 1) ? (0xedb88320 ^ (crc >>> 1)) : (crc >>> 1)
  return crc >>> 0
})

function crc32(buffer) {
  let crc = 0xffffffff
  for (const byte of buffer) crc = crcTable[(crc ^ byte) & 0xff] ^ (crc >>> 8)
  return (crc ^ 0xffffffff) >>> 0
}

function chunk(type, data) {
  const name = Buffer.from(type)
  const length = Buffer.alloc(4)
  length.writeUInt32BE(data.length)
  const checksum = Buffer.alloc(4)
  checksum.writeUInt32BE(crc32(Buffer.concat([name, data])))
  return Buffer.concat([length, name, data, checksum])
}

function png(size) {
  const pixels = Buffer.alloc(size * size * 4)
  const set = (x, y, color) => {
    if (x < 0 || y < 0 || x >= size || y >= size) return
    const index = (y * size + x) * 4
    pixels[index] = color[0]; pixels[index + 1] = color[1]; pixels[index + 2] = color[2]; pixels[index + 3] = 255
  }
  const rect = (x1, y1, x2, y2, color, radius = 0) => {
    for (let y = y1; y < y2; y += 1) for (let x = x1; x < x2; x += 1) {
      const cx = x < x1 + radius ? x1 + radius : x >= x2 - radius ? x2 - radius - 1 : x
      const cy = y < y1 + radius ? y1 + radius : y >= y2 - radius ? y2 - radius - 1 : y
      if ((x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2) set(x, y, color)
    }
  }
  const navy = [23, 43, 53], cream = [255, 253, 247], coral = [240, 140, 98]
  const teal = [74, 141, 135], gold = [242, 188, 98], purple = [167, 139, 186]
  rect(0, 0, size, size, navy, Math.floor(size * .22))
  rect(size * .18, size * .22, size * .82, size * .82, cream, size * .07)
  rect(size * .18, size * .22, size * .82, size * .4, coral, size * .07)
  rect(size * .18, size * .34, size * .82, size * .4, coral)
  const radius = Math.max(3, size * .04)
  for (let row = 0; row < 2; row += 1) for (let col = 0; col < 3; col += 1) {
    const cx = size * (.34 + col * .16)
    const cy = size * (.51 + row * .15)
    const color = [teal, gold, purple][(row + col) % 3]
    for (let y = Math.floor(cy - radius); y <= cy + radius; y += 1) for (let x = Math.floor(cx - radius); x <= cx + radius; x += 1) {
      if ((x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2) set(x, y, color)
    }
  }
  const scanlines = Buffer.alloc(size * (size * 4 + 1))
  for (let y = 0; y < size; y += 1) pixels.copy(scanlines, y * (size * 4 + 1) + 1, y * size * 4, (y + 1) * size * 4)
  const header = Buffer.alloc(13)
  header.writeUInt32BE(size, 0); header.writeUInt32BE(size, 4)
  header[8] = 8; header[9] = 6
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', header), chunk('IDAT', deflateSync(scanlines)), chunk('IEND', Buffer.alloc(0))])
}

await mkdir(root, { recursive: true })
for (const size of [180, 192, 512]) await writeFile(resolve(root, `icon-${size}.png`), png(size))
