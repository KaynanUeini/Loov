class CarWash < ApplicationRecord
  belongs_to :user
  has_many :services,              dependent: :destroy
  has_many :appointments,          dependent: :destroy
  has_many :operating_hours,       dependent: :destroy
  has_many :monthly_costs,         dependent: :destroy
  has_many :reviews,               through: :appointments
  has_many :attendant_invitations, dependent: :destroy
  has_many :pending_changes,       dependent: :destroy
  has_many :car_wash_closures,     dependent: :destroy
  has_one :loyalty_program, dependent: :destroy
  has_many :loyalty_rewards, dependent: :delete_all
  has_many :vehicle_checks,  dependent: :delete_all
  has_many :demand_cells,     dependent: :delete_all
  has_many :demand_snapshots, dependent: :delete_all
  has_many :nao_atendidos,    dependent: :delete_all

  accepts_nested_attributes_for :operating_hours, allow_destroy: true, reject_if: :all_blank
  accepts_nested_attributes_for :services,        allow_destroy: true, reject_if: :all_blank

  validates :name,              presence: true
  validates :address,           presence: true
  validates :capacity_per_slot, presence: true, numericality: { greater_than: 0 }
  # Teto de 99 carros por horário, o mesmo da tela (antes 999 virava 99 calado).
  validates :capacity_per_slot, numericality: { only_integer: true, less_than_or_equal_to: 99,
                                                message: "vai de 1 a 99 carros por horário" }, if: :capacity_per_slot_changed?
  # Ajuste geral do Last Minute (versão anterior) — agora é por serviço
  # (services.last_minute_pct).
  self.ignored_columns += ["last_minute_pct"]

  geocoded_by :geocoding_address
  after_validation :geocode, if: :should_geocode?

  # Ficha de entrada ligada e sem permissão de pular: o carro só é finalizado
  # com a ficha feita, e o tempo do serviço conta a partir dela.
  def ficha_obrigatoria?
    vehicle_check_enabled && !vehicle_check_skippable
  end

  # Endereço público do logo que o dono subiu (LogoStorage), ou nil: aí o site
  # e o app desenham o logo gerado pelo nome.
  def logo_url
    return nil if logo_key.blank? || ENV["R2_LOGOS_URL"].blank?
    LogoStorage.url_publica(logo_key)
  end

  # Foto de capa que o dono subiu (CapaStorage), ou nil: aí a página do
  # lava-rápido abre com a faixa curta, sem foto.
  def capa_url
    return nil if capa_key.blank? || ENV["R2_LOGOS_URL"].blank?
    CapaStorage.url_publica(capa_key)
  end

  # Campos que descrevem ONDE o lava-rápido fica. Mudar qualquer um destes
  # é motivo pra tentar geocodificar de novo -- antes só `address` disparava,
  # mas a tela de gerenciar edita logradouro/bairro/cidade/uf/cep como campos
  # soltos sem nunca tocar em `address`, então um dono corrigindo o endereço
  # por ali não tinha como forçar uma nova tentativa.
  LOCATION_FIELDS = %w[address logradouro numero bairro cidade uf cep].freeze

  # Só tenta de novo enquanto NÃO temos coordenada válida. Evita bater no
  # rate limit do Nominatim re-geocodificando a cada save de quem já está
  # certo (inclusive registros vindos de seed/import com lat/lng prontos).
  def should_geocode?
    !has_valid_coordinates? && LOCATION_FIELDS.any? { |f| attribute_changed?(f) }
  end

  def geocoding_address
    parts = []
    parts << logradouro if logradouro.present?
    parts << cidade     if cidade.present?
    parts << uf         if uf.present?
    parts << "Brasil"
    parts.join(", ")
  end

  # Primeiro degrau: rua COM número. O OSM tem o número em poucas ruas do
  # Brasil; quando tem, a coordenada cai na porta em vez do meio da rua.
  # Sem resultado, a cascata segue pra rua sem número.
  def geocoding_address_numero
    return nil unless logradouro.present? && numero.to_s.match?(/\d/) # "S/N" não se procura
    ["#{logradouro}, #{numero}", cidade.presence, uf.presence, "Brasil"].compact.join(", ")
  end

  # Mesma ideia, um degrau mais larga: sem o logradouro, só bairro/cidade/UF.
  # Cidades pequenas ou litorâneas nem sempre têm rua a rua mapeada no OSM,
  # mas o bairro quase sempre está -- e pra "tem lava-rápido num raio de X km"
  # a precisão de bairro já resolve.
  def geocoding_address_bairro
    parts = []
    parts << bairro if bairro.present?
    parts << cidade if cidade.present?
    parts << uf     if uf.present?
    return nil if parts.size < 2
    (parts + ["Brasil"]).join(", ")
  end

  # Último degrau: só o CEP. Pior precisão das três (o Nominatim devolve o
  # centroide da faixa de CEP, não o endereço exato), mas ainda assim coloca
  # o lava-rápido no bairro certo em vez de deixá-lo fora de toda busca por
  # proximidade.
  def geocoding_address_cep
    return nil unless cep.present?
    "#{cep}, Brasil"
  end

  # Sobrescreve o `geocode` que `geocoded_by` definiria sozinho (que só tenta
  # geocoding_address e desiste se vier vazio). Tenta cada degrau da cascata
  # em ordem de precisão e para no primeiro que o Nominatim reconhecer --
  # é a diferença entre o lava-rápido nunca aparecer pra ninguém perto e
  # aparecer com uma coordenada só um pouco menos exata.
  def geocode
    achado = localizar
    return nil unless achado
    self.latitude  = achado[:lat]
    self.longitude = achado[:lng]
    [achado[:lat], achado[:lng]]
  end

  # A mesma cascata, sem gravar, dizendo em que degrau achou: { lat:, lng:,
  # precisao: "numero" | "rua" | "bairro" | "cep" }. É o ponto de partida do
  # pino que o dono arrasta até a porta (só "numero" cai perto dela).
  def localizar
    { "numero" => geocoding_address_numero, "rua" => geocoding_address,
      "bairro" => geocoding_address_bairro, "cep" => geocoding_address_cep }.each do |precisao, query|
      next if query.blank?
      result = Geocoder.search(query).first
      next unless result&.latitude && result&.longitude
      return { lat: result.latitude.to_f, lng: result.longitude.to_f, precisao: precisao }
    end
    nil
  end

  # O que o cliente encontra: ativo (não desativado pelo admin) e com a
  # configuração terminada. Toda lista, busca e reserva do cliente parte daqui.
  # A mesma regra de `configurado?`, em SQL: as duas precisam concordar.
  scope :no_ar, -> {
    where(active: true)
      .where(id: OperatingHour.select(:car_wash_id))
      .where(id: Service.select(:car_wash_id))
  }

  # Tem o que o cliente precisa pra agendar.
  def configurado?
    operating_hours.exists? && services.exists?
  end

  # Ainda na configuração inicial. Quem já teve atendimento passou por isso,
  # mesmo que tenha apagado os horários pra refazer.
  def em_configuracao?
    !(configurado? || appointments.exists?)
  end

  def has_valid_coordinates?
    latitude.present? && longitude.present? && latitude != 0.0 && longitude != 0.0
  end

  # Capacidade de atendimento simultâneo no dia da data/hora informada.
  #
  # A equipe varia ao longo da semana (menor no meio, maior no fim de semana),
  # então cada operating_hour pode ter a sua capacidade; sem valor definido,
  # vale o default do lava-rápido. Sempre >= 1 — capacidade zero deixaria a
  # agenda inteira indisponível sem o dono entender o porquê.
  #
  # Recebe Date, Time ou DateTime. Sem argumento com wday (nil), devolve o
  # default. Usa `detect` em vez de `find_by` de propósito: carrega a
  # associação uma vez e as chamadas seguintes do mesmo request batem em
  # memória, o que importa em available_times (dezenas de slots por dia).
  # A que horas este lava-rápido fecha, no dia do slot informado. nil quando não
  # há horário cadastrado pro dia.
  #
  # Mora aqui, e não nos controllers, porque a regra "o serviço tem que TERMINAR
  # dentro do expediente" precisa valer igual em todo caminho que oferece
  # horário. Estava escrita à mão só no DisponivelController: a home web não
  # checava e anunciava slot que o agendamento recusaria — Italy Wash fechando
  # 23:59 aparecia com vaga às 23:00 pra uma lavagem de 60 min, que termina
  # 00:00 e estoura o expediente por um minuto.
  def closing_at(slot)
    oh = operating_hours.detect { |h| h.day_of_week == slot.wday }
    return nil unless oh&.closes_at
    slot.beginning_of_day + oh.closes_at.seconds_since_midnight.seconds
  end

  # O serviço cabe inteiro antes de fechar, começando neste slot?
  def fits_before_closing?(slot, service)
    closes = closing_at(slot)
    return true if closes.nil?
    minutos = service&.duration.to_i
    minutos = 30 if minutos <= 0
    slot + minutos.minutes <= closes
  end

  # ── Last Minute: a vaga, no singular ──────────────────────────────────────
  #
  # Last Minute vende UMA vaga de última hora: a próxima marca de 30 minutos
  # com espaço. Às 20:21 o horário é 20:30; às 20:32 é 21:00. Nunca vários.
  #
  # Esta regra estava escrita em dois lugares e de formas diferentes. O
  # /disponivel devolvia um slot só, e o available_times do detalhe do
  # lava-rápido etiquetava como Last Minute TUDO que caísse dentro da trava de
  # 45 minutos — então a mesma vaga aparecia como três ou quatro na hora de
  # escolher horário, enquanto a home mostrava uma. É a terceira vez nesta base
  # que um caminho oferece o que o outro não reconhece; por isso a regra passa
  # a morar aqui e os dois controllers perguntam.
  JANELA_LAST_MINUTE = 30.minutes
  PASSO_LAST_MINUTE  = 30

  # A marca que o Last Minute vende agora, ou nil. Com `service`, só devolve a
  # marca se AQUELE serviço couber nela — cabe antes de fechar e tem capacidade
  # pela duração inteira dele.
  def last_minute_slot(agora = Time.current, service = nil)
    # A pausa é honrada AQUI e não em cada listagem de propósito. Todo caminho
    # que oferece Last Minute passa por este método, então a regra não tem como
    # ser esquecida em um deles — que é exatamente o que aconteceu cinco vezes
    # nesta base com a regra de capacidade.
    return nil if pausado?(agora)
    # Suspensão por clientes não atendidos (3 em 60 dias): mesma lógica, mora
    # aqui pra valer em todo caminho que oferece Last Minute.
    return nil if last_minute_suspenso_ate(agora)

    fecha = closing_at(agora)
    return nil if fecha.nil?

    # A vaga começa depois do prazo de aceite: o dono tem 3 minutos pra
    # responder, e uma vaga mais perto que isso podia ser aceita com o horário
    # já passado. A janela conta a partir daí (sem isso, nos 3 minutos antes
    # de cada meia hora não havia vaga nenhuma) e para no fechamento: não
    # adianta oferecer 23:30 quando fecha 23:00.
    inicio = agora + Appointment::ACCEPTANCE_TTL
    limite = [inicio + JANELA_LAST_MINUTE, fecha].min
    # Arredonda pelos SEGUNDOS, não pelos minutos: às 20:30:30, contar só hora
    # e minuto devolve 1230 e o arredondamento pra cima cai em 20:30 — meio
    # minuto no passado. O checkout recusa horário que já passou, então seria
    # mais uma vaga anunciada que o backend nega no fim do fluxo.
    passo = PASSO_LAST_MINUTE * 60
    atual = inicio.beginning_of_day +
            ((inicio.seconds_since_midnight / passo.to_f).ceil * passo).seconds

    while atual <= limite
      return atual if service ? last_minute_cabe?(atual, service) : vaga_por?(atual, PASSO_LAST_MINUTE)
      atual += PASSO_LAST_MINUTE.minutes
    end
    nil
  end

  # Este serviço pode ser vendido nesta vaga?
  #
  # A capacidade é medida pela duração INTEIRA do serviço, não pelos 30 minutos
  # do passo. O checkout sempre cobrou a duração inteira, então conferir só o
  # primeiro meia-hora fazia a lista prometer uma lavagem de 90 minutos numa
  # vaga que o checkout recusaria — o mesmo defeito de um caminho oferecer o
  # que o outro nega, agora pela duração.
  def last_minute_cabe?(slot, service)
    fits_before_closing?(slot, service) && vaga_por?(slot, duracao_efetiva(service))
  end

  # Serviço sem duração cai no passo padrão, que é a granularidade do slot.
  def duracao_efetiva(service)
    d = service&.duration.to_i
    d > 0 ? d : PASSO_LAST_MINUTE
  end

  def vaga_por?(slot, minutos)
    ocupacao = Appointment.peak_concurrency_during(
      car_wash: self,
      start_at: slot,
      end_at:   slot + minutos.minutes
    )
    # Capacidade consultada por slot: a janela pode virar o dia, e cada dia da
    # semana tem a sua.
    ocupacao < capacity_for(slot)
  end

  # ── Pausa: o dono dizendo "não me mande nada agora" ───────────────────────
  #
  # Não é fechar. O que já está marcado continua valendo; a pausa só tira o
  # lava-rápido do Last Minute, que é o canal que chega sem aviso e exige
  # capacidade imediata.
  #
  # Nunca passa do fim do expediente: pausa que atravessa a noite viraria loja
  # fechada no dia seguinte sem ninguém lembrar de religar, e um controle que
  # trai assim é pior que controle nenhum — o dono para de confiar nele.
  # Aberto NESTE instante — não "abre neste dia da semana", que é o que
  # closing_at responde. A pausa só faz sentido com a loja aberta: fora do
  # horário não chega Last Minute nenhum, e um botão que não muda nada lê como
  # quebrado.
  def aberto_em?(agora = Time.current)
    oh = operating_hours.detect { |h| h.day_of_week == agora.wday }
    return false unless oh&.opens_at && oh&.closes_at
    seg = agora.seconds_since_midnight
    seg >= oh.opens_at.seconds_since_midnight && seg <= oh.closes_at.seconds_since_midnight
  end

  # Até quando o Last Minute está suspenso (NaoAtendido), memorizado por
  # instância: as listagens perguntam várias vezes pelo mesmo lava-rápido.
  def last_minute_suspenso_ate(agora = Time.current)
    @lm_suspenso ||= {}
    chave = agora.to_i / 60
    return @lm_suspenso[chave] if @lm_suspenso.key?(chave)
    @lm_suspenso[chave] = NaoAtendido.suspenso_ate(id, agora)
  end

  def pausado?(agora = Time.current)
    paused_until.present? && paused_until > agora
  end

  # Este HORÁRIO está dentro da janela pausada?
  #
  # A pausa nasceu bloqueando só o Last Minute, e isso estava errado ao
  # contrário: no Last Minute o dono ainda é a autoridade final — oferta ruim
  # ele recusa. No agendamento comum NÃO HÁ aceite, então o cliente marca e
  # pronto. Sem isto, um lava-rápido sem condição de atender continuava
  # recebendo agendamento pra daqui uma ou duas horas e o dono não tinha como
  # impedir. CarWashClosure não resolve: é por data inteira.
  #
  # O alcance é a própria janela da pausa, não "o resto do dia": pausar 30
  # minutos fecha 30 minutos de agenda; "até fechar" fecha o resto do dia. O
  # controle de duração que o dono já usa passa a ser também o de alcance, sem
  # inventar outro.
  def pausado_para?(slot, agora = Time.current)
    pausado?(agora) && slot < paused_until
  end

  def pausar!(minutos = nil, agora = Time.current)
    fecha = closing_at(agora)
    fim   = minutos.to_i > 0 ? agora + minutos.to_i.minutes : (fecha || agora.end_of_day)
    fim   = [fim, fecha].min if fecha
    # paused_at existe pra barra de tempo ter denominador. Sem ele dá pra
    # desenhar uma barra, mas ela não mede nada.
    update!(paused_until: fim, paused_at: agora)
    fim
  end

  def retomar!
    update!(paused_until: nil, paused_at: nil)
  end

  # ── Hora Off e Hora Pico ──────────────────────────────────────────────────
  #
  # O preço segue a procura do horário (PrecoDinamico). Esta parte responde só
  # o que é do lava-rápido: a grade e se alguma das duas está ligada. O custo
  # de uma lavagem a mais (custo_lavagem) é o dono que informa. Com as duas
  # desligadas tudo funciona como antes.
  def preco_dinamico_ativo?
    hora_off_enabled || hora_pico_enabled
  end

  # A grade inteira, { "1-manha" => "fraco", ... }: o que o dono gravou por
  # cima do padrão da Loov. `detect` em memória pelo mesmo motivo de
  # capacity_for: available_times pergunta dezenas de vezes por request.
  def grade_demanda
    (0..6).each_with_object({}) do |dia, grade|
      DemandCell::FAIXAS.each do |faixa|
        grade["#{dia}-#{faixa}"] = nivel_demanda_em(dia, faixa)
      end
    end
  end

  def nivel_demanda_em(dia, faixa)
    gravada = demand_cells.detect { |c| c.dia == dia && c.faixa == faixa }
    gravada ? gravada.nivel : DemandCell.nivel_padrao(dia, faixa)
  end

  def nivel_demanda(slot)
    nivel_demanda_em(slot.wday, DemandCell.faixa_de(slot))
  end

  # A grade só tem as faixas em que o lava-rápido atende em algum dia: quem
  # fecha às 18h não vê Noite, quem abre às 13h não vê Manhã. Perguntar se um
  # horário em que a loja está fechada é fraco ou forte não tem resposta.
  def faixas_da_grade
    DemandCell::FAIXAS.select { |faixa| operating_hours.any? { |oh| atende_na_faixa?(oh, faixa) } }
  end

  # Neste dia da semana o lava-rápido atende nesta faixa? A faixa de um
  # horário é a de quando a lavagem começa, então basta abrir antes do fim da
  # faixa e fechar depois do começo dela.
  def atende_na_faixa?(dia_ou_hora, faixa)
    oh = dia_ou_hora.is_a?(Integer) ? operating_hours.detect { |h| h.day_of_week == dia_ou_hora } : dia_ou_hora
    return false unless oh&.opens_at && oh&.closes_at
    abre  = oh.opens_at.seconds_since_midnight
    fecha = oh.closes_at.seconds_since_midnight
    abre < DemandCell::FIM_FAIXA[faixa] * 3600 && fecha > DemandCell::INICIO_FAIXA[faixa] * 3600
  end

  def capacity_for(date_or_time)
    wday = date_or_time.try(:wday)
    hour = wday && operating_hours.detect { |oh| oh.day_of_week == wday }
    return hour.effective_capacity if hour
    [capacity_per_slot.to_i, 1].max
  end

  # Verifica se há um CarWashClosure ativo cobrindo a data informada
  # (default: hoje). Usado pelos endpoints client-facing pra filtrar/marcar
  # como fechado lavas-rápidos com fechamento programado.
  def closed_on?(date = Date.current)
    car_wash_closures.where("start_date <= ? AND end_date >= ?", date, date).exists?
  end

  # Os dois números do cartão escuro do Perfil do dono/atendente (site e
  # app): o que tem pra hoje e quanto já foi atendido no mês.
  def resumo_perfil
    hoje = Time.current.in_time_zone("America/Sao_Paulo")
    {
      today:          appointments.where(scheduled_at: hoje.all_day, status: %w[confirmed attended]).count,
      month_attended: appointments.where(scheduled_at: hoje.all_month, status: "attended").count
    }
  end

  # Endereço curto do Perfil: "Rua X, 123 · Bairro".
  def endereco_curto
    return address if logradouro.blank?
    [[logradouro, numero.presence].compact.join(", "), bairro.presence].compact.join(" · ")
  end

  def full_address
    [logradouro, bairro, cidade, uf].select(&:present?).join(", ")
  end

  # Endereço pra rota no app de mapas, com o número: "Praça da Sé, 1888 - Sé,
  # São Paulo - SP, 01001-000". As coordenadas salvas vêm de geocodificar só
  # a rua (o OSM quase nunca tem o número no Brasil), então levam o cliente
  # pro meio da rua; o Google Maps e o Waze acham o número exato pelo texto.
  # Sem número cadastrado, nil — aí vale a coordenada.
  def endereco_rota
    return nil unless logradouro.present? && numero.present?

    rua    = "#{logradouro}, #{numero}"
    rua   += " - #{bairro}" if bairro.present?
    cidade_uf = [cidade.presence, uf.presence].compact.join(" - ")
    cep_fmt   = cep.to_s.gsub(/\D/, "").sub(/\A(\d{5})(\d{3})\z/, '\\1-\\2').presence
    [rua, cidade_uf.presence, cep_fmt].compact.join(", ")
  end

  def location_context
    parts = []
    parts << "Bairro: #{bairro}" if bairro.present?
    parts << "Cidade: #{cidade}" if cidade.present?
    parts << "UF: #{uf}"        if uf.present?
    parts << "CEP: #{cep}"      if cep.present?
    parts.join(" | ")
  end
end
