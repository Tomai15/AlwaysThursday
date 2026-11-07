import { useEffect, useState } from 'react'
import {
  Badge,
  Button,
  Card,
  Container,
  Grid,
  Group,
  NumberInput,
  Progress,
  SimpleGrid,
  Stack,
  Table,
  Text,
  TextInput,
  Title,
} from '@mantine/core'
import { notifications } from '@mantine/notifications'
import { llamarApi } from '../api.js'
import { useAhora, useEstadoGuardado } from '../estado.js'
import { asientosLibres, cuentaRegresiva, fechaCorta, horaCorta } from '../formato.js'

const SIN_AUTOCOMPLETAR = { 'data-lpignore': 'true', 'data-1p-ignore': true, autoComplete: 'off' }

const VUELO_VACIO = {
  vuelo_nombre: '',
  vuelo_avion: 'Airbus A320',
  vuelo_origen: '',
  vuelo_destino: '',
  vuelo_fecha_salida: '',
  vuelo_hora_salida: '',
  vuelo_fecha_llegada: '',
  vuelo_hora_llegada: '',
  vuelo_asiento_ventana: 2,
  vuelo_asiento_pasillo: 2,
  vuelo_asiento_centro: 1,
  vuelo_tiempo_oferta_minutos: 10,
}

// La API pide horas HH:MM:SS; el input de hora del navegador da HH:MM.
function conSegundos(hora) {
  return hora && hora.length === 5 ? `${hora}:00` : hora
}

export default function Aerolinea() {
  // Vuelos publicados desde este navegador: { vuelo_id, vuelo (último visto), total, cerrado }
  const [publicados, setPublicados] = useEstadoGuardado('lv_publicados', [])

  useEffect(() => {
    let activo = true
    async function refrescar() {
      const abiertos = publicados.filter((publicado) => !publicado.cerrado)
      if (abiertos.length === 0) return
      const resultados = await Promise.all(
        abiertos.map((publicado) => llamarApi('GET', `/vuelos/${publicado.vuelo_id}`)),
      )
      if (!activo) return
      setPublicados((anterior) =>
        anterior.map((publicado) => {
          const indice = abiertos.findIndex((abierto) => abierto.vuelo_id === publicado.vuelo_id)
          if (indice === -1) return publicado
          const { status, data } = resultados[indice]
          if (status === 200) return { ...publicado, vuelo: data }
          if (status === 404) return { ...publicado, cerrado: true }
          return publicado
        }),
      )
    }
    const intervalo = setInterval(refrescar, 3000)
    return () => {
      activo = false
      clearInterval(intervalo)
    }
  }, [publicados])

  function agregarPublicado(vuelo) {
    setPublicados((anterior) => [
      { vuelo_id: vuelo.vuelo_id, vuelo, total: asientosLibres(vuelo), cerrado: false },
      ...anterior,
    ])
  }

  return (
    <Container size="lg" pt="xl">
      <Grid gutter="xl">
        <Grid.Col span={{ base: 12, md: 5 }}>
          <FormularioVuelo onPublicado={agregarPublicado} />
        </Grid.Col>
        <Grid.Col span={{ base: 12, md: 7 }}>
          <Title order={3} mb="md">Tus vuelos en oferta</Title>
          <TablaPublicados publicados={publicados} />
        </Grid.Col>
      </Grid>
    </Container>
  )
}

