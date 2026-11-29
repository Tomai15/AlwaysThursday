import { useState } from 'react'
import { AppShell, Box, Button, Container, Group, Menu, Text, UnstyledButton } from '@mantine/core'
import { useEstadoGuardado } from './estado.js'
import Ingresar from './paginas/Ingresar.jsx'
import Inicio from './paginas/Inicio.jsx'
import Reserva from './paginas/Reserva.jsx'
import MisViajes from './paginas/MisViajes.jsx'
import Aerolinea from './paginas/Aerolinea.jsx'
import Monitoreo from './paginas/Monitoreo.jsx'

export default function App() {
  const [sesion, setSesion] = useEstadoGuardado('lv_sesion', null)
  // { [usuario_id]: { [vuelo_id]: { vuelo, estado: 'reservado' | 'comprado', asientos } } }
  const [viajesPorUsuario, setViajesPorUsuario] = useEstadoGuardado('lv_viajes', {})
  // { [usuario_id]: [ { origen, destino, fecha, mes } ] }
  const [alertasPorUsuario, setAlertasPorUsuario] = useEstadoGuardado('lv_alertas', {})
  const [pagina, setPagina] = useState({ nombre: 'inicio' })

  const viajes = sesion ? viajesPorUsuario[sesion.usuario_id] || {} : {}
  const alertas = sesion ? alertasPorUsuario[sesion.usuario_id] || [] : []

  function guardarViaje(vuelo, cambios) {
    setViajesPorUsuario((anterior) => {
      const delUsuario = anterior[sesion.usuario_id] || {}
      const actual = delUsuario[vuelo.vuelo_id] || {}
      return {
        ...anterior,
        [sesion.usuario_id]: { ...delUsuario, [vuelo.vuelo_id]: { ...actual, vuelo, ...cambios } },
      }
    })
  }

  function agregarAlerta(alerta) {
    setAlertasPorUsuario((anterior) => ({
      ...anterior,
      [sesion.usuario_id]: [...(anterior[sesion.usuario_id] || []), alerta],
    }))
  }

  function salir() {
    setSesion(null)
    setPagina({ nombre: 'inicio' })
  }

  const enPortal = pagina.nombre === 'aerolinea'

  let contenido
  if (pagina.nombre === 'monitoreo') {
    contenido = <Monitoreo />
  } else if (enPortal) {
    contenido = <Aerolinea />
  } else if (!sesion) {
    contenido = <Ingresar onIngresar={setSesion} />
  } else if (pagina.nombre === 'reserva') {
    contenido = (
      <Reserva
        sesion={sesion}
        vueloInicial={pagina.vuelo}
        viaje={viajes[pagina.vuelo.vuelo_id]}
        guardarViaje={guardarViaje}
        volver={() => setPagina({ nombre: 'inicio' })}
        irAMisViajes={() => setPagina({ nombre: 'viajes' })}
        sesionVencida={salir}
      />
    )
  } else if (pagina.nombre === 'viajes') {
    contenido = (
      <MisViajes
        viajes={viajes}
        irAReservar={(vuelo) => setPagina({ nombre: 'reserva', vuelo })}
        irAOfertas={() => setPagina({ nombre: 'inicio' })}
      />
    )
  } else {
    contenido = (
      <Inicio
        sesion={sesion}
        alertas={alertas}
        agregarAlerta={agregarAlerta}
        viajes={viajes}
        irAReservar={(vuelo) => setPagina({ nombre: 'reserva', vuelo })}
        sesionVencida={salir}
      />
    )
  }

  return (
    <AppShell header={{ height: 64 }} padding={0}>
      <AppShell.Header
        style={{
          background: enPortal
            ? 'linear-gradient(90deg, #1f2937, #374151)'
            : 'linear-gradient(90deg, #3b5bdb, #5c7cfa)',
          borderBottom: 0,
        }}
      >
        <Container size="lg" h="100%">
          <Group h="100%" justify="space-between">
            <UnstyledButton onClick={() => setPagina({ nombre: 'inicio' })}>
              <Group gap={8}>
                <Text size="xl" c="white" fw={800} style={{ letterSpacing: -0.5 }}>
                  ✈ Levantar vuelo
                </Text>
                {enPortal && (
                  <Text size="sm" c="gray.3">· Portal aerolíneas</Text>
                )}
              </Group>
            </UnstyledButton>

            <Group gap="xs">
              <Button variant="subtle" color="white" onClick={() => setPagina({ nombre: 'monitoreo' })}>
                Monitoreo
              </Button>
              {!enPortal && sesion && (
                <>
                  <Button variant="subtle" color="white" onClick={() => setPagina({ nombre: 'inicio' })}>
                    Ofertas
                  </Button>
                  <Button variant="subtle" color="white" onClick={() => setPagina({ nombre: 'viajes' })}>
                    Mis viajes
                  </Button>
                  <Menu position="bottom-end">
                    <Menu.Target>
                      <Button variant="white" color="indigo" radius="xl">
                        {sesion.mail_usuario}
                      </Button>
                    </Menu.Target>
                    <Menu.Dropdown>
                      <Menu.Item onClick={salir}>Cerrar sesión</Menu.Item>
                    </Menu.Dropdown>
                  </Menu>
                </>
              )}
              <Button
                variant={enPortal ? 'white' : 'subtle'}
                color={enPortal ? 'dark' : 'white'}
                onClick={() => setPagina({ nombre: enPortal ? 'inicio' : 'aerolinea' })}
              >
                {enPortal ? 'Ir al sitio de viajeros' : 'Soy aerolínea'}
              </Button>
            </Group>
          </Group>
        </Container>
      </AppShell.Header>

      <AppShell.Main bg="gray.0" style={{ minHeight: '100vh' }}>
        <Box pb="xl">{contenido}</Box>
      </AppShell.Main>
    </AppShell>
  )
}
