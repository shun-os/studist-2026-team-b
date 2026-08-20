import { fileURLToPath, URL } from 'node:url'

import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'

// https://vite.dev/config/
export default defineConfig({
  plugins: [vue()],
  optimizeDeps: {
    exclude: ['sharp', '@xenova/transformers'],
  },
  resolve: {
    alias: {
      '@': fileURLToPath(new URL('./src', import.meta.url)),
    },
  },
  server: {
    host: '127.0.0.1',
    port: 3000,
    strictPort: true,
    watch: {
      ignored: [
        '**/node_modules/**',
        '**/storage/**',
        '**/tmp/**',
        '**/log/**',
        '**/.git/**',
      ],
    },
    proxy: {
      '^/api/.*$': {
        target: 'http://localhost:3001',
        changeOrigin: true,
      },
      '^/rails/.*$': {
        target: 'http://localhost:3001',
        changeOrigin: true,
      },
    },
  },
})
