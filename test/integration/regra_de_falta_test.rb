require "test_helper"

# Regra de falta (decidida em 18/12): falta só a partir de 15 min depois do
# horário, o valor pago fica com o lava-rápido, e desfazer pede motivo e
# confere a capacidade do horário.
class RegraDeFaltaTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  setup do
    travel_to Time.zone.local(2026, 12, 18, 14, 0, 0)
    @cw      = cria_lava_rapido(capacidade: 1)
    @servico = cria_servico(@cw, duracao: 60, preco: 50)
    @cliente = cria_usuario
    @a = cria_agendamento(@cw, @servico, @cliente, Time.zone.local(2026, 12, 18, 14, 0))
    sign_in @cw.user
  end

  teardown { travel_back }

  test "falta antes de 15 min é recusada; depois, é aceita" do
    travel 14.minutes
    patch owner_checkin_no_show_path(@a), as: :json
    assert_response :unprocessable_entity
    assert_equal "cedo_pra_falta", json["code"]
    assert_match "14:15", json["error"]
    assert_equal "confirmed", @a.reload.status

    travel 1.minute
    patch owner_checkin_no_show_path(@a), as: :json
    assert_response :success
    assert_equal "no_show", @a.reload.status
  end

  test "falta não estorna o sinal pago" do
    @a.update_columns(prepayment_amount: 17.5, stripe_payment_intent_id: "pi_sinal")
    travel 20.minutes
    patch owner_checkin_no_show_path(@a), as: :json
    assert_response :success
    assert_empty StripeFake.chamadas(:refund)
    assert_empty StripeFake.chamadas(:cancel)
  end

  test "desfazer sem motivo é recusado no site" do
    travel 20.minutes
    patch owner_checkin_no_show_path(@a), as: :json
    patch owner_checkin_revert_path(@a), as: :json
    assert_response :unprocessable_entity
    assert_equal "motivo_obrigatorio", json["code"]
    assert_equal "no_show", @a.reload.status
  end

  test "desfazer com motivo volta a confirmado e registra a correção" do
    travel 20.minutes
    patch owner_checkin_no_show_path(@a), as: :json
    patch owner_checkin_revert_path(@a), params: { motivo: "Marquei o carro errado" }, as: :json
    assert_response :success
    @a.reload
    assert_equal "confirmed", @a.status
    assert_equal "Marquei o carro errado", @a.correcao_motivo
    assert_equal @cw.user_id, @a.correcao_por_id
    assert @a.correcao_em.present?
  end

  test "desfazer não passa da capacidade se a vaga já foi para outro carro" do
    travel 20.minutes
    patch owner_checkin_no_show_path(@a), as: :json
    # Capacidade 1: com a falta, entrou um avulso às 14:20.
    outro = cria_agendamento(@cw, @servico, cria_usuario, Time.current, status: "confirmed")
    patch owner_checkin_revert_path(@a), params: { motivo: "Engano" }, as: :json
    assert_response :unprocessable_entity
    assert_equal "sem_capacidade", json["code"]
    assert_equal "no_show", @a.reload.status
    assert_nil @a.correcao_motivo
    assert_equal "confirmed", outro.reload.status
  end
end
