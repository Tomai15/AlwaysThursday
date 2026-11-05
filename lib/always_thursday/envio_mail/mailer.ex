defmodule AlwaysThursday.EnvioMail.Mailer do
  @moduledoc """
  Módulo de Swoosh que hace el `deliver/1`. No es un proceso: lee el adapter
  (`SMTP` en dev y prod, `Test` en test) y le pasa el mail.
  """
  use Swoosh.Mailer, otp_app: :always_thursday
end
