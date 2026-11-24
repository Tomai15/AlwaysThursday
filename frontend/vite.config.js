import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// El proxy manda /api al balanceador, así no hace falta CORS en el backend.
// URL_BALANCEADOR la define docker-compose.yml (http://balanceador:4000, por el nombre del servicio).
// Fuera de Docker no está definida y se usa localhost:4000, donde Docker publica el balanceador.
const urlBalanceador = process.env.URL_BALANCEADOR || 'http://localhost:4000'

// VITE_POLLING=true solo en Docker: con el código montado desde Windows, el contenedor no se entera
// de los cambios en los archivos, así que Vite los revisa cada tanto (polling) para recargar la página.
const usarPolling = process.env.VITE_POLLING === 'true'

export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    proxy: {
      '/api': urlBalanceador,
    },
    watch: {
      usePolling: usarPolling,
    },
  },
})
