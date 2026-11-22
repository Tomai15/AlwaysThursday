defmodule AlwaysThursday.UsuarioInteresesTest do
  use ExUnit.Case

  alias AlwaysThursday.Usuario.Usuario
  alias AlwaysThursday.HordeUsuarioSupervisor

  # Igual que en PubSubVuelosTest: rutas únicas por test para no pisarse.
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

  defp agregar_interes(contexto, usuario_id) do
    Usuario.agregar_interes_vuelo(%{
      usuario_id: usuario_id,
      fecha_interes: nil,
      mes_interes: {2026, 3},
      lugar_origen: contexto.origen,
      lugar_destino: contexto.destino
    })
  end

  defp pid_interes(interes_vuelo_id) do
    case Horde.Registry.lookup(AlwaysThursday.HordeInteresVueloRegistry, interes_vuelo_id) do
      [{pid, _datos_registrados}] -> pid
      [] -> nil
    end
  end

  defp ids_intereses(usuario_id) do
    intereses = Usuario.obtener_intereses_vuelos(usuario_id)

    Enum.map(intereses, fn interes ->
      interes.interes_vuelo_id
    end)
  end

  # Reintenta la condición cada 1 ms, hasta 100 veces.
  defp esperar_hasta(condicion, intentos_restantes \\ 100) do
    cond do
      condicion.() ->
        :ok

      intentos_restantes == 0 ->
        flunk("la condición no se cumplió a tiempo")

      true ->
        Process.sleep(1)
        esperar_hasta(condicion, intentos_restantes - 1)
    end
  end

  test "agregar devuelve {:ok, id} y el interés queda registrado", contexto do
    assert {:ok, interes_vuelo_id} = agregar_interes(contexto, contexto.usuario_id)
    assert is_binary(interes_vuelo_id)
    assert is_pid(pid_interes(interes_vuelo_id))
  end

  test "obtener devuelve solo los intereses del usuario", contexto do
    {:ok, otro_usuario_id} =
      HordeUsuarioSupervisor.start_usuario(
        "otro-#{System.unique_integer([:positive])}@test.local"
      )

    {:ok, primer_interes_id} = agregar_interes(contexto, contexto.usuario_id)
    {:ok, segundo_interes_id} = agregar_interes(contexto, contexto.usuario_id)
    {:ok, _interes_ajeno_id} = agregar_interes(contexto, otro_usuario_id)

    assert Enum.sort(ids_intereses(contexto.usuario_id)) ==
             Enum.sort([primer_interes_id, segundo_interes_id])

    [un_interes | _resto] = Usuario.obtener_intereses_vuelos(contexto.usuario_id)

    assert %{
             usuario_id: _,
             lugar_origen: _,
             lugar_destino: _,
             fecha_interes: nil,
             mes_interes: {2026, 3}
           } = un_interes
  end

  test "eliminar termina el interés y desaparece de la consulta", contexto do
    {:ok, interes_vuelo_id} = agregar_interes(contexto, contexto.usuario_id)
    referencia_monitor = Process.monitor(pid_interes(interes_vuelo_id))

    assert :ok =
             Usuario.eliminar_interes_vuelo(%{
               interes_vuelo_id: interes_vuelo_id,
               usuario_id: contexto.usuario_id
             })

    assert_receive {:DOWN, ^referencia_monitor, :process, _pid, _motivo}

    # La baja no es instantánea en el registry (ver Usuario.eliminar_interes_vuelo/1). En Horde,
    # lookup deja de devolverlo apenas muere el proceso, pero select lo muestra hasta que el CRDT
    # procesa la baja: se espera a que desaparezca de la consulta.
    esperar_hasta(fn -> ids_intereses(contexto.usuario_id) == [] end)
    assert pid_interes(interes_vuelo_id) == nil
  end

  test "eliminar un interés ajeno devuelve {:error, :no_encontrado} y no lo toca", contexto do
    {:ok, otro_usuario_id} =
      HordeUsuarioSupervisor.start_usuario(
        "otro-#{System.unique_integer([:positive])}@test.local"
      )

    {:ok, interes_ajeno_id} = agregar_interes(contexto, otro_usuario_id)
    pid_interes_ajeno = pid_interes(interes_ajeno_id)

    assert {:error, :no_encontrado} =
             Usuario.eliminar_interes_vuelo(%{
               interes_vuelo_id: interes_ajeno_id,
               usuario_id: contexto.usuario_id
             })

    assert Process.alive?(pid_interes_ajeno)
    assert ids_intereses(otro_usuario_id) == [interes_ajeno_id]
  end

  test "un interés creado a través del Usuario recibe un vuelo coincidente", contexto do
    {:ok, interes_vuelo_id} = agregar_interes(contexto, contexto.usuario_id)

    {:ok, vuelo_id} =
      AlwaysThursday.HordeVueloSupervisor.start_vuelo(%{
        vuelo_nombre: "AT#{contexto.numero_unico}",
        vuelo_avion: "A320",
        vuelo_origen: contexto.origen,
        vuelo_destino: contexto.destino,
        vuelo_fecha_salida: ~D[2026-03-15],
        vuelo_fecha_llegada: ~D[2026-03-15],
        vuelo_hora_salida: ~T[10:00:00],
        vuelo_hora_llegada: ~T[22:00:00],
        vuelo_asiento_ventana: 10,
        vuelo_asiento_pasillo: 10,
        vuelo_asiento_centro: 10,
        vuelo_tiempo_oferta_minutos: 30
      })

    # El call al vuelo vuelve después de su handle_continue (el broadcast ya se hizo), y
    # :sys.get_state se encola detrás del mensaje que recibió el interés.
    {:ok, _vuelo} = AlwaysThursday.obtener_vuelo(vuelo_id)
    :sys.get_state(pid_interes(interes_vuelo_id))

    vuelos_coincidentes = Usuario.obtener_vuelos_coincidentes(contexto.usuario_id)

    ids_vuelos_coincidentes =
      Enum.map(vuelos_coincidentes, fn vuelo ->
        vuelo.vuelo_id
      end)

    assert ids_vuelos_coincidentes == [vuelo_id]
  end
end
