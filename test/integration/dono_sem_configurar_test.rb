require "test_helper"

# Dono que ainda não terminou a configuração (local, operação, horários e
# serviços): nenhuma página do painel abre, e o menu não oferece nenhuma.
class DonoSemConfigurarTest < ActionDispatch::IntegrationTest
  setup do
    @dono = cria_usuario(role: "owner", full_name: "Dono Novo")
    sign_in @dono
  end

  def loja_so_com_horario = cria_lava_rapido(dono: @dono)

  def paginas(cw = nil)
    fixas = [root_path, new_car_wash_path, owner_car_wash_appointments_path, owner_monthly_costs_path,
             owner_financial_tracking_path, owner_financial_report_path, owner_notifications_path,
             owner_ficha_path, suporte_path, edit_user_registration_path]
    cw ? fixas + [manage_car_wash_path(cw), edit_car_wash_path(cw), car_wash_path(cw)] : fixas
  end

  def assert_barrado(caminhos)
    caminhos.each do |c|
      get c
      assert_redirected_to owner_onboarding_path, "#{c} abriu sem a configuração pronta"
    end
  end

  test "sem lava-rápido, nada abre" do
    assert_barrado paginas
  end

  test "com local e operação salvos, continua fechado" do
    cw = CarWash.create!(user: @dono, name: "Lava", address: "Rua A, 1", capacity_per_slot: 1, latitude: -23.5, longitude: -46.6)
    assert_barrado paginas(cw)
  end

  test "faltando só os serviços, continua fechado" do
    assert_barrado paginas(loja_so_com_horario)
  end

  test "o menu da configuração não oferece o painel" do
    cw = loja_so_com_horario
    [owner_onboarding_path, ajuda_path].each do |pagina|
      get pagina
      assert_response :success
      [manage_car_wash_path(cw), new_car_wash_path, owner_car_wash_appointments_path, owner_monthly_costs_path,
       owner_financial_tracking_path, edit_user_registration_path].each do |c|
        assert_select ".loov-nav a[href='#{c}'], #um a[href='#{c}']", 0, "#{c} no menu de #{pagina}"
      end
      assert_select "#nav-bell-btn", 0
      assert_select "#um a[href='#{owner_onboarding_path}']", 1
      assert_select "#um .um-sair", 1
    end
  end

  test "terminou: o painel e o menu abrem na hora" do
    cria_servico(cw = loja_so_com_horario)
    get root_path
    assert_response :success
    assert_select "#um a[href='#{owner_car_wash_appointments_path}']", 1
    assert_select "#um a[href='#{manage_car_wash_path(cw)}']", 1
    get owner_onboarding_path
    assert_redirected_to root_path
  end

  test "quem já atendeu e apagou os horários não fica preso" do
    cw = loja_so_com_horario
    cria_agendamento(cw, cria_servico(cw), cria_usuario, 2.days.ago, status: "attended")
    cw.operating_hours.destroy_all
    get manage_car_wash_path(cw)
    assert_response :success
    get owner_onboarding_status_path, as: :json
    assert_equal [true, false], json.values_at("needs_onboarding", "bloqueado")
  end

  test "o app recebe se está bloqueado" do
    get owner_onboarding_status_path, as: :json
    assert json["bloqueado"]
    cria_servico(loja_so_com_horario)
    get owner_onboarding_status_path, as: :json
    assert_not json["bloqueado"]
  end

  test "cliente não é afetado" do
    sign_out @dono
    sign_in cria_usuario
    get root_path
    assert_response :success
  end
end
