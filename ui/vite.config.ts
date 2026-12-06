import { defineConfig } from 'vitest/config'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'

export default defineConfig({
  plugins: [react(), tailwindcss()],
  server: {
    proxy: {
      '/api': 'http://localhost:9090',
      '/healthz': 'http://localhost:9090',
      '/readyz': 'http://localhost:9090',
      '/metrics': 'http://localhost:9090',
    },
  },
  test: {
    coverage: {
      provider: 'v8',
      reporter: ['text-summary', 'json-summary', 'html'],
      reportsDirectory: 'coverage',
      // Every src file counts, so untested files show up as uncovered;
      // tests, type declarations and the app entry are excluded.
      include: ['src/**/*.{ts,tsx}'],
      exclude: ['**/*.test.{ts,tsx}', '**/*.d.ts', 'src/main.tsx'],
    },
  },
})
