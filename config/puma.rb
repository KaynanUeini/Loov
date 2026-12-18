# This configuration file will be evaluated by Puma. The top-level methods that
# are invoked here are part of Puma's configuration DSL. For more information
# about methods provided by the DSL, see https://puma.io/puma/Puma/DSL.html.

# Puma can serve each request in a thread from an internal thread pool.
# The `threads` method setting takes two numbers: a minimum and maximum.
# Any libraries that use thread pools should be configured to match
# the maximum value specified for Puma. Default is set to 5 threads for minimum
# and maximum; this matches the default thread size of Active Record.
max_threads_count = ENV.fetch("RAILS_MAX_THREADS") { 5 }
min_threads_count = ENV.fetch("RAILS_MIN_THREADS") { max_threads_count }
threads min_threads_count, max_threads_count

# Specifies that the worker count should equal the number of processors in production.
if ENV["RAILS_ENV"] == "production"
  require "concurrent-ruby"
  # Um processo só, a não ser que WEB_CONCURRENCY diga outra coisa. Antes o
  # padrão era um processo por núcleo físico da máquina do Render: vários
  # processos de ~200 MB no plano de 512 MB estouravam a memória com poucas
  # visitas, a instância reiniciava e, enquanto voltava, o Render respondia
  # 429/503 (o app mostrava "Erro 429" e o Last Minute vazio). As 5 linhas
  # (threads) do processo dão conta do volume atual.
  #
  # Não coloque WEB_CONCURRENCY=2 no Render free (512 MB, CPU pequena): em
  # 11/12/2026, com 2 processos e o envio das Cartas pro R2 rodando junto, o
  # site inteiro parou de responder (pedidos de 30 ms passaram a levar minutos).
  #
  # Com 1 processo o Puma roda em modo simples (workers 0): sem processo mestre
  # extra, sobra memória pra instância. O `workers 0` precisa ser explícito
  # porque o Puma 6 lê WEB_CONCURRENCY sozinho e, com o valor 1, subia em modo
  # cluster com 1 worker (mestre + filho, só gastando memória).
  worker_count = Integer(ENV.fetch("WEB_CONCURRENCY") { 1 })
  workers(worker_count > 1 ? worker_count : 0)
end

# Specifies the `worker_timeout` threshold that Puma will use to wait before
# terminating a worker in development environments.
worker_timeout 3600 if ENV.fetch("RAILS_ENV", "development") == "development"

# Specifies the `port` that Puma will listen on to receive requests; default is 3000.
port ENV.fetch("PORT") { 3000 }

# Specifies the `environment` that Puma will run in.
environment ENV.fetch("RAILS_ENV") { "development" }

# Specifies the `pidfile` that Puma will use.
pidfile ENV.fetch("PIDFILE") { "tmp/pids/server.pid" }

# Allow puma to be restarted by `bin/rails restart` command.
plugin :tmp_restart
