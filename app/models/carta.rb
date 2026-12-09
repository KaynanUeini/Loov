# Catálogo das Cartas Loov (sem tabela: as cartas são fixas por série).
#
# A cada LAVAGENS_POR_CARTA lavagens concluídas (status "attended") o
# cliente ganha o direito de abrir uma carta. Ele escolhe uma carta virada,
# sem saber qual é; o servidor sorteia pelo peso da raridade e grava em
# UserCard. Qualquer carta que ele tenha pode virar o carro da rota.
#
# Imagens: public/cartas/<modelo>/<cor>_<giro>.webp — o carro renderizado em
# 13 ângulos (giro de -24° a +24°, de 4 em 4); a carta funde um quadro no
# outro conforme inclina (blender/polo2019/render_pop.py, GIROS=...).
class Carta
  LAVAGENS_POR_CARTA = 10
  GIROS = (-24..24).step(4).to_a.freeze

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
                           aro: 17, portas: 5, pintura: "#173a8c" }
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
    quadros = GIROS.to_h do |g|
      sufixo = (g.negative? ? "m" : "p") + format("%02d", g.abs)
      [g, "/cartas/#{c[:modelo]}/#{c[:cor]}_#{sufixo}.webp"]
    end
    c.merge(chave: chave.to_s, raridade_rotulo: r[:rotulo], tema: r[:tema], quadros: quadros,
            imagem: quadros[0], total_raridade: total_por_raridade(c[:raridade]))
  end

  # Quantas cartas da série tem essa raridade (o "existem" da carta)
  def self.total_por_raridade(raridade)
    CATALOGO.count { |_, c| c[:raridade] == raridade }
  end
end
