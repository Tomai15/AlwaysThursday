defmodule AlwaysThursdayWeb.ApiTest do
  @moduledoc """
  Camino feliz de los 5 endpoints. Phoenix.ConnTest arma requests y los pasa por el Endpoint sin
  levantar el servidor HTTP.
  """
  use ExUnit.Case

  import Phoenix.ConnTest

  # Phoenix.ConnTest usa este atributo para saber a qué Endpoint mandar los requests.
  @endpoint AlwaysThursdayWeb.Endpoint

  # Rutas únicas por test para no pisarse con otros tests.
  setup do
    numero_unico = System.unique_integer([:positive])
    %{origen: "ORI#{numero_unico}", destino: "DES#{numero_unico}"}
  end

  defp datos_vuelo_validos(contexto) do
    %{
      "vuelo_nombre" => "AT100",
      "vuelo_avion" => "A320",
      "vuelo_origen" => contexto.origen,
      "vuelo_destino" => contexto.destino,
      "vuelo_fecha_salida" => "2026-03-15",
      "vuelo_fecha_llegada" => "2026-03-16",
      "vuelo_hora_salida" => "22:00:00",
      "vuelo_hora_llegada" => "14:00:00",
      "vuelo_asiento_ventana" => 10,
      "vuelo_asiento_pasillo" => 10,
      "vuelo_asiento_centro" => 10,
      "vuelo_tiempo_oferta_minutos" => 30
    }
  end

  # Un mail distinto por usuario, igual que las rutas, para no pisarse con otros tests.
  defp datos_usuario_validos() do
    %{"mail_usuario" => "usuario-#{System.unique_integer([:positive])}@test.local"}
  end

  defp crear_usuario() do
    respuesta = post(build_conn(), "/api/usuarios", datos_usuario_validos())
    cuerpo = json_response(respuesta, 201)
    cuerpo["usuario_id"]
  end

  test "POST /api/usuarios crea un usuario y devuelve su id" do
    respuesta = post(build_conn(), "/api/usuarios", datos_usuario_validos())
    cuerpo = json_response(respuesta, 201)

    assert is_binary(cuerpo["usuario_id"])
  end

  test "POST /api/vuelos crea un vuelo y devuelve el vuelo creado", contexto do
    respuesta = post(build_conn(), "/api/vuelos", datos_vuelo_validos(contexto))
    cuerpo = json_response(respuesta, 201)

    assert is_binary(cuerpo["vuelo_id"])
    assert cuerpo["vuelo_origen"] == contexto.origen
    assert cuerpo["vuelo_fecha_salida"] == "2026-03-15"
    assert cuerpo["vuelo_hora_salida"] == "22:00:00"
    assert cuerpo["vuelo_asiento_ventana"] == 10
  end

  test "GET /api/vuelos/:vuelo_id devuelve el vuelo", contexto do
    respuesta_creacion = post(build_conn(), "/api/vuelos", datos_vuelo_validos(contexto))
    vuelo_creado = json_response(respuesta_creacion, 201)

    respuesta = get(build_conn(), "/api/vuelos/#{vuelo_creado["vuelo_id"]}")
    cuerpo = json_response(respuesta, 200)

    assert cuerpo == vuelo_creado
  end

  test "POST /api/usuarios/:usuario_id/intereses crea un interés y lo devuelve", contexto do
    usuario_id = crear_usuario()

    datos_interes = %{
      "lugar_origen" => contexto.origen,
      "lugar_destino" => contexto.destino,
      "mes_interes" => "2026-03"
    }

    respuesta = post(build_conn(), "/api/usuarios/#{usuario_id}/intereses", datos_interes)
    cuerpo = json_response(respuesta, 201)

    assert is_binary(cuerpo["interes_vuelo_id"])
    assert cuerpo["usuario_id"] == usuario_id
    assert cuerpo["lugar_origen"] == contexto.origen
    assert cuerpo["mes_interes"] == "2026-03"
    assert cuerpo["fecha_interes"] == nil
  end

  test "GET /api/usuarios/:usuario_id/vuelos_coincidentes devuelve el vuelo que coincidió",
       contexto do
    usuario_id = crear_usuario()

    datos_interes = %{
      "lugar_origen" => contexto.origen,
      "lugar_destino" => contexto.destino,
      "mes_interes" => "2026-03"
    }

    post(build_conn(), "/api/usuarios/#{usuario_id}/intereses", datos_interes)

    respuesta_vuelo = post(build_conn(), "/api/vuelos", datos_vuelo_validos(contexto))
    vuelo_creado = json_response(respuesta_vuelo, 201)

    # El aviso al usuario es asíncrono (pub/sub): se reintenta hasta que llegue.
    vuelos_coincidentes = esperar_vuelos_coincidentes(usuario_id, 1)

    assert vuelos_coincidentes == [vuelo_creado]
  end

  # Pide los vuelos coincidentes cada 1 ms hasta que haya la cantidad esperada (máximo 100 veces).
  defp esperar_vuelos_coincidentes(usuario_id, cantidad_esperada, intentos_restantes \\ 100) do
    respuesta = get(build_conn(), "/api/usuarios/#{usuario_id}/vuelos_coincidentes")
    vuelos = json_response(respuesta, 200)

    cond do
      length(vuelos) == cantidad_esperada ->
        vuelos

      intentos_restantes == 0 ->
        flunk("no llegaron los vuelos coincidentes esperados")

      true ->
        Process.sleep(1)
        esperar_vuelos_coincidentes(usuario_id, cantidad_esperada, intentos_restantes - 1)
    end
  end
end
