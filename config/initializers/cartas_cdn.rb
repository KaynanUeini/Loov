# Ao subir o servidor (não em rake/console), calcula AGORA a impressão (md5)
# de todos os arquivos das Cartas (~120 MB) e lê o manifesto do R2, antes de
# atender a primeira visita. Sem isso a primeira visita às Cartas calculava
# tudo e passava dos 30 s do rack-timeout (503).
#
# O envio pro R2 NÃO roda aqui: vai no build do Render (rails cartas:sincroniza,
# ver CartasCdn.sincroniza!). Rodando dentro do servidor ele derrubou o site
# em 11/12/2026.
Rails.application.config.after_initialize do
  next unless defined?(Rails::Server)

  inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  begin
    Carta.aquece!
    Rails.logger.info(format("[Cartas] impressões calculadas em %.1f s", Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio))
  rescue StandardError => e
    Rails.logger.error("[Cartas] não calculou as impressões na subida: #{e.class} #{e.message}")
  end
end
