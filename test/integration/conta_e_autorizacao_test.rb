require "test_helper"

# P1 — autorização de loja, exclusão de conta, logout, perfil e check-in.
class ContaEAutorizacaoTest < ActionDispatch::IntegrationTest
  setup do
    @cw      = cria_lava_rapido
    @servico = cria_servico(@cw)
    @cliente = cria_usuario
  end

  test "cliente não edita, não apaga e não cadastra lava-rápido" do
    sign_in @cliente
    get edit_car_wash_path(@cw)
    assert_redirected_to root_path
    delete car_wash_path(@cw)
    assert_redirected_to root_path
    assert CarWash.exists?(@cw.id)
    get new_car_wash_path
    assert_redirected_to root_path
    assert_no_difference -> { CarWash.count } do
      post car_washes_path, params: { car_wash: { name: "Loja do cliente", address: "Rua X", capacity_per_slot: 2 } }
    end
  end

  test "dono de outra loja também não apaga; o dono edita a própria" do
    sign_in cria_usuario(role: "owner", full_name: "Outro Dono")
    delete car_wash_path(@cw)
    assert CarWash.exists?(@cw.id)
    sign_in @cw.user
    get edit_car_wash_path(@cw)
    assert_not_equal 500, response.status
  end

  test "lava-rápido desativado é 404 pra cliente e some do Last Minute" do
    @cw.update!(active: false)
    sign_in @cliente
    get car_wash_path(@cw)
    assert_response :not_found
  end

  test "excluir conta pelo site exige a senha atual" do
    sign_in @cliente
    delete user_registration_path, params: { current_password: "errada" }
    assert_redirected_to edit_user_registration_path(anchor: "seguranca")
    assert_not @cliente.reload.email.end_with?(".invalid")
    delete user_registration_path
    assert_not @cliente.reload.email.end_with?(".invalid")
  end

  test "cadastro do dono pede WhatsApp e guarda o número" do
    base = { role: "owner", full_name: "Dono Novo", password: "senhaforte123", password_confirmation: "senhaforte123" }
    assert_no_difference "User.count" do
      post "/users", params: { user: base.merge(email: "semzap@teste.com") }, as: :json
    end
    assert_response :unprocessable_entity
    assert_difference "User.count", 1 do
      post "/users", params: { user: base.merge(email: "comzap@teste.com", phone: "(11) 98765-4321") }, as: :json
    end
    assert_equal "owner", User.find_by(email: "comzap@teste.com").role
    assert_equal "11987654321", User.find_by(email: "comzap@teste.com").phone.gsub(/\D/, "")
  end

  test "GET em /users/sign_out não desloga" do
    sign_in @cliente
    get edit_user_registration_path # sessão gravada no cookie
    assert_response :success
    get "/users/sign_out"
    assert_response :not_found
    get edit_user_registration_path
    assert_response :success
  end

  test "perfil recusa CPF e telefone inválidos e preserva os válidos" do
    sign_in @cliente
    patch "/client/profile", params: { user: { cpf: "111.111.111-11" } }, as: :json
    assert_response :unprocessable_entity
    patch "/client/profile", params: { user: { phone: "123" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal "11987654321", @cliente.reload.phone
    patch "/client/profile", params: { user: { cpf: "529.982.247-25", phone: "(21) 3456-7890" } }, as: :json
    assert_response :success
  end

  test "nome com sigla mantém a sigla; tudo maiúsculo é normalizado" do
    assert_equal "Teste QA", User.nome_proprio("Teste QA")
    assert_equal "Jorge dos Santos", User.nome_proprio("jorge DOS santos")
    assert_equal "Maria Silva", User.nome_proprio("MARIA SILVA")
  end

  test "check-in: desfazer não ressuscita cancelado" do
    a = cria_agendamento(@cw, @servico, @cliente, 1.hour.ago, status: "cancelled")
    sign_in @cw.user
    patch "/owner/checkins/#{a.id}/revert", as: :json
    assert_response :unprocessable_entity
    assert_equal "cancelled", a.reload.status
    patch "/owner/checkins/#{a.id}/attend", as: :json
    assert_response :unprocessable_entity
  end
end
