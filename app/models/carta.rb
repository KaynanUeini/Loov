# Catálogo das Cartas Loov (sem tabela: as cartas são fixas por série).
#
# A cada LAVAGENS_POR_CARTA lavagens concluídas (status "attended") o
# cliente ganha o direito de abrir uma carta. Ele escolhe uma carta virada,
# sem saber qual é; o servidor sorteia pelo peso da raridade e grava em
# UserCard. Qualquer carta que ele tenha pode virar o carro da rota.
#
# Imagens (public/cartas/<modelo>/):
#   <cor>_p00.webp  — o carro de frente pra câmera (imagem parada, carrega primeiro)
#   <cor>_giro.webp — folha com os 49 ângulos (giro de -24° a +24°, de 1 em 1),
#                     em COLUNAS por linha; a carta mostra um quadro inteiro por vez
#                     (sem fundir dois, então não fica fantasma)
# Renders: blender/polo2019/render_pop.py (GIROS=...) e blender/folha_giro.py.
class Carta
  LAVAGENS_POR_CARTA = 10
  GIROS = (-24..24).to_a.freeze
  COLUNAS = 7

  # proporção (largura/altura) de cada quadro do giro, por modelo
  MODELOS = {
    "pollux" => { proporcao: 2.616 },
    "vesper" => { proporcao: 2.616 }
  }.freeze

  # Raridade: peso no sorteio, rótulo e o tema da carta (cores da Loov)
  RARIDADES = {
    "comum"    => { peso: 60, rotulo: "Comum",    tema: "creme"     },
    "rara"     => { peso: 30, rotulo: "Rara",     tema: "oceano"    },
    "lendaria" => { peso: 10, rotulo: "Lendária", tema: "obsidiana" }
  }.freeze

  # chave => dados. pintura: cor da carroceria do carro 3D da rota (hex).
  CATALOGO = {
    "pollux-vermelho" => { modelo: "pollux", nome: "Pollux", tipo: "Hatch", descricao: "compacto · 2019",
                           cor: "vermelho", cor_nome: "Vermelho", raridade: "comum",    serie: "01", numero: "001",
                           aro: 17, portas: 5, pintura: "#a3151b" },
    "pollux-branco"   => { modelo: "pollux", nome: "Pollux", tipo: "Hatch", descricao: "compacto · 2019",
                           cor: "branco",   cor_nome: "Branco",   raridade: "rara",     serie: "01", numero: "002",
                           aro: 17, portas: 5, pintura: "#e9e8e2" },
    "pollux-azul"     => { modelo: "pollux", nome: "Pollux", tipo: "Hatch", descricao: "compacto · 2019",
                           cor: "azul",     cor_nome: "Azul",     raridade: "lendaria", serie: "01", numero: "003",
                           aro: 17, portas: 5, pintura: "#173a8c" },
    "vesper-amarelo"  => { modelo: "vesper", nome: "Vesper", tipo: "Esportivo", descricao: "coupé · 2012",
                           cor: "amarelo",  cor_nome: "Amarelo",  raridade: "comum",    serie: "01", numero: "004",
                           aro: 19, portas: 2, pintura: "#e0a400", modelo_3d: "esportivo" },
    "vesper-prata"    => { modelo: "vesper", nome: "Vesper", tipo: "Esportivo", descricao: "coupé · 2012",
                           cor: "prata",    cor_nome: "Prata",    raridade: "rara",     serie: "01", numero: "005",
                           aro: 19, portas: 2, pintura: "#b9bcc0", modelo_3d: "esportivo" },
    "vesper-preto"    => { modelo: "vesper", nome: "Vesper", tipo: "Esportivo", descricao: "coupé · 2012",
                           cor: "preto",    cor_nome: "Preto",    raridade: "lendaria", serie: "01", numero: "006",
                           aro: 19, portas: 2, pintura: "#141416", modelo_3d: "esportivo" }
  }.freeze

  def self.chaves = CATALOGO.keys
  def self.existe?(chave) = CATALOGO.key?(chave.to_s)

  # Sorteio pelo peso da raridade (SecureRandom: o cliente não adivinha)
  def self.sortear
    pesos = CATALOGO.map { |k, c| [k, RARIDADES[c[:raridade]][:peso]] }
    alvo  = SecureRandom.random_number(pesos.sum(&:last))
    pesos.each { |k, p| return k if (alvo -= p) < 0 }
    pesos.last.first
  end

  # Dados de uma carta pro front (JSON e views)
  def self.dados(chave)
    c = CATALOGO[chave.to_s] or return nil
    r = RARIDADES[c[:raridade]]
    base = "/cartas/#{c[:modelo]}/#{c[:cor]}"
    c.merge(chave: chave.to_s, raridade_rotulo: r[:rotulo], tema: r[:tema],
            imagem: "#{base}_p00.webp", giro: "#{base}_giro.webp", giro_n: GIROS.size, giro_colunas: COLUNAS,
            giro_min: GIROS.first, proporcao: MODELOS.dig(c[:modelo], :proporcao),
            modelo_3d: c[:modelo_3d] || "hatch", total_raridade: total_por_raridade(c[:raridade]))
  end

  # Quantas cartas da série tem essa raridade (o "existem" da carta)
  def self.total_por_raridade(raridade)
    CATALOGO.count { |_, c| c[:raridade] == raridade }
  end
end
