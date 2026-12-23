require "test_helper"

# Assistente do dono (site e app usam os mesmos endereços JSON): voltar e
# reenviar um passo não duplica nem deixa sobra, e recusa não vira sucesso.
class CadastroDoDonoTest < ActionDispatch::IntegrationTest
  setup do
    @dono = cria_usuario(role: "owner", full_name: "Dono Novo")
    sign_in @dono
  end

  def manda(caminho, corpo)
    post caminho, params: corpo, as: :json
    JSON.parse(response.body)
  end

  def cria(**extra)
    manda owner_onboarding_car_wash_path, car_wash: {
      name: "Lava Car Bonfim", cep: "13070-712", logradouro: "Rua do Bonfim", numero: "1482",
      bairro: "Bonfim", cidade: "Campinas", uf: "SP", latitude: -22.9, longitude: -47.07,
      capacity_per_slot: 1, num_employees: 1
    }.merge(extra)
  end

  def dia(abre = "08:00", fecha = "18:00") = { enabled: "1", opens_at: abre, closes_at: fecha }

  def servico(titulo, preco) = { title: titulo, category: "Lavagem", description: "Externa", price: preco, duration: 40 }

  test "reenviar a operação atualiza o mesmo lava-rápido" do
    id = cria["car_wash_id"]
    assert_no_difference -> { CarWash.count } do
      assert_equal id, cria(capacity_per_slot: 3, name: "Bonfim Lava Car")["car_wash_id"]
    end
    cw = CarWash.find(id)
    assert_equal [3, "Bonfim Lava Car"], [cw.capacity_per_slot, cw.name]
  end

  test "reenviar sem pino, com o mesmo endereço, mantém o pino" do
    id = cria["car_wash_id"]
    cria(latitude: nil, longitude: nil)
    assert_in_delta(-22.9, CarWash.find(id).latitude.to_f, 0.0001)
  end

  test "sem número ou sem pino não cadastra" do
    assert_no_difference -> { CarWash.count } do
      assert_match "número", cria(numero: " ")["errors"].join
      assert_response :unprocessable_entity
      assert_match "mapa", cria(latitude: nil, longitude: nil)["errors"].join
      assert_match "mapa", cria(latitude: 0, longitude: 0)["errors"].join
    end
  end

  test "endereço novo sem pino não herda o pino antigo" do
    id = cria["car_wash_id"]
    assert_not cria(logradouro: "Rua Erasmo Braga", latitude: nil, longitude: nil)["success"]
    assert_equal "Rua do Bonfim", CarWash.find(id).logradouro
  end

  test "lugar sem número cadastra como S/N e não procura o número no mapa" do
    cw = CarWash.find(cria(numero: "S/N")["car_wash_id"])
    assert_equal "Rua do Bonfim, S/N, Bonfim, Campinas, SP", cw.address
    assert_nil cw.geocoding_address_numero
  end

  test "cadastro completo não é sobrescrito" do
    id = cria["car_wash_id"]
    manda owner_onboarding_hours_path, car_wash_id: id, hours: { "1" => dia }
    manda owner_onboarding_services_path, car_wash_id: id, services: { "0" => servico("Lavagem Simples", 45) }
    assert_not_equal id, cria(name: "Segunda loja")["car_wash_id"]
    assert_equal "Lava Car Bonfim", CarWash.find(id).name
  end

  test "dia desmarcado sai da agenda" do
    id = cria["car_wash_id"]
    manda owner_onboarding_hours_path, car_wash_id: id, hours: { "1" => dia, "6" => dia("08:00", "14:00") }
    assert manda(owner_onboarding_hours_path, car_wash_id: id, hours: { "1" => dia("09:00") })["success"]
    horas = CarWash.find(id).operating_hours
    assert_equal [1], horas.map(&:day_of_week)
    assert_equal 9, horas.first.opens_at.hour
  end

  test "horário inválido ou semana vazia não apaga o que estava salvo" do
    id = cria["car_wash_id"]
    manda owner_onboarding_hours_path, car_wash_id: id, hours: { "1" => dia, "2" => dia }
    r = manda(owner_onboarding_hours_path, car_wash_id: id, hours: { "3" => dia("18:00", "08:00") })
    assert_equal 422, response.status
    assert_match "Quarta-feira", r["errors"].first
    manda owner_onboarding_hours_path, car_wash_id: id, hours: {}
    assert_equal 422, response.status
    assert_equal [1, 2], CarWash.find(id).operating_hours.map(&:day_of_week).sort
  end

  test "preço zero é recusado com motivo e nenhum serviço fica pela metade" do
    id = cria["car_wash_id"]
    r = manda(owner_onboarding_services_path, car_wash_id: id,
              services: { "0" => servico("Lavagem Simples", 45), "1" => servico("Polimento", 0) })
    assert_equal 422, response.status
    assert_equal "Polimento: o preço precisa ser maior que zero.", r["errors"].first
    assert_equal 0, CarWash.find(id).services.count
    assert manda(owner_onboarding_services_path, car_wash_id: id,
                 services: { "0" => servico("Lavagem Simples", 45) })["success"]
    assert_equal 1, CarWash.find(id).services.count
  end

  test "cadastro retomado traz pra tela tudo o que já foi salvo" do
    id = cria["car_wash_id"]
    get owner_onboarding_path
    retomado = JSON.parse(response.body[/var RESUME = (\{.*\});/, 1])
    assert_equal 3, retomado["step"]
    assert_equal ["Lava Car Bonfim", "1482", "Rua do Bonfim", 1], retomado.values_at("name", "numero", "logradouro", "capacity_per_slot")
    assert_in_delta(-22.9, retomado["latitude"].to_f)

    manda owner_onboarding_hours_path, car_wash_id: id, hours: { "6" => dia("08:00", "14:00") }
    get owner_onboarding_path
    retomado = JSON.parse(response.body[/var RESUME = (\{.*\});/, 1])
    assert_equal 4, retomado["step"]
    assert_equal({ "6" => { "opens" => "08:00", "closes" => "14:00" } }, retomado["days"])
  end

  test "status manda pro app o que já foi salvo, só enquanto falta algo" do
    get owner_onboarding_status_path, as: :json
    assert_nil JSON.parse(response.body)["cadastro"]

    id = cria["car_wash_id"]
    manda owner_onboarding_hours_path, car_wash_id: id, hours: { "6" => dia("08:00", "14:00") }
    get owner_onboarding_status_path, as: :json
    salvo = JSON.parse(response.body)["cadastro"]
    assert_equal ["13070-712", "1482", 1], salvo.values_at("cep", "numero", "num_employees")
    assert_in_delta(-47.07, salvo["longitude"].to_f)
    assert_equal({ "6" => { "opens" => "08:00", "closes" => "14:00" } }, salvo["days"])

    manda owner_onboarding_services_path, car_wash_id: id, services: { "0" => servico("Lavagem Simples", 45) }
    get owner_onboarding_status_path, as: :json
    final = JSON.parse(response.body)
    assert_not final["needs_onboarding"]
    assert_nil final["cadastro"]
  end

  test "nome e descrição saem arrumados na configuração e em Meu negócio" do
    id = cria["car_wash_id"]
    manda owner_onboarding_hours_path, car_wash_id: id, hours: { "1" => dia }
    manda owner_onboarding_services_path, car_wash_id: id,
          services: { "0" => servico("lavagem de motor", 45).merge(description: "externa e PPF") }
    s = CarWash.find(id).services.first
    assert_equal ["Lavagem de Motor", "Externa e PPF"], [s.title, s.description]

    novo = { title: "aplicação de ppf", category: "Outros", description: "capô e teto", price: 900, duration: 120 }
    patch car_wash_path(id), params: { car_wash: { services_attributes: { "0" => novo } } }, as: :json
    assert_response :success
    patch owner_car_wash_path, params: { car_wash: { services_attributes: { "0" => novo.merge(title: "cera líquida") } } }, as: :json
    assert_response :success
    assert_equal ["Aplicação de PPF", "Cera Líquida", "Lavagem de Motor"], CarWash.find(id).services.pluck(:title).sort
    assert_equal ["Capô e teto", "Externa e PPF"], CarWash.find(id).services.pluck(:description).uniq.sort
  end
end
