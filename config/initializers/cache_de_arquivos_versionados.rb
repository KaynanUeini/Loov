# Arquivos pesados das Cartas (public/cartas, o three.js do Showroom e a cena
# da espera do Last Minute, public/espera) com
# ?v=<impressão do conteúdo> na URL: o navegador e a WebView do app guardam
# por 1 ano e não perguntam de novo. Sem isso o Rails manda só a data do
# arquivo, que muda a cada deploy, e todo mundo baixava tudo outra vez.
#
# Só vale com ?v= porque é a impressão que garante que o conteúdo daquela URL
# nunca muda (Carta.versionado). Sem ?v= continua o comportamento padrão.
class CacheDeArquivosVersionados
  PASTAS = %w[/cartas/ /vendor/three-r128/ /espera/].freeze
  UM_ANO = "public, max-age=31536000, immutable".freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    status, headers, body = @app.call(env)
    if status == 200 && versionado?(env)
      headers["cache-control"] = UM_ANO
    end
    [status, headers, body]
  end

  private

  def versionado?(env)
    path = env["PATH_INFO"].to_s
    return false unless PASTAS.any? { |p| path.start_with?(p) }
    Rack::Utils.parse_query(env["QUERY_STRING"].to_s)["v"].present?
  end
end

Rails.application.config.middleware.insert_before 0, CacheDeArquivosVersionados
