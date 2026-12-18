require "test_helper"

# Pedidos simultâneos de verdade: cada thread usa a sua conexão com o banco,
# então os dados não podem ficar dentro da transação do teste. Tudo o que o
# teste cria é apagado no teardown.
class ConcorrenciaTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  setup do
    @cw      = cria_lava_rapido(capacidade: 2)
    @servico = cria_servico(@cw, duracao: 30)
    @cliente = cria_usuario
    @dia     = (Time.current.in_time_zone("America/Sao_Paulo") + 1.day).to_date
  end

  teardown do
    ids = [@cw.id]
    LoyaltyReward.where(car_wash_id: ids).delete_all if defined?(LoyaltyReward)
    Appointment.where(car_wash_id: ids).delete_all
    Service.where(car_wash_id: ids).delete_all
    OperatingHour.where(car_wash_id: ids).delete_all
    dono = @cw.user_id
    CarWash.where(id: ids).delete_all
    User.where(id: [dono, @cliente.id] + Array(@extras)).delete_all
  end

  # Uma sessão de navegador logada (cookie próprio), como uma aba.
  def aba(usuario)
    s = open_session
    s.post user_session_path, params: { user: { email: usuario.email, password: "senha12345" } }, as: :json
    s
  end

  def em_paralelo(abas)
    pronto = Queue.new
    threads = abas.each_with_index.map do |s, i|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          pronto.pop
          yield s, i
          s.response.status
        end
      end
    end
    abas.size.times { pronto << true }
    threads.map(&:value).sort
  end

  test "duas abas do mesmo cliente confirmando juntas criam um só agendamento" do
    abas = [aba(@cliente), aba(@cliente)]
    status = em_paralelo(abas) do |s, i|
      s.post car_wash_appointments_path(@cw), as: :json,
             params: { appointment: { car_wash_id: @cw.id, service_id: @servico.id, date: @dia.iso8601, time: "10:00" }, idempotency_key: "aba-#{i}" }
    end
    assert_equal [201, 409], status
    assert_equal 1, Appointment.where(car_wash: @cw, status: "confirmed").count
  end

  test "três clientes no mesmo horário com capacidade 2: só dois entram" do
    @extras = 2.times.map { cria_usuario.id }
    clientes = [@cliente] + User.where(id: @extras).to_a
    status = em_paralelo(clientes.map { |c| aba(c) }) do |s, _i|
      s.post car_wash_appointments_path(@cw), as: :json,
             params: { appointment: { car_wash_id: @cw.id, service_id: @servico.id, date: @dia.iso8601, time: "10:00" } }
    end
    assert_equal [201, 201, 409], status
    assert_equal 2, Appointment.where(car_wash: @cw, status: "confirmed").count
  end

  test "Last Minute: duas abas pedindo a mesma vaga juntas geram um pedido só" do
    @cliente.update_columns(stripe_customer_id: "cus_teste", stripe_payment_method_id: "pm_teste")
    slot = @cw.last_minute_slot(Time.current, @servico)
    skip "sem vaga de Last Minute neste horário do relógio" unless slot
    abas = [aba(@cliente), aba(@cliente)]
    em_paralelo(abas) do |s, _i|
      s.post disponivel_index_path, as: :json,
             params: { car_wash_id: @cw.id, service_id: @servico.id, slot: slot.iso8601, pagamento: "cartao",
                       latitude: -23.5505, longitude: -46.6333 }
    end
    ids = abas.map { |s| JSON.parse(s.response.body)["appointment_id"] }
    assert_equal 1, ids.uniq.size
    assert_equal 1, Appointment.where(user: @cliente).count
    assert_equal 1, StripeFake.chamadas(:create_payment_intent).size
  end
end
