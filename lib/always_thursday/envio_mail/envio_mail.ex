defmodule AlwaysThursday.EnvioMail.EnvioMail do
  @moduledoc """
  Manda un mail ya armado. Corre dentro de un `Task` que arranca `EnvioMailSupervisor`.

  El usuario arma el contenido. Para las ofertas la tarea verifica la vigencia antes de cada envío.
  """

  alias AlwaysThursday.EnvioMail.Mailer
  alias AlwaysThursday.Usuario.Usuario

  @espera_antes_de_reintentar_ms 60 * 1000
  @espera_para_confirmar_ms 1_000

  # El supervisor guarda el mail en el child spec y, si el Task termina mal, llama de nuevo a
  # start_link/1 con el mismo mail.
  def start_link(envio) do
    Task.start_link(fn ->
      enviar(envio)
    end)
  end

  def enviar({:oferta, usuario_id, vuelo_id, fin_oferta, mail} = envio) do
    case vigencia_de_oferta(vuelo_id, fin_oferta) do
      :vigente ->
        :ok = enviar(mail)
        confirmar_resultado(usuario_id, vuelo_id, :aceptado)

      :cerrada ->
        confirmar_resultado(usuario_id, vuelo_id, :oferta_cerrada)

      :no_disponible ->
        # Durante una relocalización, el Registry puede perder de vista un vuelo que sigue abierto.
        tiempo_restante = DateTime.diff(fin_oferta, DateTime.utc_now(), :millisecond)
        Process.sleep(max(0, min(tiempo_restante, @espera_antes_de_reintentar_ms)))
        enviar(envio)
    end
  end

  def enviar(%Swoosh.Email{} = mail) do
    case Mailer.deliver(mail) do
      {:ok, _mail_enviado} ->
        :ok

      # Espera y sale con error para que el supervisor (:transient) lo levante de nuevo.
      # Una excepción no se atrapa: el Task muere al toque y el supervisor lo reinicia enseguida.
      {:error, motivo} ->
        Process.sleep(@espera_antes_de_reintentar_ms)
        exit({:error_al_enviar, motivo})
    end
  end

  defp vigencia_de_oferta(vuelo_id, fin_oferta) do
    if DateTime.compare(DateTime.utc_now(), fin_oferta) == :lt do
      case AlwaysThursday.obtener_vuelo(vuelo_id) do
        {:ok, vuelo} ->
          asientos =
            vuelo.vuelo_asiento_ventana + vuelo.vuelo_asiento_pasillo + vuelo.vuelo_asiento_centro

          if asientos > 0 and DateTime.compare(DateTime.utc_now(), fin_oferta) == :lt do
            :vigente
          else
            :cerrada
          end

        {:error, _motivo} ->
          :no_disponible
      end
    else
      :cerrada
    end
  catch
    :exit, _motivo -> :no_disponible
  end

  defp confirmar_resultado(usuario_id, vuelo_id, resultado) do
    respuesta =
      try do
        Usuario.finalizar_aviso_oferta(usuario_id, vuelo_id, resultado)
      catch
        :exit, _motivo -> {:error, :no_disponible}
      end

    case respuesta do
      :ok ->
        :ok

      {:error, _motivo} ->
        Process.sleep(@espera_para_confirmar_ms)
        confirmar_resultado(usuario_id, vuelo_id, resultado)
    end
  end
end
