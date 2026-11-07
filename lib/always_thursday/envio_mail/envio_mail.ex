defmodule AlwaysThursday.EnvioMail.EnvioMail do
  @moduledoc """
  Manda un mail ya armado. Corre dentro de un `Task` que arranca `EnvioMailSupervisor`.

  No sabe qué dice el mail ni para qué es: lo arma quien lo encarga (el `Usuario`).
  """

  alias AlwaysThursday.EnvioMail.Mailer

  @espera_antes_de_reintentar_ms 60 * 1000

  # El supervisor guarda el mail en el child spec y, si el Task termina mal, llama de nuevo a
  # start_link/1 con el mismo mail.
  def start_link(mail) do
    Task.start_link(fn ->
      enviar(mail)
    end)
  end

  def enviar(mail) do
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
end
