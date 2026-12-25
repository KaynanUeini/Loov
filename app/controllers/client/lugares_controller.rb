require "net/http"
require "json"

module Client
  # GET /client/lugar?lat=..&lng=..&precisa=1 → { nome: "Rua X · Bairro" }
  #
  # O nome do lugar no topo da Home do site, no lugar do "Sua região". O
  # navegador não traduz posição em endereço, então perguntamos ao
  # OpenStreetMap (Nominatim, grátis, uso leve) daqui do servidor e guardamos
  # a resposta por região: a mesma rua não é perguntada de novo. A rua só vem
  # quando a posição é precisa (precisa=1, margem de até 100 m); senão,
  # bairro e cidade. Sem resposta: nome null e a Home mantém "Sua região".
  # (O app faz o mesmo com o geocodificador do próprio celular.)
  class LugaresController < ApplicationController
    before_action :authenticate_user!

    def show
      lat = Float(params[:lat], exception: false)
      lng = Float(params[:lng], exception: false)
      return render(json: { nome: nil }) unless lat && lng && lat.abs <= 90 && lng.abs <= 180

      precisa = params[:precisa] == "1"
      casas = precisa ? 4 : 3
      lat = lat.round(casas)
      lng = lng.round(casas)
      chave = "lugar:#{lat},#{lng},#{precisa}"

      nome = Rails.cache.read(chave)
      if nome.nil?
        nome = buscar(lat, lng, precisa)
        Rails.cache.write(chave, nome, expires_in: 30.days) if nome
      end
      render json: { nome: nome }
    end

    # GET /client/lugar/busca?q=rua, bairro ou CEP&lat=..&lng=..
    #   → { lugares: [{ nome, regiao, lat, lng }] }
    # "Procurar perto de onde?": quem está em casa e vai lavar perto do
    # trabalho. A posição atual (opcional) só desempata ruas de mesmo nome.
    def busca
      q = params[:q].to_s.squish.first(120)
      return render(json: { lugares: [] }) if q.length < 3

      lat = Float(params[:lat], exception: false)&.round(1)
      lng = Float(params[:lng], exception: false)&.round(1)
      chave = "lugar_busca:#{q.downcase},#{lat},#{lng}"
      lugares = Rails.cache.read(chave)
      if lugares.nil?
        lugares = procurar(q, lat, lng)
        return render(json: { error: "Busca indisponível agora." }, status: :service_unavailable) if lugares.nil?
        Rails.cache.write(chave, lugares, expires_in: 30.days) if lugares.any?
      end
      render json: { lugares: lugares }
    end

    private

    # nil = o serviço não respondeu (diferente de "não achou").
    def procurar(q, lat, lng)
      cep = q.gsub(/\D/, "")
      if cep.length == 8 && q.match?(/\A[\d\s.-]+\z/)
        e = endereco_do_cep(cep)
        return e if e.nil? || e.empty?
        # A rua do CEP; se o mapa não a conhece, o bairro.
        [[e["logradouro"], e["localidade"], e["uf"]], [e["bairro"], e["localidade"], e["uf"]], [e["localidade"], e["uf"]]].each do |partes|
          next if partes.first.blank?
          achados = consultar(partes.join(", "), nil, nil)
          return achados if achados.nil? || achados.any?
        end
        return []
      end
      consultar(q, lat, lng)
    end

    def endereco_do_cep(cep)
      res = pedir(URI("https://viacep.com.br/ws/#{cep}/json/"))
      return nil unless res.is_a?(Net::HTTPSuccess)
      dados = JSON.parse(res.body)
      dados["erro"] ? {} : dados
    rescue StandardError => e
      Rails.logger.warn("[Lugar] CEP: #{e.class}: #{e.message}")
      nil
    end

    def consultar(texto, lat, lng)
      uri = URI("https://nominatim.openstreetmap.org/search")
      perguntas = { format: "jsonv2", q: texto, countrycodes: "br", limit: 5, addressdetails: 1, "accept-language": "pt-BR" }
      perguntas[:viewbox] = [lng - 0.5, lat + 0.5, lng + 0.5, lat - 0.5].join(",") if lat && lng
      uri.query = URI.encode_www_form(perguntas)
      res = na_vez { pedir(uri) }
      unless res.is_a?(Net::HTTPSuccess)
        Rails.logger.warn("[Lugar] busca: Nominatim respondeu #{res.code}")
        return nil
      end
      JSON.parse(res.body).filter_map { |r| lugar_achado(r) }.uniq { |l| [l[:nome], l[:regiao]] }
    rescue StandardError => e
      Rails.logger.warn("[Lugar] busca: #{e.class}: #{e.message}")
      nil
    end

    def lugar_achado(r)
      a = r["address"] || {}
      rua    = a["road"] || a["pedestrian"]
      rua    = "#{rua}, #{a['house_number']}" if rua && a["house_number"]
      bairro = a["neighbourhood"] || a["quarter"] || a["suburb"] || a["city_district"]
      cidade = a["city"] || a["town"] || a["village"] || a["municipality"]
      nome   = rua || r["name"].presence || bairro || cidade
      return if nome.blank?
      { nome: nome, regiao: [bairro, cidade].compact.uniq.reject { |x| x == nome }.join(", ").presence,
        lat: r["lat"].to_f, lng: r["lon"].to_f }
    end

    # O Nominatim aceita no máximo uma pergunta por segundo; duas juntas
    # (a posição guardada e a nova chegando quase ao mesmo tempo) podiam
    # levar a segunda a ser recusada. Uma de cada vez, com 1 s entre elas, e
    # uma nova tentativa se a resposta vier recusada.
    TRAVA = Mutex.new
    @ultima = Time.at(0)
    class << self; attr_accessor :ultima; end

    def na_vez
      TRAVA.synchronize do
        espera = 1.05 - (Time.now - self.class.ultima)
        sleep(espera) if espera.positive?
        r = yield
        self.class.ultima = Time.now
        r
      end
    end

    def buscar(lat, lng, precisa, tentativa = 1)
      res = na_vez { perguntar(lat, lng) }
      unless res.is_a?(Net::HTTPSuccess)
        Rails.logger.warn("[Lugar] Nominatim respondeu #{res.code}")
        return tentativa < 2 ? buscar(lat, lng, precisa, tentativa + 1) : nil
      end
      montar(JSON.parse(res.body)["address"] || {}, precisa)
    rescue StandardError => e
      Rails.logger.warn("[Lugar] #{e.class}: #{e.message}")
      nil
    end

    def perguntar(lat, lng)
      uri = URI("https://nominatim.openstreetmap.org/reverse")
      uri.query = URI.encode_www_form(format: "jsonv2", lat: lat, lon: lng, zoom: 17,
                                      addressdetails: 1, "accept-language": "pt-BR")
      pedir(uri)
    end

    def pedir(uri)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = 3
      http.read_timeout = 4
      http.request(Net::HTTP::Get.new(uri, "User-Agent" => "Loov/1.0"))
    end

    def montar(a, precisa)
      rua    = a["road"] || a["pedestrian"]
      # No OSM do Brasil o "suburb" costuma ser o distrito (Presidente
      # Altino), maior que o bairro; o bairro vem em neighbourhood/quarter
      # (Vila Osasco). O distrito só entra quando não há bairro.
      bairro = a["neighbourhood"] || a["quarter"] || a["suburb"] || a["city_district"]
      cidade = a["city"] || a["town"] || a["village"] || a["municipality"]

      if precisa && rua
        bairro && bairro != rua ? "#{rua} · #{bairro}" : rua
      elsif bairro && cidade && bairro != cidade
        "#{bairro}, #{cidade}"
      else
        bairro || cidade
      end
    end
  end
end
