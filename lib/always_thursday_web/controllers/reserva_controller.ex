defmodule AlwaysThursdayWeb.ReservaController do
  @moduledoc """
  Endpoints de reservas:

    * `POST /api/vuelos/:vuelo_id/reservas` con `{"usuario_id": …}` reserva el vuelo. Responde
      201 con la reserva, 400 si falta el usuario, 404 si el usuario o el vuelo no existen y 409 si
      el usuario ya tiene una reserva en ese vuelo.
    * `POST /api/vuelos/:vuelo_id/reservas/:usuario_id/compra` con
      `{"ventana": n, "pasillo": n, "centro": n, "cualquiera": n}` (los que faltan valen 0) compra
      los asientos. Responde 201 con los asientos asignados, 400 si el pedido es inválido, 404 si
      el vuelo no existe (o ya cerró) y 409 si no hay reserva, ya compró, no hay lugar o el vuelo
      cerró mientras la compra esperaba (se vendió el último asiento).

  Los errores del dominio (409) responden `{"errors": {"motivo": …}}`.
  """
  use Phoenix.Controller, formats: [:json]

  # POST /api/vuelos/:vuelo_id/reservas
  def reservar(conn, parametros) do
    vuelo_id = parametros["vuelo_id"]

    case validar_reserva(parametros) do
      {:ok, usuario_id} ->
        case AlwaysThursday.reservar_vuelo(vuelo_id, usuario_id) do
          :ok ->
            conn_con_estado = put_status(conn, 201)
            json(conn_con_estado, %{vuelo_id: vuelo_id, usuario_id: usuario_id})

          {:error, :usuario_inexistente} ->
            conn_con_estado = put_status(conn, 404)
            json(conn_con_estado, %{errors: %{usuario_id: "no existe"}})

          {:error, :vuelo_inexistente} ->
            conn_con_estado = put_status(conn, 404)
            json(conn_con_estado, %{errors: %{vuelo_id: "no existe"}})

          {:error, :reserva_existente} ->
            conn_con_estado = put_status(conn, 409)
            json(conn_con_estado, %{errors: %{motivo: "ya tenés una reserva en este vuelo"}})

          {:error, :no_disponible} ->
            responder_no_disponible(conn)
        end

      {:error, errores} ->
        conn_con_estado = put_status(conn, 400)
        json(conn_con_estado, %{errors: errores})
    end
  end

  # POST /api/vuelos/:vuelo_id/reservas/:usuario_id/compra
  def comprar(conn, parametros) do
    vuelo_id = parametros["vuelo_id"]
    usuario_id = parametros["usuario_id"]

    case validar_compra(parametros) do
      {:ok, pedido_asientos} ->
        case AlwaysThursday.comprar_asientos(vuelo_id, usuario_id, pedido_asientos) do
          {:ok, asientos_asignados} ->
            compra = %{
              vuelo_id: vuelo_id,
              usuario_id: usuario_id,
              asientos: asientos_asignados
            }

            conn_con_estado = put_status(conn, 201)
            json(conn_con_estado, compra)

          {:error, :vuelo_inexistente} ->
            conn_con_estado = put_status(conn, 404)
            json(conn_con_estado, %{errors: %{vuelo_id: "no existe"}})

          {:error, :vuelo_cerrado} ->
            conn_con_estado = put_status(conn, 409)
            json(conn_con_estado, %{errors: %{motivo: "el vuelo ya cerró"}})

          {:error, :sin_reserva} ->
            conn_con_estado = put_status(conn, 409)
            json(conn_con_estado, %{errors: %{motivo: "no tenés una reserva en este vuelo"}})

          {:error, :compra_existente} ->
            conn_con_estado = put_status(conn, 409)
            json(conn_con_estado, %{errors: %{motivo: "ya compraste en este vuelo"}})

          # El caso del usuario A de la consigna: la reserva sigue activa y puede volver a elegir.
          {:error, {:sin_lugar, tipos_faltantes}} ->
            conn_con_estado = put_status(conn, 409)

            json(conn_con_estado, %{
              errors: %{
                motivo: "no hay lugar para los asientos pedidos, elegí de nuevo",
                tipos_sin_lugar: tipos_faltantes
              }
            })

          {:error, :no_disponible} ->
            responder_no_disponible(conn)
        end

      {:error, errores} ->
        conn_con_estado = put_status(conn, 400)
        json(conn_con_estado, %{errors: errores})
    end
  end

  # Sin mayoría, restaurando o cerrando: el sistema no puede atender el pedido ahora.
  defp responder_no_disponible(conn) do
    conn_con_estado = put_status(conn, 503)
    json(conn_con_estado, %{errors: %{motivo: "no disponible, reintentá más tarde"}})
  end

  # ---------------------------------------------------------------------------------------------
  # Validación (mismo esquema que en VueloController: se juntan todos los errores)
  # ---------------------------------------------------------------------------------------------

  defp validar_reserva(parametros) do
    case Map.fetch(parametros, "usuario_id") do
      {:ok, usuario_id} ->
        if is_binary(usuario_id) and String.trim(usuario_id) != "" do
          {:ok, usuario_id}
        else
          {:error, %{"usuario_id" => "tiene que ser un texto no vacío"}}
        end

      :error ->
        {:error, %{"usuario_id" => "es obligatorio"}}
    end
  end

  defp validar_compra(parametros) do
    errores = %{}

    {ventana, errores} = leer_cantidad_opcional(parametros, "ventana", errores)
    {pasillo, errores} = leer_cantidad_opcional(parametros, "pasillo", errores)
    {centro, errores} = leer_cantidad_opcional(parametros, "centro", errores)
    {cualquiera, errores} = leer_cantidad_opcional(parametros, "cualquiera", errores)

    # Regla de negocio: solo se revisa si las cuatro cantidades se pudieron leer.
    errores =
      if map_size(errores) == 0 and ventana + pasillo + centro + cualquiera == 0 do
        Map.put(errores, "asientos", "hay que pedir al menos un asiento")
      else
        errores
      end

    if map_size(errores) == 0 do
      pedido_asientos = %{
        ventana: ventana,
        pasillo: pasillo,
        centro: centro,
        cualquiera: cualquiera
      }

      {:ok, pedido_asientos}
    else
      {:error, errores}
    end
  end

  # Si el campo no viene, vale 0.
  defp leer_cantidad_opcional(parametros, nombre_campo, errores) do
    case Map.fetch(parametros, nombre_campo) do
      {:ok, valor} ->
        if is_integer(valor) and valor >= 0 do
          {valor, errores}
        else
          {nil,
           Map.put(errores, nombre_campo, "tiene que ser un número entero mayor o igual a 0")}
        end

      :error ->
        {0, errores}
    end
  end
end
