const MESES = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic']

// "2026-03-15" -> "15 mar 2026"
export function fechaCorta(fechaIso) {
  if (!fechaIso) return ''
  const [anio, mes, dia] = fechaIso.split('-')
  return `${Number(dia)} ${MESES[Number(mes) - 1]} ${anio}`
}

// "2026-03" -> "marzo 2026"
export function mesLargo(mesIso) {
  if (!mesIso) return ''
  const [anio, mes] = mesIso.split('-')
  const fecha = new Date(Number(anio), Number(mes) - 1, 1)
  return fecha.toLocaleDateString('es-AR', { month: 'long', year: 'numeric' })
}

// "22:00:00" -> "22:00"
export function horaCorta(horaIso) {
  return horaIso ? horaIso.slice(0, 5) : ''
}

// milisegundos -> "12:05" o "1:02:05"
export function cuentaRegresiva(milisegundos) {
  const totalSegundos = Math.max(0, Math.floor(milisegundos / 1000))
  const horas = Math.floor(totalSegundos / 3600)
  const minutos = Math.floor((totalSegundos % 3600) / 60)
  const segundos = totalSegundos % 60
  const dosDigitos = (numero) => String(numero).padStart(2, '0')
  return horas > 0
    ? `${horas}:${dosDigitos(minutos)}:${dosDigitos(segundos)}`
    : `${minutos}:${dosDigitos(segundos)}`
}

export function asientosLibres(vuelo) {
  return vuelo.vuelo_asiento_ventana + vuelo.vuelo_asiento_pasillo + vuelo.vuelo_asiento_centro
}

export const NOMBRE_TIPO = { ventana: 'Ventana', pasillo: 'Pasillo', centro: 'Centro', cualquiera: 'Me da igual' }
