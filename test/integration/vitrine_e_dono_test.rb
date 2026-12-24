require "test_helper"

# P1.3 pausa na vitrine, P2.2 rota do cliente para o dono, P3.5 404 da Loov.
class VitrineEDonoTest < ActionDispatch::IntegrationTest
  setup do
    @cw = cria_lava_rapido
    cria_servico(@cw)
    @cliente = cria_usuario
  end

  test "loja pausada aparece como pausada, com a volta, na página e na lista" do
    travel_to Time.zone.local(2026, 12, 18, 15, 0) do
      @cw.pausar!(30)
      sign_in @cliente
      get car_wash_path(@cw), as: :json
      assert_response :success
      assert json["pausado"]
      assert_equal "15:30", json["pausado_ate"]
      refute json["disponivel_eligible"]

      get car_washes_path, as: :json
      item = json.find { |c| c["id"] == @cw.id }
      refute item["open_now"], "pausada não entra em Aberto agora"
      assert_equal "15:30", item["pausado_ate"]

      @cw.retomar! if @cw.respond_to?(:retomar!)
      @cw.update!(paused_until: nil, paused_at: nil)
      get car_wash_path(@cw), as: :json
      refute json["pausado"]
      assert json["open_now"]
    end
  end

  test "dono que abre Meus agendamentos vai para a Agenda da loja" do
    sign_in @cw.user
    get appointments_path
    assert_redirected_to owner_car_wash_appointments_path
  end

  # Perto de você no computador: a home entrega a lista com o mapa, e cada
  # arquivo que o mapa pede (biblioteca e fontes dos nomes) está no site.
  test "home do cliente traz o mapa do Perto de você com os arquivos dele" do
    sign_in @cliente
    get root_path(latitude: -23.55, longitude: -46.63)
    assert_response :success
    assert_includes response.body, "window.LoovPerto"
    assert_includes response.body, "window.LoovMapa"

    fontes = response.body.scan(%r{/vendor/fontes-mapa/[\w-]+\.woff2}).uniq
    assert_equal 3, fontes.size
    lib = response.body[%r{/vendor/maplibre-gl-[\d.]+/maplibre-gl}]
    (fontes + ["#{lib}.js", "#{lib}.css"]).each do |arquivo|
      assert File.exist?(Rails.root.join("public", arquivo.delete_prefix("/"))), "falta #{arquivo}"
    end
  end

  test "páginas de erro estáticas em português com a marca" do
    %w[404 422 500].each do |codigo|
      html = File.read(Rails.root.join("public", "#{codigo}.html"))
      assert_includes html, 'lang="pt-BR"'
      assert_includes html, "loov"
      assert_includes html, 'href="/"'
      refute_includes html, "We're sorry"
    end
  end
end

class ConfiguracaoDoDonoTest < ActiveSupport::TestCase
  test "preço zero e capacidade fora de 1 a 99 são recusados com mensagem" do
    cw = cria_lava_rapido
    s = cw.services.new(title: "Grátis", duration: 30, price: 0)
    refute s.valid?
    assert_includes s.errors[:price].join, "maior que zero"

    cw.capacity_per_slot = 999
    refute cw.valid?
    assert_includes cw.errors[:capacity_per_slot].join, "1 a 99"
    cw.capacity_per_slot = 0
    refute cw.valid?

    oh = cw.operating_hours.first
    oh.capacity = 150
    refute oh.valid?
  end

  test "serviço antigo com preço zero continua editável em outros campos" do
    cw = cria_lava_rapido
    s = cria_servico(cw, preco: 10)
    s.update_column(:price, 0)
    assert s.reload.update(title: "Novo nome")
  end
end
