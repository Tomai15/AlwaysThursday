defmodule AlwaysThursday.PubSubVuelosTest do
  use ExUnit.Case

  alias AlwaysThursday.Vuelo
  alias AlwaysThursday.Usuario.{Usuario, UsuarioSupervisor}
  alias AlwaysThursday.InteresVuelo.InteresVueloSupervisor

  # La app ya levanta el árbol completo; cada test usa ids y rutas únicas para no pisarse.
  setup do
    n = System.unique_integer([:positive])
    usuario_id = "usuario-#{n}"
    {:ok, _} = UsuarioSupervisor.start_usuario(usuario_id)
    %{n: n, usuario_id: usuario_id, origen: "ORI#{n}", destino: "DES#{n}"}
  end

  defp crear_vuelo(ctx, sufijo, fecha_salida, destino \\ nil) do
    {:ok, pid} =
      Vuelo.Supervisor.start_vuelo(%{
        vuelo_id: "vuelo-#{ctx.n}-#{sufijo}",
        vuelo_nombre: "AT#{ctx.n}",
        vuelo_avion: "A320",
        vuelo_origen: ctx.origen,
        vuelo_destino: destino || ctx.destino,
        vuelo_fecha_salida: fecha_salida,
        vuelo_fecha_llegada: fecha_salida,
        vuelo_hora_salida: ~T[10:00:00],
        vuelo_hora_llegada: ~T[22:00:00],
        vuelo_asiento_ventana: 10,
        vuelo_asiento_pasillo: 10,
        vuelo_asiento_centro: 10
      })

    # El call se atiende después del handle_continue: cuando vuelve, el broadcast ya se hizo.
    GenServer.call(pid, :get_status)
  end

  defp crear_interes(ctx, fecha, mes) do
    {:ok, pid} =
      InteresVueloSupervisor.start_interes_vuelo(%{
        interes_vuelo_id: "interes-#{ctx.n}-#{System.unique_integer([:positive])}",
        usuario_id: ctx.usuario_id,
        fecha_interes: fecha,
        mes_interes: mes,
        lugar_origen: ctx.origen,
        lugar_destino: ctx.destino
      })

    sincronizar(pid)
    pid
  end

  # :sys.get_state se encola detrás de lo que ya está en el mailbox (escaneo, broadcasts).
  defp sincronizar(pid), do: :sys.get_state(pid)

  defp ids_notificados(usuario_id) do
    usuario_id |> Usuario.obtener_vuelos_coincidentes() |> Enum.map(& &1.vuelo_id)
  end

  test "un vuelo nuevo notifica a un interés existente", ctx do
    interes = crear_interes(ctx, nil, {2026, 3})
    vuelo = crear_vuelo(ctx, "a", ~D[2026-03-15])
    sincronizar(interes)

    assert ids_notificados(ctx.usuario_id) == [vuelo.vuelo_id]
  end

  test "un interés nuevo encuentra un vuelo existente", ctx do
    vuelo = crear_vuelo(ctx, "a", ~D[2026-03-15])
    crear_interes(ctx, ~D[2026-03-15], nil)

    assert ids_notificados(ctx.usuario_id) == [vuelo.vuelo_id]
  end

  test "no notifica vuelos de otra ruta, otro día u otro mes", ctx do
    interes = crear_interes(ctx, ~D[2026-03-15], {2026, 3})
    crear_vuelo(ctx, "otra-ruta", ~D[2026-03-15], "OTRO#{ctx.n}")
    crear_vuelo(ctx, "otro-dia", ~D[2026-03-16])
    crear_vuelo(ctx, "otro-mes", ~D[2026-04-15])
    sincronizar(interes)

    assert ids_notificados(ctx.usuario_id) == []
  end

  test "no notifica dos veces el mismo vuelo", ctx do
    vuelo = crear_vuelo(ctx, "a", ~D[2026-03-15])
    interes = crear_interes(ctx, nil, {2026, 3})

    # Simula que el vuelo llega también por el tópico después del escaneo.
    send(interes, {:vuelo_creado, vuelo})
    sincronizar(interes)

    assert ids_notificados(ctx.usuario_id) == [vuelo.vuelo_id]
  end
end
