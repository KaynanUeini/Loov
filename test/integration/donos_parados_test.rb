require "test_helper"

# Lista "Donos que não terminaram" do admin: quem criou a conta de dono e
# parou antes de ter lava-rápido com horários e serviços, com o WhatsApp
# pronto pro wa.me.
class DonosParadosTest < ActionDispatch::IntegrationTest
  test "lista quem parou, em qual passo, e deixa de fora quem terminou" do
    sem_lava = cria_usuario(role: "owner", full_name: "Ana Sem Lava", phone: "(11) 98765-4321")
    sem_serv = cria_usuario(role: "owner", full_name: "Bia Sem Servico", phone: nil)
    cria_lava_rapido(dono: sem_serv, name: "Lava da Bia")
    pronto = cria_usuario(role: "owner", full_name: "Caio Pronto")
    cria_servico(cria_lava_rapido(dono: pronto))
    cria_usuario(role: "owner", full_name: "Excluido", email: "x#{SecureRandom.hex(2)}@apagado.invalid")

    sign_in cria_usuario(role: "admin")
    get parados_admin_car_washes_path, as: :json
    assert_response :success
    por_nome = response.parsed_body.index_by { |u| u["nome"] }

    assert_equal "lava_rapido", por_nome["Ana Sem Lava"]["etapa"]
    assert_equal "5511987654321", por_nome["Ana Sem Lava"]["whatsapp"]
    assert_equal "servicos", por_nome["Bia Sem Servico"]["etapa"]
    assert_equal "Lava da Bia", por_nome["Bia Sem Servico"]["lava"]
    assert_nil por_nome["Bia Sem Servico"]["whatsapp"]
    assert_not por_nome.key?("Caio Pronto")
    assert_not por_nome.key?("Excluido")
  end

  test "só o admin vê" do
    sign_in cria_usuario(role: "owner")
    get parados_admin_car_washes_path, as: :json
    assert_not_equal 200, response.status
  end
end
