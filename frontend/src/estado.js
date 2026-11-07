import { useEffect, useState } from 'react'

// Estado que sobrevive a recargar la página. La API no tiene login ni listados, así que la
// sesión, las alertas creadas y los viajes se recuerdan en el navegador.
export function useEstadoGuardado(clave, valorInicial) {
  const [valor, setValor] = useState(() => {
    try {
      const guardado = localStorage.getItem(clave)
      return guardado ? JSON.parse(guardado) : valorInicial
    } catch {
      return valorInicial
    }
  })

  useEffect(() => {
    try {
      localStorage.setItem(clave, JSON.stringify(valor))
    } catch {
      // sin storage disponible: se pierde al recargar
    }
  }, [clave, valor])

  return [valor, setValor]
}

// Re-renderiza cada `milisegundos` (para cuentas regresivas).
export function useAhora(milisegundos = 1000) {
  const [ahora, setAhora] = useState(() => Date.now())
  useEffect(() => {
    const intervalo = setInterval(() => setAhora(Date.now()), milisegundos)
    return () => clearInterval(intervalo)
  }, [milisegundos])
  return ahora
}
