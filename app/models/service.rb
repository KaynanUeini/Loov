class Service < ApplicationRecord
  CATEGORIES = [
    "Lavagem",
    "Polimento",
    "Higienização",
    "Cristalização",
    "Vitrificação",
    "Enceramento",
    "Hidratação de Couro",
    "Limpeza de Motor",
    "Revitalização de Plásticos",
    "Polimento de Faróis",
    "Impermeabilização",
    "Oxi-sanitização",
    "Outros"
  ].freeze

  GROUPS = {
    "Lavagem"   => ["Lavagem"],
    "Estética"  => ["Polimento", "Cristalização", "Vitrificação", "Enceramento"],
    "Higiene"   => ["Higienização", "Hidratação de Couro", "Impermeabilização", "Oxi-sanitização"],
    "Especiais" => ["Limpeza de Motor", "Revitalização de Plásticos", "Polimento de Faróis"],
    "Outros"    => ["Outros"]
  }.freeze

  # ── LAST MINUTE ───────────────────────────────────────────────────────────
  #
  # O Last Minute vende lavagem: TODAS as lavagens do estabelecimento, de
  # qualquer duração, pro cliente escolher o tipo que quer. Não existe teto de
  # tempo — se um serviço cabe antes do fechamento é decidido slot a slot
  # (closing_at na listagem, within_operating_hours no model), não por um
  # limite fixo que escondia a "Lavagem Completa" de todo mundo.
  #
  # Esta é a definição única da regra. Ela estava escrita à mão na listagem, no
  # checkout web, no card da home e na validação do agendamento — e as quatro
  # divergiram, fazendo a lista oferecer o que o backend recusava.
  WASH_CATEGORY       = "Lavagem".freeze
  WASH_TITLE_FALLBACK = "%lavagem%".freeze

  # `category` entrou depois em services, então cadastro antigo ficou com NULL
  # ou "". Sem o fallback pelo título, lava-rápido que só vende lavagem sumiria
  # inteiro do Last Minute. Com a categoria preenchida, ela manda.
  scope :last_minute, -> {
    where(
      "services.category = :cat OR " \
      "(COALESCE(TRIM(services.category), '') = '' AND LOWER(services.title) LIKE :fallback)",
      cat: WASH_CATEGORY, fallback: WASH_TITLE_FALLBACK
    )
  }

  belongs_to :car_wash
  has_many :appointments, dependent: :destroy

  validates :title, :price, :duration, presence: true
  validates :price, numericality: { greater_than_or_equal_to: 0 }
  # Preço zero passava calado (QA P2.9). Só vale quando o preço muda, pra não
  # travar a edição de um serviço antigo que já esteja assim.
  validates :price, numericality: { greater_than: 0, message: "precisa ser maior que zero" }, if: :price_changed?
  validates :duration, numericality: { greater_than: 0 }
  validates :category, inclusion: { in: CATEGORIES }, allow_blank: true
  # Ajuste do Last Minute em %, por serviço: livre pra cima e pra baixo. Os
  # limites só evitam preço zerado e erro de digitação absurdo (10000%).
  validates :last_minute_pct, numericality: { only_integer: true, greater_than: -100, less_than_or_equal_to: 1000 }

  # ── ESCRITA ───────────────────────────────────────────────────────────────
  # Uma regra só pra todas as telas do site e do app. Só mexe no que mudou:
  # serviço antigo fica como está até o dono editar o nome ou a descrição.
  before_validation :arruma_escrita

  LIGACOES = %w[a à ao aos às as com da das de do dos e em na nas no nos o os ou para por pra sem].freeze
  # Siglas do ramo, reconhecidas mesmo digitadas em minúsculas.
  SIGLAS = %w[PPF SUV SUVS LED UV PU VIP].freeze

  # "lavagem de motor" => "Lavagem de Motor"; "APLICAÇÃO DE PPF" => "Aplicação de PPF".
  def self.arruma_titulo(texto)
    texto    = texto.to_s.squish
    gritando = texto == texto.upcase
    texto.gsub(/[[:alnum:]]+/) do |palavra|
      antes, depois = $~.pre_match, $~.post_match
      minuscula = palavra.downcase
      if SIGLAS.include?(palavra.upcase) then palavra.upcase
      elsif palavra.match?(/\d/) then palavra                         # 3M, N1, 30min
      elsif antes.match?(/[[:alnum:]][-'’]\z/) then minuscula         # lava-rápido, d'água
      elsif antes.present? && depois.present? && LIGACOES.include?(minuscula) then minuscula
      elsif !gritando && palavra.length.between?(2, 3) && palavra == palavra.upcase then palavra
      else palavra.capitalize
      end
    end
  end

  # Só a primeira letra: o resto é o texto do dono.
  def self.arruma_descricao(texto)
    texto.to_s.strip.sub(/\A[[:alpha:]]/, &:upcase).presence
  end

  # Preço fixo por serviço (versão anterior) — substituído pelo ajuste em %.
  self.ignored_columns += ["last_minute_price"]

  # Preço no Last Minute sem a Hora Off e a Hora Pico: a tabela. O ajuste em %
  # por serviço (last_minute_pct) foi aposentado quando o preço passou a
  # seguir a procura do horário (PrecoDinamico): com as duas funções ligadas,
  # quem decide o Last Minute são elas; desligadas, ele vende pela tabela, sem
  # um ajuste escondido que o dono não vê mais em lugar nenhum. A coluna fica
  # no banco (dá pra voltar atrás), mas não entra mais em conta nenhuma.
  def preco_last_minute
    price.to_f
  end

  # Versão em Ruby do scope acima, pra validar um serviço já em memória sem ida
  # ao banco. As duas precisam concordar.
  def last_minute?
    cat = category.to_s.strip
    return cat == WASH_CATEGORY if cat.present?
    title.to_s.downcase.include?("lavagem")
  end

  private

  def arruma_escrita
    self.title       = self.class.arruma_titulo(title)          if title_changed?
    self.description = self.class.arruma_descricao(description) if description_changed?
  end
end
