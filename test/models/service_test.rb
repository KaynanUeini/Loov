require "test_helper"

class ServiceTest < ActiveSupport::TestCase
  test "nome: maiúscula em cada palavra, ligação minúscula, sigla preservada" do
    {
      "lavagem simples"          => "Lavagem Simples",
      "  lavagem   de motor "    => "Lavagem de Motor",
      "Lavagem De Motor"         => "Lavagem de Motor",
      "LAVAGEM COMPLETA"         => "Lavagem Completa",
      "lavagem a seco"           => "Lavagem a Seco",
      "Pacote A"                 => "Pacote A",
      "aplicação de ppf"         => "Aplicação de PPF",
      "APLICAÇÃO DE PPF"         => "Aplicação de PPF",
      "Película NXT frontal"     => "Película NXT Frontal",
      "higienização e proteção"  => "Higienização e Proteção",
      "oxi-sanitização"          => "Oxi-sanitização",
      "cera/polimento (suv)"     => "Cera/Polimento (SUV)",
      "polimento 3M"             => "Polimento 3M",
      "água e cera"              => "Água e Cera",
      "de tudo um pouco"         => "De Tudo Um Pouco"
    }.each { |digitado, certo| assert_equal certo, Service.arruma_titulo(digitado) }
  end

  test "incluído: só a primeira letra muda" do
    assert_equal "Externa, aspiração e cera 3M", Service.arruma_descricao(" externa, aspiração e cera 3M ")
    assert_equal "Água quente", Service.arruma_descricao("água quente")
    assert_nil Service.arruma_descricao("  ")
  end

  test "serviço antigo só muda quando o nome é editado" do
    s = cria_servico(cria_lava_rapido)
    s.update_columns(title: "lavagem DE motor", description: "externa")
    s.reload.update!(price: 60)
    assert_equal ["lavagem DE motor", "externa"], [s.title, s.description]
    s.update!(title: "lavagem de motor completa")
    assert_equal ["Lavagem de Motor Completa", "externa"], [s.title, s.description]
  end

  test "nome vazio continua recusado" do
    s = cria_servico(cria_lava_rapido)
    assert_not s.update(title: "   ")
  end
end
