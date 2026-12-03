import { defineConfig } from 'vite'
import { VitePWA } from 'vite-plugin-pwa'

const version = process.env.npm_package_version || '0.1.0'
const buildSha = (process.env.GITHUB_SHA || 'dev').slice(0, 7)

export default defineConfig({
  base: '/famical/',
  define: {
    __APP_VERSION__: JSON.stringify(version),
    __BUILD_SHA__: JSON.stringify(buildSha),
  },
  build: {
    target: ['es2019', 'safari13'],
  },
  plugins: [
    VitePWA({
      registerType: 'prompt',
      includeAssets: ['icons/icon-180.png', 'icons/icon.svg'],
      manifest: {
        id: '/famical/',
        name: 'Famical — Familienkalender',
        short_name: 'Famical',
        description: 'Der Familienkalender für euren Alltag.',
        lang: 'de',
        start_url: '/famical/',
        scope: '/famical/',
        display: 'standalone',
        orientation: 'any',
        background_color: '#f4f3ee',
        theme_color: '#172b35',
        icons: [
          { src: 'icons/icon-192.png', sizes: '192x192', type: 'image/png' },
          { src: 'icons/icon-512.png', sizes: '512x512', type: 'image/png' },
        ],
      },
      workbox: {
        globPatterns: ['**/*.{js,css,html,svg,png,json,webmanifest}'],
        navigateFallback: 'index.html',
        cleanupOutdatedCaches: true,
      },
      devOptions: { enabled: false },
    }),
  ],
})
