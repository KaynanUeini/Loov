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
#   showroom/<cor>_000.webp … _355.webp — giro de 360° (de 5 em 5°) no estúdio, pro
#                     Showroom da página Cartas (reserva pra quem não tem WebGL)
#   showroom3d/carro.glb — o mesmo modelo detalhado, pro Showroom 3D em tempo real
#                     (uma pintura por arquivo: o site troca a cor); showroom3d/sombra.png
#                     — sombra de contato assada (vista de cima)
#   story/<cor>.mp4   — vídeo do story do Instagram (a carta inclinando, 1080×1920, 6 s)
#   motor.mp3         — ronco do motor (só os modelos com som: true, hoje os F1). Gravações
#                       reais com licença CC0: Rigel (Freesound 41855, tom mais grave e assobio
#                       de turbo nossos, blender/cartas/som_motor.sh) e Arcturus (Freesound
#                       185152, V6 mais agudo e zumbido de híbrido, som_motor_arcturus.sh)
# Renders: blender/polo2019/render_pop.py (GIROS=...) e blender/folha_giro.py;
# o do Showroom, blender/cartas/render_showroom.py (giro) e exporta_showroom.py +
# sombra_showroom.py (3D); o do story, blender/cartas/gravar_story.js.
class Carta
  LAVAGENS_POR_CARTA = 10
  GIROS = (-24..24).to_a.freeze
  COLUNAS = 7
  SHOWROOM_PASSO = 5   # graus entre um quadro e outro do giro de 360°

  # Por modelo: a raridade é do carro (não da cor) e a proporção
  # (largura/altura) de cada quadro do giro. som: tem motor.mp3. credito: autor e
  # link do modelo 3D de base quando a licença pede atribuição (não aparece na carta:
  # fica na página /creditos, ligada no rodapé do site).
  MODELOS = {
    "pollux" => { raridade: "comum", proporcao: 2.616 },
    "vesper" => { raridade: "rara",  proporcao: 3.01 },
    "sirius" => { raridade: "comum", proporcao: 2.731 },
    "altair" => { raridade: "comum", proporcao: 2.661 },
    "antares" => { raridade: "lendaria", proporcao: 3.229 },
    "mira"    => { raridade: "comum",    proporcao: 2.51 },
    "vega"    => { raridade: "rara",     proporcao: 2.897 },
    "rigel"   => { raridade: "mitica",   proporcao: 4.106, som: true },
    # F1 de 2020: modelo de base de Kevin Love (Sketchfab, CC BY 4.0), com marcas
    # inventadas, pintura própria e asa traseira alterada (blender/cartas/f1_arcturus.py)
    "arcturus" => { raridade: "mitica",  proporcao: 4.336, som: true,
                    credito: { autor: "Kevin Love", link: "https://sketchfab.com/3d-models/mercedec-f1-2020-0d97207d829441ba95952598f84e8d63" } },
    # picape elétrica: modelo de base de TAIGA-ZOE (Sketchfab, CC BY 4.0), sem placa,
    # tela e letreiros originais, faróis divididos, mais alta e com pneus maiores
    # (blender/cartas/capella.py)
    "capella" => { raridade: "lendaria", proporcao: 2.296,
                   credito: { autor: "TAIGA-ZOE", link: "https://sketchfab.com/TAIGA-ZOE" } },
    # muscle car de 1970: modelo de base de Artem P (Sketchfab, CC BY 4.0), sem emblemas e
    # letreiros, placa nossa e faixas pretas no capô (blender/cartas/muster.py)
    "muster" => { raridade: "lendaria", proporcao: 3.464,
                  credito: { autor: "Artem P", link: "https://sketchfab.com/3d-models/dodge-challenger-1970-915d29c2e6af4ef8a48a93337835f3c8" } },
    # hatch elétrico: modelo de base de Levi (Sketchfab, licença Standard), sem emblemas,
    # letreiros e escrita das lanternas, com o nome DELF na tampa (blender/cartas/delf.py)
    "delf" => { raridade: "comum", proporcao: 2.357,
                credito: { autor: "Levi", link: "https://sketchfab.com/3d-models/byd-dolphin-ev-ultra-2026-99454dd3bb5d425aaeff0af0c674c27a",
                           licenca: "Sketchfab Standard", licenca_link: "https://sketchfab.com/licenses" } },
    # hatch compacto: modelo de base de UZBEK 3D (Sketchfab, CC BY 4.0), sem placa, sem
    # emblemas (grade completada no centro) e sem letreiros; nome VELA na tampa, teto e
    # retrovisores pretos, rodas grafite e lanternas fumê (blender/cartas/vela.py)
    "vela" => { raridade: "comum", proporcao: 2.551,
                credito: { autor: "UZBEK 3D", link: "https://sketchfab.com/3d-models/chevrolet-onix-2024-bcc8987606db4088b039e55fe70fa379" } },
    # hatch compacto: modelo de base de GARAGISTA (Sketchfab, CC BY 4.0), sem placas e sem
    # emblemas (grade completada no lugar do emblema e da placa, relevo da tampa
    # aplainado); nome LYRA na tampa, rodas grafite e lanternas fumê (blender/cartas/lyra.py)
    "lyra" => { raridade: "comum", proporcao: 2.47,
                credito: { autor: "GARAGISTA", link: "https://sketchfab.com/3d-models/hb20-2024-8e382035abaf41f289f002411151a725" } },
    # stock car: modelo de base de drcrazzie (Sketchfab, CC BY 4.0), pintura repintada sem
    # nenhuma marca real nem o número original: nº 77 e patrocinadores inventados
    # (blender/cartas/draco_adesivos.py + draco.py)
    "draco" => { raridade: "lendaria", proporcao: 3.263,
                 credito: { autor: "drcrazzie", link: "https://sketchfab.com/3d-models/nascar-chevrolet-monte-carlo-ss-79786f99f7a24611a0752290eb007557" } },
    # sedã clássico de 1968: modelo de base de soujagah (Sketchfab, CC BY 4.0), sem o emblema
    # da tampa do motor e sem placas; a pintura vira o material das
    # Cartas e a saia fica branca nas três cores (blender/cartas/mizar_texturas.py + mizar.py)
    "mizar" => { raridade: "rara", proporcao: 2.206,
                 credito: { autor: "soujagah", link: "https://sketchfab.com/3d-models/beetlefusca-version-1-cb6e82e73386448fb3b4e2dd25255a5e" } }
  }.freeze

  # Raridade: chance (%) de cada carta aberta ser dessa raridade, rótulo e o
  # tema da carta (cores da Loov). O sorteio escolhe primeiro a raridade e
  # depois uma carta dela, então a chance não muda quando entram cartas novas.
  # Conta feita com a frequência de lavagem (não há pesquisa nacional; a
  # referência é a recomendação de lavar a cada 15 dias) e 1 carta a cada
  # LAVAGENS_POR_CARTA lavagens: o cliente típico (1 lavagem/mês) abre ~1 carta
  # por ano; o engajado (2/mês), ~2; o muito ativo (4/mês), ~5. Com 62/25/10/3,
  # em 2 anos o engajado tem 75% de chance de ter uma Rara, 40% uma Lendária e
  # 14% a Mítica; o muito ativo, 94%, 64% e 25%.
  RARIDADES = {
    "comum"    => { peso: 62, rotulo: "Comum",    tema: "creme"     },
    "rara"     => { peso: 25, rotulo: "Rara",     tema: "oceano"    },
    "lendaria" => { peso: 10, rotulo: "Lendária", tema: "obsidiana" },
    "mitica"   => { peso: 3,  rotulo: "Mítica",   tema: "carbono"   }
  }.freeze

  # chave => dados (uma carta por cor; a raridade vem do modelo).
  # pintura: cor da carroceria do carro 3D da rota (hex).
  CATALOGO = {
    "pollux-vermelho" => { modelo: "pollux", nome: "Pollux", tipo: "Hatch", descricao: "compacto · 2019",
                           cor: "vermelho", cor_nome: "Vermelho", serie: "01", numero: "001",
                           aro: 17, portas: 5, pintura: "#a3151b" },
    "pollux-branco"   => { modelo: "pollux", nome: "Pollux", tipo: "Hatch", descricao: "compacto · 2019",
                           cor: "branco",   cor_nome: "Branco",   serie: "01", numero: "002",
                           aro: 17, portas: 5, pintura: "#e9e8e2" },
    "pollux-azul"     => { modelo: "pollux", nome: "Pollux", tipo: "Hatch", descricao: "compacto · 2019",
                           cor: "azul",     cor_nome: "Azul",     serie: "01", numero: "003",
                           aro: 17, portas: 5, pintura: "#173a8c" },
    "vesper-amarelo"  => { modelo: "vesper", nome: "Vesper", tipo: "Esportivo", descricao: "coupé · 2012",
                           cor: "amarelo",  cor_nome: "Amarelo",  serie: "01", numero: "004",
                           aro: 19, portas: 2, pintura: "#e0a400", modelo_3d: "esportivo" },
    "vesper-prata"    => { modelo: "vesper", nome: "Vesper", tipo: "Esportivo", descricao: "coupé · 2012",
                           cor: "prata",    cor_nome: "Prata",    serie: "01", numero: "005",
                           aro: 19, portas: 2, pintura: "#b9bcc0", modelo_3d: "esportivo" },
    "vesper-preto"    => { modelo: "vesper", nome: "Vesper", tipo: "Esportivo", descricao: "coupé · 2012",
                           cor: "preto",    cor_nome: "Preto",    serie: "01", numero: "006",
                           aro: 19, portas: 2, pintura: "#141416", modelo_3d: "esportivo" },
    "sirius-branco" => { modelo: "sirius", nome: "Sirius", tipo: "Sedã", descricao: "médio · 2016",
                           cor: "branco", cor_nome: "Branco", serie: "01", numero: "007",
                           aro: 18, portas: 4, pintura: "#e9e8e2", modelo_3d: "sirius" },
    "sirius-azul" => { modelo: "sirius", nome: "Sirius", tipo: "Sedã", descricao: "médio · 2016",
                           cor: "azul", cor_nome: "Azul", serie: "01", numero: "008",
                           aro: 18, portas: 4, pintura: "#173a8c", modelo_3d: "sirius" },
    "sirius-prata" => { modelo: "sirius", nome: "Sirius", tipo: "Sedã", descricao: "médio · 2016",
                           cor: "prata", cor_nome: "Prata", serie: "01", numero: "009",
                           aro: 18, portas: 4, pintura: "#b9bcc0", modelo_3d: "sirius" },
    "altair-vermelho" => { modelo: "altair", nome: "Altair", tipo: "Hatch", descricao: "esportivo · 2015",
                           cor: "vermelho", cor_nome: "Vermelho", serie: "01", numero: "010",
                           aro: 18, portas: 3, pintura: "#a3151b", modelo_3d: "altair" },
    "altair-cinza" => { modelo: "altair", nome: "Altair", tipo: "Hatch", descricao: "esportivo · 2015",
                           cor: "cinza", cor_nome: "Cinza", serie: "01", numero: "011",
                           aro: 18, portas: 3, pintura: "#595b5c", modelo_3d: "altair" },
    "altair-preto" => { modelo: "altair", nome: "Altair", tipo: "Hatch", descricao: "esportivo · 2015",
                           cor: "preto", cor_nome: "Preto", serie: "01", numero: "012",
                           aro: 18, portas: 3, pintura: "#141416", modelo_3d: "altair" },
    "antares-azul" => { modelo: "antares", nome: "Antares", tipo: "Roadster", descricao: "clássico · 1965",
                           cor: "azul", cor_nome: "Azul", serie: "01", numero: "013",
                           aro: 15, portas: 2, pintura: "#173a8c", modelo_3d: "antares" },
    "antares-vermelho" => { modelo: "antares", nome: "Antares", tipo: "Roadster", descricao: "clássico · 1965",
                           cor: "vermelho", cor_nome: "Vermelho", serie: "01", numero: "014",
                           aro: 15, portas: 2, pintura: "#a3151b", modelo_3d: "antares" },
    "antares-preto" => { modelo: "antares", nome: "Antares", tipo: "Roadster", descricao: "clássico · 1965",
                           cor: "preto", cor_nome: "Preto", serie: "01", numero: "015",
                           aro: 15, portas: 2, pintura: "#141416", modelo_3d: "antares" },
    "mira-amarelo" => { modelo: "mira", nome: "Mira", tipo: "Hatch", descricao: "compacto · 2020",
                           cor: "amarelo", cor_nome: "Amarelo", serie: "01", numero: "016",
                           aro: 17, portas: 5, pintura: "#e0a400", modelo_3d: "mira" },
    "mira-branco" => { modelo: "mira", nome: "Mira", tipo: "Hatch", descricao: "compacto · 2020",
                           cor: "branco", cor_nome: "Branco", serie: "01", numero: "017",
                           aro: 17, portas: 5, pintura: "#e9e8e2", modelo_3d: "mira" },
    "mira-azul" => { modelo: "mira", nome: "Mira", tipo: "Hatch", descricao: "compacto · 2020",
                           cor: "azul", cor_nome: "Azul", serie: "01", numero: "018",
                           aro: 17, portas: 5, pintura: "#173a8c", modelo_3d: "mira" },
    "vega-branco" => { modelo: "vega", nome: "Vega", tipo: "Esportivo", descricao: "coupé · 2008",
                           cor: "branco", cor_nome: "Branco", serie: "01", numero: "019",
                           aro: 19, portas: 2, pintura: "#e9e8e2", modelo_3d: "vega" },
    "vega-cinza" => { modelo: "vega", nome: "Vega", tipo: "Esportivo", descricao: "coupé · 2008",
                           cor: "cinza", cor_nome: "Cinza", serie: "01", numero: "020",
                           aro: 19, portas: 2, pintura: "#595b5c", modelo_3d: "vega" },
    "vega-vermelho" => { modelo: "vega", nome: "Vega", tipo: "Esportivo", descricao: "coupé · 2008",
                           cor: "vermelho", cor_nome: "Vermelho", serie: "01", numero: "021",
                           aro: 19, portas: 2, pintura: "#a3151b", modelo_3d: "vega" },
    # F1 (monoposto): uma cor só — a pintura vermelha e branca com os patrocínios inventados
    "rigel-vermelho" => { modelo: "rigel", nome: "Rigel", tipo: "Fórmula", descricao: "monoposto · 1988",
                           cor: "vermelho", cor_nome: "Vermelho e branco", serie: "01", numero: "022",
                           aro: 13, portas: 0, pintura: "#a3151b", modelo_3d: "rigel" },
    # F1 híbrido: preto com detalhes em lime, patrocínios inventados e o número 22
    "arcturus-preto" => { modelo: "arcturus", nome: "Arcturus", tipo: "Fórmula", descricao: "monoposto · 2020",
                           cor: "preto", cor_nome: "Preto e lime", serie: "01", numero: "023",
                           aro: 13, portas: 0, pintura: "#1b1d20", modelo_3d: "arcturus" },
    # picape: uma cor só — aço escovado (sem pintura)
    "capella-prata" => { modelo: "capella", nome: "Capella", tipo: "Picape", descricao: "elétrica · 2024",
                           cor: "prata", cor_nome: "Aço escovado", serie: "01", numero: "024",
                           aro: 20, portas: 4, pintura: "#a7abaf", modelo_3d: "capella" },
    # muscle car: laranja e preto, os dois com teto de vinil e faixas pretas no capô
    "muster-laranja" => { modelo: "muster", nome: "Muster", tipo: "Muscle", descricao: "cupê · 1970",
                           cor: "laranja", cor_nome: "Laranja", serie: "01", numero: "025",
                           aro: 15, portas: 2, pintura: "#d4561c", modelo_3d: "muster" },
    "muster-preto" => { modelo: "muster", nome: "Muster", tipo: "Muscle", descricao: "cupê · 1970",
                           cor: "preto", cor_nome: "Preto", serie: "01", numero: "026",
                           aro: 15, portas: 2, pintura: "#141517", modelo_3d: "muster" },
    # hatch elétrico: teto e capô pretos nas duas cores
    "delf-cinza" => { modelo: "delf", nome: "Delf", tipo: "Hatch", descricao: "elétrico · 2026",
                      cor: "cinza", cor_nome: "Cinza chumbo", serie: "01", numero: "027",
                      aro: 17, portas: 5, pintura: "#3a3d40", modelo_3d: "delf" },
    "delf-creme" => { modelo: "delf", nome: "Delf", tipo: "Hatch", descricao: "elétrico · 2026",
                      cor: "creme", cor_nome: "Creme", serie: "01", numero: "028",
                      aro: 17, portas: 5, pintura: "#d7c8aa", modelo_3d: "delf" },
    # hatch compacto: branco e laranja, os dois com teto preto
    "vela-branco" => { modelo: "vela", nome: "Vela", tipo: "Hatch", descricao: "compacto · 2024",
                       cor: "branco", cor_nome: "Branco", serie: "01", numero: "029",
                       aro: 16, portas: 5, pintura: "#e9e8e2", modelo_3d: "vela" },
    "vela-laranja" => { modelo: "vela", nome: "Vela", tipo: "Hatch", descricao: "compacto · 2024",
                        cor: "laranja", cor_nome: "Laranja", serie: "01", numero: "030",
                        aro: 16, portas: 5, pintura: "#d4561c", modelo_3d: "vela" },
    # hatch compacto: branco e azul safira
    "lyra-branco" => { modelo: "lyra", nome: "Lyra", tipo: "Hatch", descricao: "compacto · 2024",
                       cor: "branco", cor_nome: "Branco", serie: "01", numero: "031",
                       aro: 16, portas: 5, pintura: "#e9e8e2", modelo_3d: "lyra" },
    "lyra-safira" => { modelo: "lyra", nome: "Lyra", tipo: "Hatch", descricao: "compacto · 2024",
                       cor: "safira", cor_nome: "Azul safira", serie: "01", numero: "032",
                       aro: 16, portas: 5, pintura: "#1b3f8f", modelo_3d: "lyra" },
    # stock car: uma cor só — vermelho, nº 77 e patrocinadores inventados
    "draco-vermelho" => { modelo: "draco", nome: "Draco", tipo: "Stock car", descricao: "corrida · 2005",
                           cor: "vermelho", cor_nome: "Vermelho", serie: "01", numero: "033",
                           aro: 15, portas: 2, pintura: "#b01c1c", modelo_3d: "draco" },
    # sedã clássico: celeste, vermelho e verde, os três com a saia branca
    "mizar-celeste" => { modelo: "mizar", nome: "Mizar", tipo: "Sedã", descricao: "clássico · 1968",
                         cor: "celeste", cor_nome: "Azul celeste", serie: "01", numero: "034",
                         aro: 15, portas: 2, pintura: "#3a8c9e", modelo_3d: "mizar" },
    "mizar-vermelho" => { modelo: "mizar", nome: "Mizar", tipo: "Sedã", descricao: "clássico · 1968",
                          cor: "vermelho", cor_nome: "Vermelho", serie: "01", numero: "035",
                          aro: 15, portas: 2, pintura: "#a3151b", modelo_3d: "mizar" },
    "mizar-verde" => { modelo: "mizar", nome: "Mizar", tipo: "Sedã", descricao: "clássico · 1968",
                       cor: "verde", cor_nome: "Verde", serie: "01", numero: "036",
                       aro: 15, portas: 2, pintura: "#2f5d3a", modelo_3d: "mizar" }
  }.freeze

  def self.raridade(c) = MODELOS.dig(c[:modelo], :raridade) || "comum"

  # modelos com crédito de licença, pra página /creditos: [nome da carta, crédito]
  def self.creditos
    MODELOS.filter_map do |modelo, m|
      next unless m[:credito]
      nome = CATALOGO.values.find { |c| c[:modelo] == modelo }&.dig(:nome) || modelo.capitalize
      [nome, m[:credito]]
    end
  end

  def self.chaves = CATALOGO.keys
  def self.existe?(chave) = CATALOGO.key?(chave.to_s)

  # Sorteio em duas etapas (SecureRandom: o cliente não adivinha): a raridade
  # pelo peso (%), depois uma carta dela com a mesma chance pra todas.
  # Raridade sem nenhuma carta no catálogo fica fora do sorteio.
  def self.sortear
    grupos = CATALOGO.keys.group_by { |k| raridade(CATALOGO[k]) }
    pesos  = RARIDADES.filter_map { |r, d| [r, d[:peso]] if grupos[r] }
    alvo   = SecureRandom.random_number(pesos.sum(&:last))
    rar    = pesos.find { |_, p| (alvo -= p) < 0 }&.first || pesos.last.first
    grupos[rar][SecureRandom.random_number(grupos[rar].size)]
  end

  # Dados de uma carta pro front (JSON e views)
  def self.dados(chave)
    c = CATALOGO[chave.to_s] or return nil
    rar = raridade(c)
    r = RARIDADES[rar]
    base = "/cartas/#{c[:modelo]}/#{c[:cor]}"
    g = grupos_da_carta(c)
    c.merge(chave: chave.to_s, raridade: rar, raridade_rotulo: r[:rotulo], tema: r[:tema],
            imagem: versionado("#{base}_p00.webp"), giro: versionado("#{base}_giro.webp"),
            # AVIF (30–40% menor, mesma aparência): a página usa se o aparelho entender
            giro_avif: (versionado("#{base}_giro.avif") if versao_de("#{base}_giro.avif")),
            giro_n: GIROS.size, giro_colunas: COLUNAS,
            giro_min: GIROS.first, proporcao: MODELOS.dig(c[:modelo], :proporcao),
            modelo_3d: c[:modelo_3d] || "hatch", total_raridade: total_por_raridade(rar),
            # giro do Showroom: a página monta cada quadro (prefixo + 000.webp + ?v=)
            showroom: prefixo_versionado(g[:showroom].delete_suffix("*.webp"), g[:showroom]),
            showroom_v: versao_de(g[:showroom]), showroom_passo: SHOWROOM_PASSO,
            showroom_3d: versionado("/cartas/#{c[:modelo]}/showroom3d/carro.glb", g[:showroom3d]),
            showroom_sombra: versionado("/cartas/#{c[:modelo]}/showroom3d/sombra.png", g[:showroom3d]),
            # reserva do 3D no próprio site: se o R2 falhar (ex.: CORS sem o domínio), a
            # página tenta daqui antes de cair no giro de renders
            showroom_3d_reserva: no_site("/cartas/#{c[:modelo]}/showroom3d/carro.glb", g[:showroom3d]),
            showroom_sombra_reserva: no_site("/cartas/#{c[:modelo]}/showroom3d/sombra.png", g[:showroom3d]),
            story: versionado("/cartas/#{c[:modelo]}/story/#{c[:cor]}.mp4"),
            som: MODELOS.dig(c[:modelo], :som) ? versionado("/cartas/#{c[:modelo]}/motor.mp3") : nil)
  end

  # Cache: os arquivos das cartas vão com ?v=<impressão do conteúdo> e o
  # servidor manda guardar por 1 ano (CacheDeArquivosVersionados). Arquivo
  # que mudar ganha outra impressão e baixa de novo; o resto fica no aparelho,
  # mesmo depois de um deploy (que muda a data de todos os arquivos).
  # A impressão é do conteúdo (não da data) e calculada uma vez por processo.
  VERSOES = Concurrent::Map.new

  #
  # grupo: arquivos que dividem a impressão (ver CartasCdn). Já enviado pro R2,
  # o endereço é o do R2; senão, o do Render com ?v=.
  def self.versionado(caminho, grupo = caminho)
    v = versao_de(grupo) or return caminho
    CartasCdn.url(caminho, grupo, v) || "#{caminho}?v=#{v}"
  end

  # Sempre o endereço do próprio site (Render) com ?v=, mesmo com a CDN ligada
  def self.no_site(caminho, grupo = caminho)
    v = versao_de(grupo) or return caminho
    "#{caminho}?v=#{v}"
  end

  # Prefixo (o giro do Showroom): no Render a página põe o ?v= no fim de cada quadro
  def self.prefixo_versionado(prefixo, grupo)
    v = versao_de(grupo) or return prefixo
    CartasCdn.url(prefixo, grupo, v) || prefixo
  end

  def self.grupos_da_carta(c)
    base = "/cartas/#{c[:modelo]}/#{c[:cor]}"
    { p00: "#{base}_p00.webp", giro: "#{base}_giro.webp", giro_avif: "#{base}_giro.avif",
      showroom: "/cartas/#{c[:modelo]}/showroom/#{c[:cor]}_*.webp",
      showroom3d: "/cartas/#{c[:modelo]}/showroom3d/*" }
  end

  # Calcula as impressões de tudo que a página usa (e lê o manifesto do R2),
  # pra nenhuma visita precisar calcular (config/initializers/cartas_cdn.rb).
  def self.aquece!
    versao_de("/cartas/showroom3d.js")
    chaves.each { |k| dados(k) }
    grupos_cdn.each { |g| versao_de(g) }
  end

  # O que vai pro R2 (CartasCdn.sincroniza!): imagens e Showroom 3D de todas as cartas
  def self.grupos_cdn
    CATALOGO.values.flat_map { |c| grupos_da_carta(c).values }.uniq
  end

  # caminho público (/cartas/...), aceita * pra uma série de arquivos (giro do Showroom)
  def self.versao_de(caminho)
    VERSOES.compute_if_absent(caminho) do
      arquivos = Dir.glob(Rails.public_path.join(caminho.delete_prefix("/")).to_s).sort
      next nil if arquivos.empty?
      d = Digest::MD5.new
      arquivos.each { |f| d.update(File.basename(f)); d.file(f) }
      d.hexdigest[0, 10]
    end
  end

  # O carro da espera do Last Minute (vista lateral, site no computador e app):
  # a carta que o cliente escolheu pra rota ou, sem carta, este padrão. Vai o
  # .glb do Showroom 3D (CDN e a reserva do site) e a cor da pintura.
  CARRO_ESPERA_PADRAO = "pollux-branco"

  def self.carro_espera(user)
    d = user&.carta_da_rota || dados(CARRO_ESPERA_PADRAO)
    return nil unless d
    d.slice(:chave, :modelo, :cor, :nome, :showroom_3d, :showroom_3d_reserva)
     .merge(cena: no_site("/espera/cena-lavagem.js"))
  end

  # Quantas cartas da série tem essa raridade (o "existem" da carta)
  def self.total_por_raridade(raridade)
    CATALOGO.count { |_, c| raridade(c) == raridade }
  end
end
