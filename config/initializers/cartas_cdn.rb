# Ao subir o servidor (não em rake/console):
#
# 1. Calcula AGORA, no processo principal, a impressão (md5) de todos os
#    arquivos das Cartas (~100 MB) e lê o manifesto do R2. O puma (preload)
#    copia este processo pros workers depois, e eles já nascem com tudo pronto.
#    Antes cada worker calculava sozinho na primeira visita às Cartas, os dois
#    ao mesmo tempo e junto com o envio pro R2: no Render free passava dos 30 s
#    do rack-timeout e a página dava 503.
#
# 2. Envia pro R2 as imagens e os carros 3D que ainda não estão lá
#    (CartasCdn), numa thread em segundo plano.
Rails.application.config.after_initialize do
  next unless defined?(Rails::Server)

  inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  begin
    Carta.aquece!
    Rails.logger.info(format("[Cartas] impressões calculadas em %.1f s", Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio))
  rescue StandardError => e
    Rails.logger.error("[Cartas] não calculou as impressões na subida: #{e.class} #{e.message}")
  end

  if CartasCdn.ativo?
    Thread.new do
      Rails.application.executor.wrap { CartasCdn.sincroniza! }
    end
  end
end
