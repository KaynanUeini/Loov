namespace :cartas do
  # Roda no Build Command do Render, depois do db:migrate:
  #   bundle install && bundle exec rails db:migrate && bundle exec rails cartas:sincroniza
  # Envia pro R2 as imagens e carros 3D das Cartas novos ou mudados (CartasCdn).
  # Nunca falha o build: o que não subir continua saindo do Render.
  desc "Envia pro R2 as imagens e os carros 3D das Cartas que ainda não estão lá"
  task sincroniza: :environment do
    unless CartasCdn.ativo?
      puts "[CartasCdn] desligado (CARTAS_CDN=1 e as variáveis do R2 ligam o envio)"
      next
    end
    inicio = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    CartasCdn.sincroniza!
    puts format("[CartasCdn] terminou em %.0f s", Process.clock_gettime(Process::CLOCK_MONOTONIC) - inicio)
  end
end
