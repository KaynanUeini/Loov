require "test_helper"

# P0.1 — criação do agendamento comum: duplicidade, idempotência e capacidade.
class AgendamentoComumTest < ActionDispatch::IntegrationTest
  setup do
    @cw      = cria_lava_rapido(capacidade: 2)
    @servico = cria_servico(@cw, duracao: 30)
    @cliente = cria_usuario
    @dia     = (Time.current.in_time_zone("America/Sao_Paulo") + 1.day).to_date
    sign_in @cliente
  end

  def agenda(hora: "10:00", servico: @servico, cw: @cw, chave: nil, dia: @dia)
    post car_wash_appointments_path(cw), as: :json,
         params: { appointment: { car_wash_id: cw.id, service_id: servico.id, date: dia.iso8601, time: hora }, idempotency_key: chave }.compact
  end

  def ativos
    Appointment.where(car_wash: @cw, status: %w[confirmed awaiting_payment])
  end

  test "cria agendamento comum" do
    agenda
    assert_response :created
    assert_equal 1, ativos.count
  end

  test "segundo pedido idêntico do mesmo cliente é recusado com aviso de duplicidade" do
    agenda(chave: "aba-1")
    assert_response :created
    agenda(chave: "aba-2")
    assert_response :conflict
    assert_equal "duplicate", json["code"]
    assert_equal 1, ativos.count
  end

  test "retry com a mesma chave devolve o mesmo agendamento sem criar outro" do
    agenda(chave: "tentativa-1")
    primeiro = json["appointment_id"]
    agenda(chave: "tentativa-1")
    assert_response :created
    assert_equal primeiro, json["appointment_id"]
    assert_equal 1, ativos.count
  end

  test "capacidade 1: segundo cliente no mesmo horário é recusado" do
    @cw.update!(capacity_per_slot: 1)
    agenda
    assert_response :created
    sign_in cria_usuario
    agenda
    assert_response :conflict
    assert_equal 1, ativos.count
  end

  test "capacidade 2: terceiro cliente é recusado e a grade tira o horário" do
    agenda
    sign_in cria_usuario
    agenda
    assert_response :created
    sign_in cria_usuario
    agenda
    assert_response :conflict
    assert_equal 2, ativos.count

    get available_times_car_wash_path(@cw), params: { date: @dia.iso8601, service_id: @servico.id, duration: 30 }, as: :json
    horarios = json.map { |h| h["time"] }
    assert_not_includes horarios, "10:00"
    assert_includes horarios, "10:30"
  end

  test "serviços que só encostam não somam capacidade (pico, não sobreposição)" do
    @cw.update!(capacity_per_slot: 1)
    longo = cria_servico(@cw, titulo: "Lavagem Completa", duracao: 60)
    # 09:30-10:00 e 10:30-11:30 ocupados; 10:00-10:30 está livre.
    cria_agendamento(@cw, @servico, cria_usuario, Time.zone.local(@dia.year, @dia.month, @dia.day, 9, 30))
    cria_agendamento(@cw, longo, cria_usuario, Time.zone.local(@dia.year, @dia.month, @dia.day, 10, 30))
    get available_times_car_wash_path(@cw), params: { date: @dia.iso8601, service_id: @servico.id, duration: 30 }, as: :json
    assert_includes json.map { |h| h["time"] }, "10:00"
    agenda(hora: "10:00")
    assert_response :created
    # A Completa (60 min) às 10:00 bateria na de 10:30.
    sign_in cria_usuario
    agenda(hora: "09:00", servico: longo)
    assert_response :conflict
  end

  test "serviço de outro lava-rápido é recusado" do
    outro = cria_lava_rapido
    alheio = cria_servico(outro, preco: 1)
    agenda(servico: alheio)
    assert_response :not_found
    assert_equal 0, Appointment.count
  end

  test "lava-rápido desativado não aceita agendamento" do
    @cw.update!(active: false)
    agenda
    assert_response :not_found
    assert_equal 0, Appointment.count
  end

  test "horário no passado é recusado" do
    agenda(dia: Date.yesterday)
    assert_response :unprocessable_entity
    assert_equal 0, Appointment.count
  end

  test "cancelado não conta como duplicado: pode marcar de novo" do
    agenda
    Appointment.last.update_columns(status: "cancelled")
    agenda
    assert_response :created
  end

  test "grade: serviço de outra loja, data passada e duração inventada" do
    alheio = cria_servico(cria_lava_rapido)
    get available_times_car_wash_path(@cw), params: { date: @dia.iso8601, service_id: alheio.id, duration: 30 }, as: :json
    assert_response :not_found

    get available_times_car_wash_path(@cw), params: { date: (Date.current - 2).iso8601, service_id: @servico.id, duration: 30 }, as: :json
    assert_equal [], json

    # Fecha 23:59: um serviço de 30 min cabe às 23:00; com "duration=5" o
    # cliente tentava ver 23:30 como se coubesse — a duração é a do serviço.
    get available_times_car_wash_path(@cw), params: { date: @dia.iso8601, service_id: @servico.id, duration: 5 }, as: :json
    assert_includes json.map { |h| h["time"] }, "23:00"
    assert_not_includes json.map { |h| h["time"] }, "23:59"
  end

  test "horários livres aparecem pra quem ainda não entrou" do
    # Antes a grade pedia login e a página de quem não entrou dizia
    # "Sem horários livres hoje" com a agenda aberta.
    sign_out @cliente
    get available_times_car_wash_path(@cw), params: { date: @dia.iso8601, service_id: @servico.id }, as: :json
    assert_response :success
    assert_includes json.map { |h| h["time"] }, "10:00"
    # Agendar continua pedindo login.
    agenda
    assert_response :unauthorized
  end

  test "cancelar agendamento comum diz o que aconteceu com o sinal" do
    agenda
    a = Appointment.last
    a.update_columns(stripe_payment_intent_id: "pi_x", prepayment_amount: 17.5)
    delete cancel_appointment_path(a), as: :json
    assert_response :success
    assert_match "estornado", json["message"]
    assert_match "17,50", json["message"]
    assert_equal "cancelled", a.reload.status
  end
end
