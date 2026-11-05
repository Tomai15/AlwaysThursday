defmodule AlwaysThursday.EnvioMail.EnvioMail do
  @moduledoc """
  Arma el mail de un vuelo coincidente y lo manda. Corre dentro de un `Task`
  que arranca `EnvioMailSupervisor`.
  """

  alias AlwaysThursday.EnvioMail.Mailer

  @asunto "Apareció un vuelo que coincide con tu interés"
  @espera_antes_de_reintentar_ms 60 * 1000

  # El supervisor guarda estos argumentos y, si el Task termina mal, llama de nuevo a start_link/1.
  def start_link(datos_envio) do
    Task.start_link(fn ->
      enviar(datos_envio)
    end)
  end

  def enviar(datos_envio) do
    mail = armar_mail(datos_envio)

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

  defp armar_mail(datos_envio) do
    direccion_desde = Application.fetch_env!(:always_thursday, :smtp_from)

    cuerpo =
      Enum.join(
        [
          "Origen: #{datos_envio.vuelo_origen}",
          "Destino: #{datos_envio.vuelo_destino}",
          "Fecha de salida: #{Date.to_iso8601(datos_envio.vuelo_fecha_salida)}",
          "Hora de salida: #{Time.to_iso8601(datos_envio.vuelo_hora_salida)}",
          "Vuelo: #{datos_envio.vuelo_nombre}"
        ],
        "\n"
      )

    mail = Swoosh.Email.new()
    mail_con_from = Swoosh.Email.from(mail, direccion_desde)
    mail_con_to = Swoosh.Email.to(mail_con_from, datos_envio.mail_usuario)
    mail_con_asunto = Swoosh.Email.subject(mail_con_to, @asunto)
    Swoosh.Email.text_body(mail_con_asunto, cuerpo)
  end
end
