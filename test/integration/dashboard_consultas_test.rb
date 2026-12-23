require "test_helper"

# P0.6 — a home do dono não pode pagar pela vitrine dos clientes. Antes, toda
# abertura do dashboard montava as listas de lava-rápidos e as médias de
# avaliação de TODAS as lojas (2 consultas por loja), trabalho que o dono nem
# vê; com o banco lento, isso passava dos 30 s do rack-timeout e virava 500.
class DashboardConsultasTest < ActionDispatch::IntegrationTest
  test "dashboard do dono não varre as lojas da vitrine" do
    autor = cria_usuario
    40.times do
      cw = cria_lava_rapido
      s = cria_servico(cw)
      a = cria_agendamento(cw, s, autor, 2.days.ago, status: "attended")
      Review.new(car_wash: cw, user: autor, appointment: a, rating: 5).save(validate: false)
    end
    dono = cria_usuario(role: "owner")
    cria_servico(cria_lava_rapido(dono: dono))
    sign_in dono

    consultas = 0
    contador = ->(*, payload) { consultas += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
    ActiveSupport::Notifications.subscribed(contador, "sql.active_record") { get "/" }

    assert_response :success
    assert_operator consultas, :<, 40, "dashboard fez #{consultas} consultas"
  end
end
