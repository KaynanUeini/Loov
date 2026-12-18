require "test_helper"

# "Últimas mudanças" do painel do dono: o que saiu da agenda nas últimas 12 h
# e para onde foi o dinheiro. Só o dono recebe (fala de dinheiro).
class UltimasMudancasTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 18, 14, 0, 0)
    @cw  = cria_lava_rapido
    @svc = cria_servico(@cw, preco: 40)
    @cli = cria_usuario(full_name: "Juliana Torres")
  end

  teardown { travel_back }

  def agendamento(status, hora, **attrs)
    cria_agendamento(@cw, @svc, @cli, Time.zone.local(2026, 12, 18, hora, 0), status: status, **attrs)
  end

  test "cada caso diz o que aconteceu e o destino do dinheiro, mais recente primeiro" do
    lm = { tipo: "disponivel", prepayment_amount: 14, metodo_pagamento: "cartao" }
    agendamento("rejected", 15, cancellation_reason: "Box cheio", **lm).update_columns(updated_at: 50.minutes.ago)
    agendamento("cancelled", 16, cancelled_by_role: "client", **lm).update_columns(updated_at: 10.minutes.ago)
    agendamento("no_show", 11, prepayment_amount: 14, stripe_payment_intent_id: "pi_x").update_columns(updated_at: 30.minutes.ago)
    agendamento("cancelled", 17, tipo: "disponivel").update_columns(updated_at: 70.minutes.ago)
    agendamento("cancelled", 9, cancelled_by_role: "client").update_columns(updated_at: 13.hours.ago) # fora da janela

    itens = UltimasMudancas.para(@cw)
    assert_equal 4, itens.size
    assert_equal ["cliente", "falta", "recusa", "expirou"], itens.map { |i| i[:tipo] }
    assert_match "Juliana T. desistiu do Last Minute das 16:00", itens[0][:texto]
    assert_match "R$ 14,00 devolvidos", itens[0][:detalhe]
    assert_match "ficam com você", itens[1][:detalhe]
    assert_match "desfeita no cartão", itens[2][:detalhe]
    assert_match "motivo: box cheio", itens[2][:detalhe]
    assert_equal "nada foi cobrado", itens[3][:detalhe]
    assert_equal "13:50", itens[0][:hora]
  end

  test "falta desfeita aparece com o motivo" do
    agendamento("confirmed", 11, correcao_motivo: "Marquei errado", correcao_em: 5.minutes.ago)
    item = UltimasMudancas.para(@cw).first
    assert_equal "desfeito", item[:tipo]
    assert_match "Marquei errado", item[:detalhe]
  end

  test "vem no painel do dono e não no do atendente" do
    agendamento("cancelled", 16, cancelled_by_role: "client")
    sign_in @cw.user
    get owner_checkins_today_path, as: :json
    assert_response :success
    assert_equal 1, json["mudancas"].size

    atendente = cria_usuario(role: "attendant")
    AttendantInvitation.create!(car_wash: @cw, inviter: @cw.user, attendant: atendente, status: "accepted",
                                email: atendente.email, token: SecureRandom.hex(8))
    sign_in atendente
    get owner_checkins_today_path, as: :json
    assert_equal [], json["mudancas"]
  end
end
