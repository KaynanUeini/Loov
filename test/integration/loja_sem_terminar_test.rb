require "test_helper"

# Lava-rápido que não terminou o cadastro (sem horários ou sem serviços) não
# existe pro cliente: nem nas listas, nem na página, nem pra reservar.
class LojaSemTerminarTest < ActionDispatch::IntegrationTest
  PERTO = { latitude: -23.55, longitude: -46.63 }.freeze

  setup do
    CarWashesController::LISTA_GUARDADA.clear
    @pronta = cria_lava_rapido(name: "Loja Pronta")
    cria_servico(@pronta, categoria: "Lavagem")
    @sem_servico = cria_lava_rapido(name: "Loja Sem Servico")
    @sem_horario = cria_lava_rapido(name: "Loja Sem Horario")
    cria_servico(@sem_horario, categoria: "Lavagem")
    @sem_horario.operating_hours.destroy_all
    @so_local = CarWash.create!(user: cria_usuario(role: "owner"), name: "Loja So Local", address: "Rua A, 1",
                                capacity_per_slot: 1, **PERTO)
    @incompletas = [@sem_servico, @sem_horario, @so_local]
  end

  def assert_so_a_pronta(texto = response.body)
    assert_response :success
    assert_includes texto, @pronta.name
    @incompletas.each { |cw| assert_not_includes texto, cw.name }
  end

  test "perto de você, com e sem posição, e a busca" do
    [{}, PERTO, { search: "Loja" }].each do |filtro|
      get car_washes_path(format: :json), params: filtro
      assert_equal [@pronta.id], json.map { |l| l["id"] }, filtro.inspect
    end
  end

  test "home do visitante e do cliente" do
    get root_path
    assert_so_a_pronta
    # Logado, a lista vem do /car_washes.json (teste acima).
    sign_in cria_usuario
    [PERTO, { search: "Loja" }].each do |filtro|
      get root_path, params: filtro
      assert_response :success
      @incompletas.each { |cw| assert_not_includes response.body, cw.name }
    end
  end

  test "last minute" do
    sign_in cria_usuario
    travel_to Time.current.in_time_zone("America/Sao_Paulo").change(hour: 10) do
      get disponivel_index_path(format: :json), params: PERTO
      assert_so_a_pronta
    end
  end

  test "página da loja é 404 pro cliente" do
    @incompletas.each { |cw| get car_wash_path(cw); assert_response :not_found }
    get car_wash_path(@pronta)
    assert_response :success
  end

  test "favoritar e lista de favoritos" do
    sign_in cliente = cria_usuario
    cliente.favorite_car_washes.create!(car_wash: @sem_servico)
    cliente.favorite_car_washes.create!(car_wash: @pronta)
    get client_favorites_path(format: :json)
    assert_equal [@pronta.id], json.map { |l| l["id"] }
    post client_favorites_path, params: { car_wash_id: @so_local.id }, as: :json
    assert_response :not_found
  end

  test "fidelidade perto de você" do
    [@pronta, @sem_servico].each { |cw| cw.create_loyalty_program!(active: true, visits_required: 5, reward_description: "Lavagem") }
    sign_in cria_usuario
    get client_loyalty_cards_nearby_path, params: PERTO, as: :json
    assert_so_a_pronta
  end

  test "reserva direta é recusada" do
    servico = @sem_horario.services.first
    sign_in cria_usuario
    assert_no_difference -> { Appointment.count } do
      post appointments_path, params: { car_wash_id: @sem_horario.id, service_id: servico.id, scheduled_at: 1.day.from_now.iso8601 }, as: :json
      assert_response :not_found
      post disponivel_index_path, params: { car_wash_id: @sem_horario.id, service_id: servico.id,
                                            slot: 30.minutes.from_now.iso8601, pagamento: "pix", **PERTO }, as: :json
      assert_response :not_found
    end
  end

  test "aparece assim que o último passo é salvo" do
    cria_servico(@sem_servico)
    get car_washes_path(format: :json)
    assert_equal [@pronta.id, @sem_servico.id].sort, json.map { |l| l["id"] }.sort
    get car_wash_path(@sem_servico)
    assert_response :success
  end

  test "quem já atendeu mantém a página, mas sai das listas sem horários" do
    cria_agendamento(@pronta, @pronta.services.first, cria_usuario, 2.days.ago, status: "attended")
    @pronta.operating_hours.destroy_all
    get car_wash_path(@pronta)
    assert_response :success
    get car_washes_path(format: :json)
    assert_empty json
  end
end
