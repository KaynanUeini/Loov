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

    private

    def buscar(lat, lng, precisa)
      uri = URI("https://nominatim.openstreetmap.org/reverse")
      uri.query = URI.encode_www_form(format: "jsonv2", lat: lat, lon: lng, zoom: 17,
                                      addressdetails: 1, "accept-language": "pt-BR")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = 3
      http.read_timeout = 4
      res = http.request(Net::HTTP::Get.new(uri, "User-Agent" => "Loov/1.0"))
      return nil unless res.is_a?(Net::HTTPSuccess)

      a = JSON.parse(res.body)["address"] || {}
      rua    = a["road"] || a["pedestrian"]
      bairro = a["suburb"] || a["neighbourhood"] || a["quarter"] || a["city_district"]
      cidade = a["city"] || a["town"] || a["village"] || a["municipality"]

      if precisa && rua
        bairro && bairro != rua ? "#{rua} · #{bairro}" : rua
      elsif bairro && cidade && bairro != cidade
        "#{bairro}, #{cidade}"
      else
        bairro || cidade
      end
    rescue StandardError => e
      Rails.logger.warn("[Lugar] #{e.class}: #{e.message}")
      nil
    end
  end
end
