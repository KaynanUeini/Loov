# config/initializers/security_headers.rb
# Headers HTTP de segurança aplicados em todas as respostas

Rails.application.config.action_dispatch.default_headers = {
  # Previne clickjacking — página não pode ser carregada em iframe externo
  "X-Frame-Options"        => "SAMEORIGIN",

  # Previne MIME sniffing — browser respeita o Content-Type declarado
  "X-Content-Type-Options" => "nosniff",

  # Ativa proteção XSS do browser (legado, mas ainda útil)
  "X-XSS-Protection"       => "1; mode=block",

  # Não envia Referer para outros domínios — protege URLs internas
  "Referrer-Policy"        => "strict-origin-when-cross-origin",

  # Permissions-Policy — libera geolocation no próprio domínio (clientes
  # precisam pra encontrar lava-rápidos perto) e camera (a ficha do carro
  # abre a câmera ao vivo no site). Os outros sensores ficam
  # bloqueados por default.
  "Permissions-Policy"     => "geolocation=(self), camera=(self), microphone=(), gyroscope=(), payment=()",

  # Remove header que revela que usamos Ruby on Rails
  "X-Powered-By"           => nil,
  "X-Runtime"              => nil,

  # Content Security Policy — define quais recursos podem ser carregados
  # Ajuste os domínios conforme necessário (CDNs, Stripe, etc.)
  "Content-Security-Policy" => [
    "default-src 'self'",
    # 'wasm-unsafe-eval': só WebAssembly (não libera eval de JS). O Showroom 3D das
    # Cartas descompacta o carro (.glb com meshopt) com um decodificador em wasm.
    "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' https://js.stripe.com https://cdn.jsdelivr.net",
    "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com https://cdn.jsdelivr.net",
    "font-src 'self' https://fonts.gstatic.com https://cdn.jsdelivr.net",
    "img-src 'self' data: https:",
    # viacep.com.br: busca de endereço pelo CEP no cadastro do lava-rápido.
    # Sem ele o navegador bloqueava a consulta e todo CEP dava "não encontrado".
    # *.r2.cloudflarestorage.com: o dono envia o logo direto pro R2 (LogoStorage).
    # tiles.openfreemap.org: o mapa 3D da rota (MapLibre) baixa daqui o
    # estilo, os mapas e as letras; ele desenha num worker criado em blob:.
    # *.r2.dev: o Showroom 3D das Cartas lê o carro (.glb) do R2 (CartasCdn).
    # api.open-meteo.com: o painel do dono busca a previsão do tempo direto do
    # navegador (do servidor no Render o limite gratuito se esgota).
    "connect-src 'self' https://api.stripe.com https://api.anthropic.com https://viacep.com.br https://*.r2.cloudflarestorage.com https://*.r2.dev https://tiles.openfreemap.org https://api.open-meteo.com",
    "worker-src 'self' blob:",
    # hooks.stripe.com: janela de confirmação do banco (3DS) do Last Minute.
    "frame-src https://js.stripe.com https://*.js.stripe.com https://hooks.stripe.com",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'"
  ].join("; ")
}
