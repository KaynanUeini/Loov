require "aws-sdk-s3"

# Imagens e carros 3D das Cartas servidos pelo Cloudflare R2 (bucket público
# dos logos, pasta cartas/), em vez do Render. O Render free tem banda mensal
# limitada e não guarda nada no Cloudflare dele (cf-cache-status: DYNAMIC):
# todo primeiro download de cada aparelho saía do nosso servidor.
#
# Os arquivos continuam no repositório (public/cartas é a origem, onde os
# scripts do Blender gravam). Ao subir, o servidor envia pro R2 o que ainda não
# está lá (sincroniza!) e a página só aponta pro R2 o que já foi enviado
# (manifesto). Até lá, e se o R2 falhar, tudo continua saindo do Render.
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
# Liga com CARTAS_CDN=1 no Render (e as variáveis do R2 dos logos). Antes de
# ligar, o bucket precisa de CORS com GET pra https://loov-api.onrender.com:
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

  # Envia os grupos novos ou mudados e atualiza o manifesto. Um processo só por
  # vez (trava de arquivo): o puma pode ter vários.
  def sincroniza!
    return unless ativo?
    File.open(Rails.root.join("tmp", "cartas_cdn.lock"), File::RDWR | File::CREAT) do |trava|
      return unless trava.flock(File::LOCK_EX | File::LOCK_NB)
      @trava.synchronize { @lido_em = nil }
      enviado = manifesto.dup
      pendentes = Carta.grupos_cdn.filter_map do |grupo|
        v = Carta.versao_de(grupo)
        [grupo, v] if v && enviado[grupo] != v
      end
      return if pendentes.empty?

      Rails.logger.info("[CartasCdn] enviando #{pendentes.size} grupos pro R2")
      pendentes.each_with_index do |(grupo, v), i|
        Dir.glob(Rails.public_path.join(grupo.delete_prefix("/")).to_s).each { |arq| envia(arq, v) }
        enviado[grupo] = v
        grava_manifesto(enviado) if (i % 10) == 9   # quem já subiu já pode ser usado
      end
      grava_manifesto(enviado)
      Rails.logger.info("[CartasCdn] pronto: #{pendentes.size} grupos enviados")
    end
  rescue StandardError => e
    Rails.logger.error("[CartasCdn] sincronização parou: #{e.class} #{e.message}")
  end

  def envia(arq, versao)
    caminho = "/" + Pathname(arq).relative_path_from(Rails.public_path).to_s
    ext = File.extname(arq).downcase
    tipo = TIPOS.fetch(ext, "application/octet-stream")
    corpo = File.binread(arq)
    extra = {}
    # .glb não vem comprimido do R2 (o Render/Cloudflare comprimia: 1,4 → 0,55 MB).
    # Vai já em gzip; o navegador descompacta sozinho.
    if ext == ".glb"
      corpo = ActiveSupport::Gzip.compress(corpo, Zlib::BEST_COMPRESSION)
      extra[:content_encoding] = "gzip"
    end
    client.put_object(bucket: bucket, key: chave(caminho, versao), body: corpo,
                      content_type: tipo, cache_control: UM_ANO, **extra)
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
      force_path_style: true
    )
  end
end
