require "test_helper"

# Varredura de 25/12: recado interno da IA não vai pro cliente, e o cartão de
# fidelidade não promete pra "próxima visita" quem ainda está juntando.
class VarreduraClienteTest < ActionDispatch::IntegrationTest
  setup { @cliente = cria_usuario }

  def chamado(rascunho)
    SupportTicket.create!(user: @cliente, category: "agendamento", description: "Oi", status: "open",
                          agent_draft: rascunho, agent_drafted_at: Time.current)
  end

  test "recado interno da IA não pode ser aprovado nem enviado" do
    sign_in cria_usuario(role: "admin")
    ["[A IA não sugeriu resposta: motivo de teste]", "[Escalado: precisa de humano]",
     "[Erro ao gerar o rascunho: Timeout]", "[A resposta da IA veio num formato inesperado. Tente de novo.]",
     "pending_cancel:1,2"].each do |recado|
      t = chamado(recado)
      assert_equal "recado", t.tipo_do_rascunho
      assert_no_difference -> { t.messages.count } do
        post "/admin/support_tickets/#{t.id}/approve_draft", as: :json
        assert_response :unprocessable_entity
        post "/admin/support_tickets/#{t.id}/approve_draft", params: { body: recado }, as: :json
        assert_response :unprocessable_entity
      end
    end
    assert_equal 0, SupportTicket.com_rascunho.count
  end

  test "rascunho com lacuna só sai completado; o pronto sai" do
    sign_in cria_usuario(role: "admin")
    lacuna = chamado("Oi! Seu estorno cai em [prazo].")
    assert_equal "completar", lacuna.tipo_do_rascunho
    post "/admin/support_tickets/#{lacuna.id}/approve_draft", as: :json
    assert_response :unprocessable_entity
    post "/admin/support_tickets/#{lacuna.id}/approve_draft", params: { body: "Cai em 5 dias." }, as: :json
    assert_response :success

    pronto = chamado("Oi! Já arrumamos.")
    assert_equal 1, SupportTicket.com_rascunho.where(id: pronto.id).count
    post "/admin/support_tickets/#{pronto.id}/approve_draft", as: :json
    assert_response :success
    assert_equal "Oi! Já arrumamos.", pronto.messages.last.body
  end

  test "fidelidade: a frase muda quando o cartão completa, inclusive em programa antigo" do
    cw = cria_lava_rapido
    sv = cria_servico(cw, titulo: "Lavagem Simples")
    lp = cw.create_loyalty_program!(active: true, visits_required: 2, reward_type: "free_service", reward_service: sv)
    lp.update_columns(reward_description: "Lavagem Simples grátis na próxima visita", created_at: 10.days.ago)
    lp = LoyaltyProgram.find(lp.id)

    um = cria_agendamento(cw, sv, @cliente, 5.days.ago, status: "attended")
    assert_equal "Lavagem Simples grátis ao completar 2 visitas", lp.cartao_para(@cliente)[:reward_description]
    dois = cria_agendamento(cw, sv, @cliente, 3.days.ago, status: "attended")
    assert_equal "Lavagem Simples grátis na próxima visita", lp.cartao_para(@cliente)[:reward_description]
    LoyaltyReward.where(car_wash_id: cw.id).delete_all
    assert_equal "Lavagem Simples grátis na próxima visita", lp.emitir_vale!(dois, avisar: false).description
    assert um

    lp.update!(reward_type: "percent", reward_value: 30)
    assert_equal "30% de desconto", LoyaltyProgram.find(lp.id).premio
    lp.update!(reward_type: "gift", reward_value: nil, reward_service_id: nil, reward_description: "Um cheirinho")
    assert_equal "Um cheirinho", LoyaltyProgram.find(lp.id).premio_no_cartao
  end

  test "agendamento passado sem resposta do dono não aparece como Confirmado" do
    cw = cria_lava_rapido
    sv = cria_servico(cw, duracao: 30)
    velho  = cria_agendamento(cw, sv, @cliente, 1.day.ago)
    agora  = cria_agendamento(cw, sv, @cliente, 40.minutes.ago)
    futuro = cria_agendamento(cw, sv, @cliente, 1.day.from_now)
    assert_equal "Horário encerrado", velho.situacao_para_cliente[:rotulo]
    assert_includes velho.situacao_para_cliente[:texto], "A avaliação aparece depois disso."
    assert_equal "Confirmado", agora.situacao_para_cliente[:rotulo]
    assert_equal "Confirmado", futuro.situacao_para_cliente[:rotulo]
    cw.create_loyalty_program!(active: true, visits_required: 5, reward_type: "percent", reward_value: 10)
    assert_includes Appointment.find(velho.id).situacao_para_cliente[:texto], "O carimbo e a avaliação aparecem"
    assert_equal "confirmed", velho.reload.status
  end
end
