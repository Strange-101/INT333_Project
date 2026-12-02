import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

export default defineConfig({
  base: process.env.VITE_BASE_PATH || '/WEB_PORTFOLIO/',
  plugins: [react()],
  server: {
    port: 3000,
  },
})
