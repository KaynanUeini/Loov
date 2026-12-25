require "test_helper"

# Três funções do cliente: mais de um carro, corrigir a avaliação e procurar
# perto de um endereço escolhido.
class MeusCarrosAvaliacaoEnderecoTest < ActionDispatch::IntegrationTest
  setup do
    @cw      = cria_lava_rapido(capacidade: 3)
    @servico = cria_servico(@cw, duracao: 30)
    @cliente = cria_usuario
    @cliente.update_columns(vehicle_plate: "ABC1D23", vehicle_model: "Honda Civic")
    @dia     = (Time.current.in_time_zone("America/Sao_Paulo") + 1.day).to_date
    sign_in @cliente
  end

  def adiciona(modelo, placa)
    post "/client/vehicles", params: { vehicle: { model: modelo, plate: placa } }, as: :json
  end

  def agenda(placa: nil)
    post car_wash_appointments_path(@cw), as: :json,
         params: { appointment: { car_wash_id: @cw.id, service_id: @servico.id, date: @dia.iso8601, time: "10:00", vehicle_plate: placa }.compact }
  end

  # ── Carros ──
  test "adiciona outro carro e o principal continua" do
    adiciona("Fiat Toro", "xyz-4e56")
    assert_response :created
    assert_equal "ABC1D23", json.dig("principal", "plate")
    assert_equal ["XYZ4E56"], json["outros"].map { |c| c["plate"] }
  end

  test "sem carro nenhum, o primeiro vira o principal" do
    @cliente.update_columns(vehicle_plate: nil, vehicle_model: nil)
    adiciona("Fiat Toro", "XYZ4E56")
    assert_response :created
    assert_equal "XYZ4E56", @cliente.reload.vehicle_plate
    assert_empty json["outros"]
  end

  test "recusa placa repetida, inválida e mais que o limite" do
    adiciona("Civic", "ABC1D23")
    assert_response :unprocessable_entity
    adiciona("Toro", "123")
    assert_response :unprocessable_entity
    UserVehicle::LIMITE.times { |i| adiciona("Carro #{i}", "XYZ4E5#{i}"); assert_response :created }
    adiciona("Um a mais", "XYZ4E59")
    assert_response :unprocessable_entity
  end

  test "trocar o principal não muda o carro de quem já está marcado" do
    agenda
    assert_response :created
    marcado = Appointment.last
    adiciona("Fiat Toro", "XYZ4E56")
    post "/client/vehicles/#{UserVehicle.last.id}/principal", as: :json
    assert_response :success
    assert_equal "XYZ4E56", @cliente.reload.vehicle_plate
    assert_equal ["ABC1D23"], @cliente.outros_carros.map { |c| c[:plate] }
    assert_equal "ABC1D23", marcado.reload.placa_do_carro
    assert_equal "Honda Civic", marcado.modelo_do_carro
  end

  test "agenda com o outro carro e o modelo vem do cadastro" do
    adiciona("Fiat Toro", "XYZ4E56")
    agenda(placa: "XYZ4E56")
    assert_response :created
    assert_equal "XYZ4E56", Appointment.last.placa_do_carro
    assert_equal "Fiat Toro", Appointment.last.modelo_do_carro
  end

  test "corrigir o principal para uma placa da lista não deixa o carro repetido" do
    adiciona("Fiat Toro", "XYZ4E56")
    patch "/client/profile", params: { user: { vehicle_model: "Toro", vehicle_plate: "XYZ4E56" } }, as: :json
    assert_response :success
    assert_empty @cliente.reload.user_vehicles
  end

  test "ninguém mexe no carro de outra pessoa" do
    outro = cria_usuario
    carro = outro.user_vehicles.create!(model: "Gol", plate: "QQQ1A11")
    patch "/client/vehicles/#{carro.id}", params: { vehicle: { model: "X" } }, as: :json
    assert_response :not_found
    post "/client/vehicles/#{carro.id}/principal", as: :json
    assert_response :not_found
    delete "/client/vehicles/#{carro.id}", as: :json
    assert_response :not_found
    assert UserVehicle.exists?(carro.id)
  end

  test "as páginas com a escolha do carro abrem" do
    adiciona("Fiat Toro", "XYZ4E56")
    ["/users/edit", "/car_washes/#{@cw.id}", "/disponivel"].each do |url|
      get url
      assert_response :success
      assert_includes response.body, "XYZ4E56", url
    end
  end

  # ── Avaliação ──
  def avaliacao(de)
    ag = cria_agendamento(@cw, @servico, de, 2.days.ago, status: "attended")
    Review.create!(appointment: ag, user: de, car_wash: @cw, rating: 2, tags: "Demorou")
  end

  test "corrige a própria avaliação" do
    r = avaliacao(@cliente)
    patch "/client/reviews/#{r.id}", params: { rating: 5, tags: ["Limpeza impecável"], comment: " Voltei. " }, as: :json
    assert_response :success
    r.reload
    assert_equal [5, ["Limpeza impecável"], "Voltei."], [r.rating, r.tags_list, r.comment]
  end

  test "não corrige a avaliação de outra pessoa nem com nota inválida" do
    alheia = avaliacao(cria_usuario)
    patch "/client/reviews/#{alheia.id}", params: { rating: 5 }, as: :json
    assert_response :not_found
    minha = avaliacao(@cliente)
    patch "/client/reviews/#{minha.id}", params: { rating: 9 }, as: :json
    assert_response :unprocessable_entity
    assert_equal [2, 2], [alheia.reload.rating, minha.reload.rating]
  end

  # ── Endereço ──
  def com_respostas(respostas)
    pedidos = []
    original = Client::LugaresController.instance_method(:pedir)
    Client::LugaresController.define_method(:pedir) do |uri|
      pedidos << uri.to_s
      corpo = respostas.find { |k, _| uri.host.include?(k) }.last
      r = corpo ? Net::HTTPOK.new("1.1", "200", "OK") : Net::HTTPServiceUnavailable.new("1.1", "503", "x")
      r.define_singleton_method(:body) { corpo.to_json }
      r
    end
    Client::LugaresController.send(:private, :pedir)
    yield pedidos
  ensure
    Client::LugaresController.define_method(:pedir, original)
    Client::LugaresController.send(:private, :pedir)
  end

  PAULISTA = [{ lat: "-23.56", lon: "-46.65", name: "x",
                address: { road: "Avenida Paulista", house_number: "1000", suburb: "Bela Vista", city: "São Paulo" } }].freeze

  test "acha endereço escrito e CEP" do
    com_respostas("nominatim" => PAULISTA, "viacep" => { logradouro: "Avenida Paulista", bairro: "Bela Vista", localidade: "São Paulo", uf: "SP" }) do |pedidos|
      get "/client/lugar/busca", params: { q: "avenida paulista 1000" }, as: :json
      assert_equal({ "nome" => "Avenida Paulista, 1000", "regiao" => "Bela Vista, São Paulo", "lat" => -23.56, "lng" => -46.65 }, json["lugares"].first)
      get "/client/lugar/busca", params: { q: "01310-100" }, as: :json
      assert_equal 1, json["lugares"].size
      assert(pedidos.any? { |u| u.include?("viacep.com.br/ws/01310100") })
    end
  end

  test "serviço fora do ar é diferente de não achar" do
    com_respostas("nominatim" => nil) do
      get "/client/lugar/busca", params: { q: "rua qualquer" }, as: :json
      assert_response :service_unavailable
    end
    com_respostas("nominatim" => []) do
      get "/client/lugar/busca", params: { q: "rua que não existe" }, as: :json
      assert_response :success
      assert_empty json["lugares"]
    end
  end

  # ── Last Minute segue a pessoa, não o endereço escolhido ──
  test "oferta de Last Minute na lista usa a posição do aparelho" do
    @cw.update_columns(latitude: -23.56, longitude: -46.65, hora_off_enabled: true)
    pedidos = []
    trocado = Module.new do
      define_method(:desconto_em_breve?) { true }
      define_method(:melhor_oferta) { |_s, com_last_minute: true| pedidos << !!com_last_minute; nil }
    end
    lista = ->(extra) do
      pedidos.clear
      get "/car_washes.json", params: { latitude: -23.56, longitude: -46.65 }.merge(extra)
      assert_response :success
      assert_in_delta 0, json.find { |c| c["id"] == @cw.id }["distance_km"], 0.05
      pedidos.uniq
    end
    CarWashesController::LISTA_GUARDADA.clear
    original = PrecoDinamico.method(:new)
    PrecoDinamico.define_singleton_method(:new) { |*a, **k| original.call(*a, **k).extend(trocado) }
    begin
      assert_equal [true],  lista.({})                                               # sem endereço escolhido
      assert_equal [false], lista.({ lm_latitude: -22.90, lm_longitude: -47.06 })    # a pessoa está em Campinas
      assert_equal [false], lista.({ lm_latitude: "", lm_longitude: "" })            # não se sabe onde ela está
      assert_equal [true],  lista.({ lm_latitude: -23.561, lm_longitude: -46.651 })  # perto de verdade
    ensure
      PrecoDinamico.singleton_class.send(:remove_method, :new)
      CarWashesController::LISTA_GUARDADA.clear
    end
  end
end