function FormularioVuelo({ onPublicado }) {
  const [formulario, setFormulario] = useState(VUELO_VACIO)
  const [errores, setErrores] = useState({})
  const [cargando, setCargando] = useState(false)

  function campo(nombre) {
    return {
      value: formulario[nombre],
      error: errores[nombre],
      onChange: (evento) => {
        const valor = evento && evento.currentTarget ? evento.currentTarget.value : evento
        setFormulario((anterior) => ({ ...anterior, [nombre]: valor }))
      },
    }
  }

  async function publicar(evento) {
    evento.preventDefault()
    setCargando(true)
    setErrores({})
    const cuerpo = {
      ...formulario,
      vuelo_origen: formulario.vuelo_origen.trim().toUpperCase(),
      vuelo_destino: formulario.vuelo_destino.trim().toUpperCase(),
      vuelo_hora_salida: conSegundos(formulario.vuelo_hora_salida),
      vuelo_hora_llegada: conSegundos(formulario.vuelo_hora_llegada),
    }
    const { status, data } = await llamarApi('POST', '/vuelos', cuerpo)
    setCargando(false)
    if (status === 201) {
      onPublicado(data)
      notifications.show({
        color: 'teal',
        title: 'Vuelo publicado',
        message: `${data.vuelo_nombre} ya está en oferta. Avisamos a los interesados.`,
      })
      setFormulario((anterior) => ({ ...anterior, vuelo_nombre: '' }))
    } else if (status === 400) {
      setErrores(data.errors || {})
    } else {
      notifications.show({ color: 'red', title: 'No se pudo publicar', message: 'Probá de nuevo.' })
    }
  }

  return (
    <Card withBorder shadow="sm" padding="lg" component="form" onSubmit={publicar}>
      <Title order={3} mb="md">Publicar un vuelo</Title>
      <Stack gap="sm">
        <SimpleGrid cols={2}>
          <TextInput label="Número de vuelo" placeholder="AR1132" {...campo('vuelo_nombre')} {...SIN_AUTOCOMPLETAR} />
          <TextInput label="Avión" {...campo('vuelo_avion')} {...SIN_AUTOCOMPLETAR} />
          <TextInput label="Origen" placeholder="EZE" {...campo('vuelo_origen')} {...SIN_AUTOCOMPLETAR} />
          <TextInput label="Destino" placeholder="MAD" {...campo('vuelo_destino')} {...SIN_AUTOCOMPLETAR} />
          <TextInput label="Fecha de salida" type="date" {...campo('vuelo_fecha_salida')} {...SIN_AUTOCOMPLETAR} />
          <TextInput label="Hora de salida" type="time" {...campo('vuelo_hora_salida')} {...SIN_AUTOCOMPLETAR} />
          <TextInput label="Fecha de llegada" type="date" {...campo('vuelo_fecha_llegada')} {...SIN_AUTOCOMPLETAR} />
          <TextInput label="Hora de llegada" type="time" {...campo('vuelo_hora_llegada')} {...SIN_AUTOCOMPLETAR} />
        </SimpleGrid>

        <Text size="sm" fw={500} mt="xs">Asientos que ofrecés</Text>
        <SimpleGrid cols={3}>
          <NumberInput label="Ventana" min={0} {...campo('vuelo_asiento_ventana')} />
          <NumberInput label="Pasillo" min={0} {...campo('vuelo_asiento_pasillo')} />
          <NumberInput label="Centro" min={0} {...campo('vuelo_asiento_centro')} />
        </SimpleGrid>
        <NumberInput
          label="Duración de la oferta (minutos)"
          min={1}
          {...campo('vuelo_tiempo_oferta_minutos')}
        />

        <Button type="submit" size="md" mt="sm" loading={cargando}>
          Publicar oferta
        </Button>
      </Stack>
    </Card>
  )
}

function TablaPublicados({ publicados }) {
  const ahora = useAhora()

  if (publicados.length === 0) {
    return (
      <Card withBorder padding="xl">
        <Text c="dimmed" ta="center">Todavía no publicaste vuelos.</Text>
      </Card>
    )
  }

  return (
    <Card withBorder padding={0}>
      <Table verticalSpacing="sm" horizontalSpacing="md">
        <Table.Thead>
          <Table.Tr>
            <Table.Th>Vuelo</Table.Th>
            <Table.Th>Vendidos</Table.Th>
            <Table.Th>Libres (V / P / C)</Table.Th>
            <Table.Th>Estado</Table.Th>
          </Table.Tr>
        </Table.Thead>
        <Table.Tbody>
          {publicados.map(({ vuelo_id, vuelo, total, cerrado }) => {
            const libres = asientosLibres(vuelo)
            const vendidos = total - libres
            const restante = new Date(vuelo.vuelo_fin_oferta).getTime() - ahora
            return (
              <Table.Tr key={vuelo_id}>
                <Table.Td>
                  <Text fw={600}>{vuelo.vuelo_nombre}</Text>
                  <Text size="xs" c="dimmed">
                    {vuelo.vuelo_origen} → {vuelo.vuelo_destino} · {fechaCorta(vuelo.vuelo_fecha_salida)}{' '}
                    {horaCorta(vuelo.vuelo_hora_salida)}
                  </Text>
                </Table.Td>
                <Table.Td miw={120}>
                  <Text size="sm">{cerrado && libres > 0 ? '—' : `${vendidos} / ${total}`}</Text>
                  {!cerrado && <Progress value={total ? (vendidos / total) * 100 : 0} size="sm" mt={4} />}
                </Table.Td>
                <Table.Td>
                  {cerrado ? '—' : `${vuelo.vuelo_asiento_ventana} / ${vuelo.vuelo_asiento_pasillo} / ${vuelo.vuelo_asiento_centro}`}
                </Table.Td>
                <Table.Td>
                  {cerrado ? (
                    <Badge color="gray">Cerrado</Badge>
                  ) : (
                    <Badge color="green" variant="light">
                      En oferta · {cuentaRegresiva(restante)}
                    </Badge>
                  )}
                </Table.Td>
              </Table.Tr>
            )
          })}
        </Table.Tbody>
      </Table>
    </Card>
  )
}
