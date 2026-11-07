import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// El proxy manda /api al Phoenix (puerto 4000), así no hace falta CORS en el backend.
export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    proxy: {
      '/api': 'http://localhost:4000',
    },
  },
})
