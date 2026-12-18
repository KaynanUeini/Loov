require "test_helper"

# Decisão de produto: agendamento idêntico do mesmo cliente é bloqueado; um
# segundo carro no mesmo horário só entra pelo "Agendar outro carro", com outra
# placa. Capacidade e limite do dia continuam valendo.
class OutroCarroTest < ActionDispatch::IntegrationTest
  setup do
    @cw      = cria_lava_rapido(capacidade: 2)
    @servico = cria_servico(@cw, duracao: 30)
    @cliente = cria_usuario
    @cliente.update_columns(vehicle_plate: "ABC1D23", vehicle_model: "Gol")
    @dia     = (Time.current.in_time_zone("America/Sao_Paulo") + 1.day).to_date
    sign_in @cliente
  end

  def agenda(placa: nil, modelo: nil, chave: nil)
    post car_wash_appointments_path(@cw), as: :json,
         params: { appointment: { car_wash_id: @cw.id, service_id: @servico.id, date: @dia.iso8601, time: "10:00",
                                  vehicle_plate: placa, vehicle_model: modelo }.compact,
                   idempotency_key: chave }.compact
  end

  def ativos
    Appointment.where(car_wash: @cw, status: %w[confirmed awaiting_payment])
  end

  test "duplicado oferece o outro carro" do
    agenda
    agenda
    assert_response :conflict
    assert_equal "duplicate", json["code"]
    assert json["outro_carro"]
  end

  test "outro carro com outra placa entra no mesmo horário" do
    agenda
    agenda(placa: "xyz-9k88", modelo: "Onix")
    assert_response :created
    assert_equal 2, ativos.count
    novo = ativos.order(:id).last
    assert_equal "XYZ9K88", novo.placa_do_carro
    assert_equal "Onix", novo.modelo_do_carro
    assert_equal "ABC1D23", ativos.order(:id).first.placa_do_carro
  end

  test "mesma placa do perfil continua sendo duplicado" do
    agenda
    agenda(placa: "ABC1D23")
    assert_response :conflict
    assert_equal "duplicate", json["code"]
  end

  test "a mesma placa extra duas vezes é duplicado" do
    agenda
    agenda(placa: "XYZ9K88", chave: "a")
    assert_response :created
    agenda(placa: "XYZ9K88", chave: "b")
    assert_response :conflict
    assert_equal 2, ativos.count
  end

  test "placa inválida é recusada" do
    agenda
    agenda(placa: "12345")
    assert_response :unprocessable_entity
    assert_equal "invalid_plate", json["code"]
  end

  test "outro carro respeita a capacidade" do
    @cw.update!(capacity_per_slot: 1)
    agenda
    agenda(placa: "XYZ9K88")
    assert_response :conflict
    assert_equal "slot_full", json["code"]
  end

  test "cliente sem placa no perfil também pode agendar outro carro" do
    @cliente.update_columns(vehicle_plate: nil)
    agenda
    agenda
    assert_response :conflict
    agenda(placa: "XYZ9K88")
    assert_response :created
  end
end
