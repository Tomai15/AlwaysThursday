// Llama a la API de Phoenix (vía el proxy de Vite) y devuelve { status, data }.
// No tira error por status 4xx/5xx: la UI muestra lo que respondió el backend.
export async function llamarApi(metodo, ruta, cuerpo) {
  const opciones = { method: metodo, headers: {} }
  if (cuerpo !== undefined) {
    opciones.headers['Content-Type'] = 'application/json'
    opciones.body = JSON.stringify(cuerpo)
  }

  try {
    const respuesta = await fetch(`/api${ruta}`, opciones)
    const texto = await respuesta.text()
    let data
    try {
      data = texto ? JSON.parse(texto) : null
    } catch {
      data = texto
    }
    return { status: respuesta.status, data }
  } catch (error) {
    return { status: 0, data: `No se pudo conectar con el backend: ${error.message}` }
  }
}
