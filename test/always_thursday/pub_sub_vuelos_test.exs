defmodule AlwaysThursday.PubSubVuelosTest do
  use ExUnit.Case

  alias AlwaysThursday.Usuario.Usuario
  alias AlwaysThursday.HordeUsuarioSupervisor
  alias AlwaysThursday.HordeInteresVueloSupervisor

  # La app ya levanta el árbol completo; cada test usa rutas únicas para no pisarse.
  setup do
    numero_unico = System.unique_integer([:positive])

    {:ok, usuario_id} =
      HordeUsuarioSupervisor.start_usuario("usuario-#{numero_unico}@test.local")

    %{
      numero_unico: numero_unico,
      usuario_id: usuario_id,
      origen: "ORI#{numero_unico}",
      destino: "DES#{numero_unico}"
    }
  end

  # Si no se pasa destino, usa el de la ruta del test.
  defp crear_vuelo(contexto, fecha_salida, destino \\ nil) do
    destino_del_vuelo =
      if destino == nil do
        contexto.destino
      else
        destino
      end

    {:ok, vuelo_id} =
      AlwaysThursday.HordeVueloSupervisor.start_vuelo(%{
        vuelo_nombre: "AT#{contexto.numero_unico}",
        vuelo_avion: "A320",
        vuelo_origen: contexto.origen,
        vuelo_destino: destino_del_vuelo,
        vuelo_fecha_salida: fecha_salida,
        vuelo_fecha_llegada: fecha_salida,
        vuelo_hora_salida: ~T[10:00:00],
        vuelo_hora_llegada: ~T[22:00:00],
        vuelo_asiento_ventana: 10,
        vuelo_asiento_pasillo: 10,
        vuelo_asiento_centro: 10,
        vuelo_tiempo_oferta_minutos: 30
      })

    # El call se atiende después del handle_continue: cuando vuelve, el broadcast ya se hizo.
    {:ok, vuelo} = AlwaysThursday.obtener_vuelo(vuelo_id)
    vuelo
  end

  defp crear_interes(contexto, fecha, mes) do
    {:ok, pid_interes} =
      HordeInteresVueloSupervisor.start_interes_vuelo(%{
        interes_vuelo_id:
          "interes-#{contexto.numero_unico}-#{System.unique_integer([:positive])}",
        usuario_id: contexto.usuario_id,
        fecha_interes: fecha,
        mes_interes: mes,
        lugar_origen: contexto.origen,
        lugar_destino: contexto.destino
      })

    sincronizar(pid_interes)
    pid_interes
  end

  # :sys.get_state se encola detrás de lo que ya está en el mailbox (escaneo, broadcasts).
  defp sincronizar(pid) do
    :sys.get_state(pid)
  end

  defp ids_notificados(usuario_id) do
    vuelos_coincidentes = Usuario.obtener_vuelos_coincidentes(usuario_id)

    Enum.map(vuelos_coincidentes, fn vuelo ->
      vuelo.vuelo_id
    end)
  end

  test "un vuelo nuevo notifica a un interés existente", contexto do
    interes = crear_interes(contexto, nil, {2026, 3})
    vuelo = crear_vuelo(contexto, ~D[2026-03-15])
    sincronizar(interes)

    assert ids_notificados(contexto.usuario_id) == [vuelo.vuelo_id]
  end

  test "un interés nuevo encuentra un vuelo existente", contexto do
    vuelo = crear_vuelo(contexto, ~D[2026-03-15])
    crear_interes(contexto, ~D[2026-03-15], nil)

    assert ids_notificados(contexto.usuario_id) == [vuelo.vuelo_id]
  end

  test "no notifica vuelos de otra ruta, otro día u otro mes", contexto do
    interes = crear_interes(contexto, ~D[2026-03-15], {2026, 3})
    crear_vuelo(contexto, ~D[2026-03-15], "OTRO#{contexto.numero_unico}")
    crear_vuelo(contexto, ~D[2026-03-16])
    crear_vuelo(contexto, ~D[2026-04-15])
    sincronizar(interes)

    assert ids_notificados(contexto.usuario_id) == []
  end

  test "no notifica dos veces el mismo vuelo", contexto do
    vuelo = crear_vuelo(contexto, ~D[2026-03-15])
    interes = crear_interes(contexto, nil, {2026, 3})

    # Simula que el vuelo llega también por el tópico después del escaneo.
    send(interes, {:vuelo_creado, vuelo})
    sincronizar(interes)

    assert ids_notificados(contexto.usuario_id) == [vuelo.vuelo_id]
  end
end
