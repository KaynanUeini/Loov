require "test_helper"

# P0.6 — o dashboard do dono (home "/") deu 500 das 23:01 às 23:05 e voltou
# sozinho às 23:07. Varre o dia com estados reais (atendido com comissão,
# Last Minute pendente, comum futuro, Hora Off/Pico ligadas, fechamento perto
# da meia-noite) e confere que nenhuma das telas/rotas do painel quebra.
class DashboardVarreduraTest < ActionDispatch::IntegrationTest
  ROTAS = %w[/ /owner/checkins/today /owner/car_wash /owner/nao_atendidos /owner/disponivel_acceptance /owner/pending_changes].freeze

  def monta(fecha_as:)
    dono = cria_usuario(role: "owner", full_name: "Dono Varredura")
    cw = CarWash.create!(user: dono, name: "Varredura #{SecureRandom.hex(2)}", address: "Rua X, 1", capacity_per_slot: 2,
                         latitude: -23.53, longitude: -46.79, hora_off_enabled: true, hora_pico_enabled: true)
    (0..6).each { |d| cw.operating_hours.create!(day_of_week: d, opens_at: "08:00", closes_at: fecha_as) }
    s = cria_servico(cw, titulo: "Lavagem Simples", preco: 34, categoria: "Lavagem")
    cli = cria_usuario
    [dono, cw, s, cli]
  end

  def varre(horarios, fecha_as:)
    dono, cw, s, cli = monta(fecha_as: fecha_as)
    sign_in dono
    falhas = []
    horarios.each do |t|
      travel_to(t) do
        hoje = Time.current
        Appointment.where(car_wash: cw).delete_all
        cria_agendamento(cw, s, cli, hoje.change(hour: 21, min: 30), status: "attended", tipo: "disponivel",
                         prepayment_amount: 11.9, commission_amount: 1.7, price_override: 34, attended_at: hoje.change(hour: 21, min: 40),
                         stripe_payment_intent_id: "pi_v#{SecureRandom.hex(3)}")
        cria_agendamento(cw, s, cli, hoje + 20.minutes, status: "pending_acceptance", tipo: "disponivel",
                         acceptance_expires_at: hoje + 2.minutes, prepayment_amount: 11.9, price_override: 34)
        cria_agendamento(cw, s, cli, hoje + 1.day, status: "confirmed")
        ROTAS.each do |r|
          get r, headers: (r == "/" ? {} : { "Accept" => "application/json" })
          falhas << "#{t.strftime('%H:%M')} #{r} -> #{response.status}" if response.status >= 500
        rescue => e
          falhas << "#{t.strftime('%H:%M')} #{r} -> #{e.class}: #{e.message.first(160)}"
        end
      end
    end
    falhas
  end

  def horarios_do_dia(dia)
    base = Time.find_zone("America/Sao_Paulo").local(dia.year, dia.month, dia.day)
    finos = (0..60).map { |m| base.change(hour: 22, min: 30) + m.minutes }
    grossos = (0...144).map { |i| base + (i * 10).minutes }
    (finos + grossos).uniq.sort
  end

  test "dashboard não quebra em nenhum horário (fecha 23:00)" do
    assert_empty varre(horarios_do_dia(Date.new(2026, 12, 17)), fecha_as: "23:00")
  end

  test "dashboard não quebra em nenhum horário (fecha 23:59)" do
    assert_empty varre(horarios_do_dia(Date.new(2026, 12, 17)), fecha_as: "23:59")
  end
end
