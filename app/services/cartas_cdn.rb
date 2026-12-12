require "aws-sdk-s3"

# Imagens e carros 3D das Cartas servidos pelo Cloudflare R2 (bucket público
# dos logos, pasta cartas/), em vez do Render. O Render free tem banda mensal
# limitada e não guarda nada no Cloudflare dele (cf-cache-status: DYNAMIC):
# todo primeiro download de cada aparelho saía do nosso servidor.
#
# Os arquivos continuam no repositório (public/cartas é a origem, onde os
# scripts do Blender gravam). O build do Render envia pro R2 o que ainda não
# está lá (rails cartas:sincroniza) e a página só aponta pro R2 o que já foi
# enviado (manifesto). Até lá, e se o R2 falhar, tudo continua saindo do Render.
#
# Chave no R2: cartas/v/<impressão>/<caminho>. A impressão é do conteúdo
# (Carta.versao_de), então cada chave nunca muda: vai com cache de 1 ano.
# Grupo = arquivos que mudam juntos e dividem a impressão: os 72 quadros do
# giro do Showroom de uma cor (a página monta o endereço de cada quadro) e a
# pasta showroom3d (o .glb procura as texturas do lado dele).
#
# Ficam no Render: vídeos do story e som do motor (baixam só quando a pessoa
# compartilha/toca; e o app só aceita story do nosso domínio) e os .js
# (a CSP só aceita script do próprio site).
#
# Liga com CARTAS_CDN=1 no Render (e as variáveis do R2 dos logos), com
# `bundle exec rails cartas:sincroniza` no fim do Build Command. Antes de
# ligar, o bucket precisa de CORS com GET pra https://loov.app.br:
# o .glb e as texturas do Showroom 3D são lidos por fetch.
module CartasCdn
  PREFIXO = "cartas/v".freeze
  MANIFESTO = "cartas/manifesto.json".freeze
  RELER_A_CADA = 5.minutes
  UM_ANO = "public, max-age=31536000, immutable".freeze
  TIPOS = {
    ".webp" => "image/webp", ".avif" => "image/avif", ".png" => "image/png",
    ".jpg" => "image/jpeg", ".jpeg" => "image/jpeg", ".glb" => "model/gltf-binary"
  }.freeze

  @trava = Mutex.new
  @manifesto = nil
  @lido_em = nil

  module_function

  def ativo?
    ENV["CARTAS_CDN"] == "1" && LogoStorage.configurado?
  end

  # Endereço no R2 (nil = ainda não está lá; quem chama usa o do Render).
  # caminho pode ser um prefixo (o giro do Showroom: ".../showroom/branco_").
  def url(caminho, grupo, versao)
    return nil unless ativo? && (manifesto || {})[grupo] == versao
    "#{ENV.fetch('R2_LOGOS_URL').chomp('/')}/#{chave(caminho, versao)}"
  end

  def chave(caminho, versao)
    "#{PREFIXO}/#{versao}/#{caminho.delete_prefix('/cartas/')}"
  end

  # { grupo => impressão enviada }, relido a cada RELER_A_CADA. Falhou: segue
  # com o que tinha (ou vazio, e tudo sai do Render). Nunca devolve nil.
  #
  # O R2 é lido FORA da trava e o resultado entra de uma vez (manifesto + hora).
  # Antes a hora era marcada antes da leitura: o puma copia o processo principal
  # (preload) no meio dela e as cópias ficavam com "lido agora" e manifesto nil,
  # e a página das Cartas dava erro 500 até a próxima leitura.
  def manifesto
    atual, lido_em = @trava.synchronize { [@manifesto, @lido_em] }
    return atual if atual && lido_em && lido_em > RELER_A_CADA.ago

    novo =
      begin
        JSON.parse(client.get_object(bucket: bucket, key: MANIFESTO).body.read)
      rescue Aws::S3::Errors::NoSuchKey, Aws::S3::Errors::NotFound
        {}
      rescue StandardError => e
        Rails.logger.warn("[CartasCdn] manifesto não lido: #{e.class} #{e.message}")
        atual || {}
      end
    novo = {} unless novo.is_a?(Hash)
    @trava.synchronize { @manifesto = novo; @lido_em = Time.current }
    novo
  end

  # Envia os grupos novos ou mudados e atualiza o manifesto. Roda no BUILD do
  # Render (rails cartas:sincroniza), nunca no servidor que atende as visitas:
  # em 11/12/2026 o envio dentro do servidor (ler ~120 MB, comprimir os .glb e
  # mandar pro R2) tomou a CPU e a memória do plano free e o site inteiro parou
  # de responder. Devolve quantos grupos enviou. Falha não derruba o build:
  # o que não subiu continua saindo do Render.
  def sincroniza!(saida: $stdout)
    return 0 unless ativo?
    @trava.synchronize { @lido_em = nil }
    enviado = manifesto.dup
    pendentes = Carta.grupos_cdn.filter_map do |grupo|
      v = Carta.versao_de(grupo)
      [grupo, v] if v && enviado[grupo] != v
    end
    saida.puts("[CartasCdn] #{pendentes.size} de #{Carta.grupos_cdn.size} grupos pra enviar")
    return 0 if pendentes.empty?

    pendentes.each_with_index do |(grupo, v), i|
      Dir.glob(Rails.public_path.join(grupo.delete_prefix("/")).to_s).each { |arq| envia(arq, v) }
      enviado[grupo] = v
      grava_manifesto(enviado) if (i % 10) == 9   # quem já subiu já pode ser usado
      saida.puts("[CartasCdn] #{i + 1}/#{pendentes.size} #{grupo}")
    end
    grava_manifesto(enviado)
    saida.puts("[CartasCdn] pronto: #{pendentes.size} grupos enviados")
    pendentes.size
  rescue StandardError => e
    saida.puts("[CartasCdn] envio parou (o resto sai do Render): #{e.class} #{e.message}")
    Rails.logger.error("[CartasCdn] sincronização parou: #{e.class} #{e.message}")
    0
  end

  def envia(arq, versao)
    caminho = "/" + Pathname(arq).relative_path_from(Rails.public_path).to_s
    ext = File.extname(arq).downcase
    tipo = TIPOS.fetch(ext, "application/octet-stream")
    chave = chave(caminho, versao)
    # .glb não vem comprimido do R2 (o Render/Cloudflare comprimia: 1,4 → 0,55 MB).
    # Vai já em gzip (nível padrão: quase o mesmo tamanho do máximo, bem menos
    # CPU); o navegador descompacta sozinho. O resto vai direto do disco, sem
    # carregar o arquivo inteiro na memória.
    if ext == ".glb"
      corpo = ActiveSupport::Gzip.compress(File.binread(arq))
      client.put_object(bucket: bucket, key: chave, body: corpo, content_type: tipo,
                        cache_control: UM_ANO, content_encoding: "gzip")
    else
      File.open(arq, "rb") do |f|
        client.put_object(bucket: bucket, key: chave, body: f, content_type: tipo, cache_control: UM_ANO)
      end
    end
  end

  def grava_manifesto(dados)
    client.put_object(bucket: bucket, key: MANIFESTO, body: JSON.generate(dados),
                      content_type: "application/json", cache_control: "no-store")
    @trava.synchronize { @manifesto = dados.dup; @lido_em = Time.current }
  end

  def bucket = ENV.fetch("R2_LOGOS_BUCKET")

  def client
    @client ||= Aws::S3::Client.new(
      region: "auto",
      endpoint: "https://#{ENV.fetch('R2_ACCOUNT_ID')}.r2.cloudflarestorage.com",
      access_key_id: ENV.fetch("R2_ACCESS_KEY_ID"),
      secret_access_key: ENV.fetch("R2_SECRET_ACCESS_KEY"),
      force_path_style: true,
      # o manifesto é lido no meio de uma visita (a cada RELER_A_CADA): R2 lento
      # não pode segurar a página até o rack-timeout
      http_open_timeout: 5,
      http_read_timeout: 20,
      retry_limit: 2
    )
  end
end
