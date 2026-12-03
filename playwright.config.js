import { defineConfig } from '@playwright/test'

export default defineConfig({
  testDir: './tests/e2e',
  use: {
    baseURL: 'http://127.0.0.1:4173/famical/',
    viewport: { width: 1024, height: 768 },
    browserName: 'chromium',
  },
  webServer: {
    command: 'npm run preview -- --host 127.0.0.1',
    url: 'http://127.0.0.1:4173/famical/',
    reuseExistingServer: !process.env.CI,
    timeout: 30000,
  },
  reporter: 'list',
})
