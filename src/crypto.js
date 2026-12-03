const encoder = new TextEncoder()
const decoder = new TextDecoder()

function toBase64(bytes) {
  let binary = ''
  for (let i = 0; i < bytes.length; i += 1) binary += String.fromCharCode(bytes[i])
  return btoa(binary)
}

function fromBase64(value) {
  const binary = atob(value)
  const bytes = new Uint8Array(binary.length)
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i)
  return bytes
}

async function deriveKey(passphrase, salt, cryptoApi = globalThis.crypto) {
  const material = await cryptoApi.subtle.importKey('raw', encoder.encode(passphrase), 'PBKDF2', false, ['deriveKey'])
  return cryptoApi.subtle.deriveKey(
    { name: 'PBKDF2', salt, iterations: 210000, hash: 'SHA-256' },
    material,
    { name: 'AES-GCM', length: 256 },
    false,
    ['encrypt', 'decrypt'],
  )
}

export async function encryptPayload(payload, passphrase, cryptoApi = globalThis.crypto) {
  if (!passphrase) throw new Error('Ein Passwort ist erforderlich.')
  const salt = cryptoApi.getRandomValues(new Uint8Array(16))
  const iv = cryptoApi.getRandomValues(new Uint8Array(12))
  const key = await deriveKey(passphrase, salt, cryptoApi)
  const ciphertext = await cryptoApi.subtle.encrypt({ name: 'AES-GCM', iv }, key, encoder.encode(JSON.stringify(payload)))
  return { version: 1, algorithm: 'AES-256-GCM', kdf: 'PBKDF2-SHA256', iterations: 210000, salt: toBase64(salt), iv: toBase64(iv), ciphertext: toBase64(new Uint8Array(ciphertext)) }
}

export async function decryptPayload(envelope, passphrase, cryptoApi = globalThis.crypto) {
  if (!passphrase) throw new Error('Das lokale Passwort fehlt.')
  if (!envelope || envelope.version !== 1 || envelope.algorithm !== 'AES-256-GCM') throw new Error('Das verschlüsselte Kalenderformat wird nicht unterstützt.')
  const key = await deriveKey(passphrase, fromBase64(envelope.salt), cryptoApi)
  const clear = await cryptoApi.subtle.decrypt({ name: 'AES-GCM', iv: fromBase64(envelope.iv) }, key, fromBase64(envelope.ciphertext))
  return JSON.parse(decoder.decode(clear))
}
