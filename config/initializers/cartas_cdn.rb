# Ao subir o servidor (não em rake/console), envia pro R2 as imagens e os
# carros 3D das Cartas que ainda não estão lá (CartasCdn). Roda numa thread em
# segundo plano: o site sobe na hora e, até terminar, tudo sai do Render.
Rails.application.config.after_initialize do
  if CartasCdn.ativo? && defined?(Rails::Server)
    Thread.new do
      Rails.application.executor.wrap { CartasCdn.sincroniza! }
    end
  end
end
