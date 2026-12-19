# Terceira coluna do painel do dono no computador (só aparece quando sobra
# espaço à direita): Tempo no bairro, Vagas livres no resto do dia e Amanhã.
#
# Só leitura e só informação: a Hora Off e a Hora Pico continuam automáticas
# (PrecoDinamico); aqui o dono só enxerga o que já vai acontecer.
class PainelLateral
  PASSO       = CarWash::PASSO_LAST_MINUTE # 30 min, a mesma marca da agenda
  MAX_VAGAS   = 12                          # linhas de horário no bloco
  HORAS_CHUVA = 10                          # barras de chuva hora a hora
  DIAS_SEMANA = %w[Domingo Segunda Terça Quarta Quinta Sexta Sábado].freeze
  MESES       = %w[jan fev mar abr mai jun jul ago set out nov dez].freeze

  def self.para(car_wash, agora: Time.current, tempo: :buscar)
    new(car_wash, agora, tempo).dados
  end

  def initialize(car_wash, agora, tempo)
    @car_wash = car_wash
    @agora    = agora
    # Os testes passam a previsão pronta; no app ela vem da WeatherAPI.com.
    @previsao = tempo == :buscar ? PrevisaoTempo.para(car_wash) : tempo
  end

  def dados
    { tempo: tempo, vagas: vagas, amanha: amanha }
  end

  # ── Tempo ──────────────────────────────────────────────────────────────
  def tempo
    # Sem previsão, o bloco aparece com o motivo em vez de sumir: sem
    # coordenada o dono precisa conferir o endereço; se a WeatherAPI falhou,
    # a próxima atualização do painel tenta de novo.
    return tempo_indisponivel unless @previsao

    hoje   = @agora.to_date
    inicio = @agora.beginning_of_hour
    horas  = (0...HORAS_CHUVA).map do |i|
      t = inicio + i.hours
      { hora: t.strftime("%Hh"), chuva: @previsao[:horas][t.strftime("%Y-%m-%dT%H:00")].to_i, agora: i.zero? }
    end

    dia_hoje = @previsao[:dias].find { |d| d[:data] == hoje.iso8601 } || @previsao[:dias].first
    proximos = @previsao[:dias].select { |d| d[:data] > hoje.iso8601 }.first(2).map do |d|
      data = Date.parse(d[:data])
      { nome: data == hoje + 1 ? "Amanhã" : DIAS_SEMANA[data.wday], max: d[:max], min: d[:min],
        chuva: d[:chuva], icone: PrevisaoTempo.condicao(d[:codigo])[:icone] }
    end

    cond = PrevisaoTempo.condicao(@previsao[:agora][:codigo], dia: @previsao[:agora].fetch(:dia, true))
    {
      local:       @car_wash.bairro.presence || "no seu bairro",
      titulo:      titulo_chuva(horas),
      temperatura: @previsao[:agora][:temperatura],
      condicao:    cond[:texto],
      icone:       cond[:icone],
      max:         dia_hoje&.dig(:max),
      min:         dia_hoje&.dig(:min),
      horas:       horas,
      dias:        proximos,
      aviso:       aviso_hora_off
    }
  end

  def tempo_indisponivel
    if @car_wash.has_valid_coordinates?
      { indisponivel: "falhou",
        mensagem: "A previsão não respondeu agora. O painel tenta de novo em alguns minutos." }
    else
      { indisponivel: "sem_local",
        mensagem: "O lava-rápido está sem localização no mapa, então não dá pra buscar a previsão. Confira o endereço completo (rua, número, bairro e cidade) em Meu negócio e salve.",
        link: Rails.application.routes.url_helpers.manage_car_wash_path(@car_wash) }
    end
  end

  # "Chuva a partir das 16h" / "Pode chover às 15h" / "Sem chuva nas próximas horas".
  def titulo_chuva(horas)
    forte = horas.find { |h| h[:chuva] >= 50 }
    return "Chuva a partir das #{forte[:hora]}" if forte
    fraca = horas.find { |h| h[:chuva] >= 30 }
    return "Pode chover às #{fraca[:hora]}" if fraca
    "Sem chuva nas próximas horas"
  end

  # Com chance de chuva alta, a Hora Off soma o extra sozinha (PrecoDinamico).
  # Só avisa se o dono deixou a Hora Off e o extra de chuva ligados.
  def aviso_hora_off
    return nil unless @car_wash.hora_off_enabled && @car_wash.hora_off_chuva_enabled

    hoje = @agora.to_date
    dia = @previsao[:dias].find { |d| d[:data] >= hoje.iso8601 && d[:chuva] >= PrevisaoChuva::LIMITE }
    return nil unless dia

    data = Date.parse(dia[:data])
    quando = data == hoje ? "Hoje" : data == hoje + 1 ? "Amanhã" : DIAS_SEMANA[data.wday]
    "#{quando} a chance de chuva passa de #{PrevisaoChuva::LIMITE}%: a Hora Off soma " \
      "+#{PrecoDinamico::EXTRA_CHUVA}% de desconto sozinha nos horários vazios."
  end

  # ── Vagas livres no resto do dia ───────────────────────────────────────
  def vagas
    fecha = @car_wash.closing_at(@agora)
    return { aberto: false, motivo: "Fechado hoje" } if fecha.nil? || @car_wash.closed_on?(@agora.to_date)

    passo = PASSO * 60
    primeiro = @agora.beginning_of_day + ((@agora.seconds_since_midnight / passo.to_f).ceil * passo).seconds
    abre = abertura(@agora)
    primeiro = abre if abre && primeiro < abre

    slots = []
    s = primeiro
    while s + PASSO.minutes <= fecha && slots.size < MAX_VAGAS
      slots << s
      s += PASSO.minutes
    end
    return { aberto: false, motivo: "Expediente encerrado" } if slots.empty?

    linhas = Appointment.with_preloaded_occupancy([@car_wash.id], from: slots.first, to: slots.last + PASSO.minutes) do
      slots.map do |slot|
        ocupados = Appointment.peak_concurrency_during(car_wash: @car_wash, start_at: slot, end_at: slot + PASSO.minutes)
        cap = @car_wash.capacity_for(slot)
        { hora: slot.strftime("%H:%M"), ocupados: [ocupados, cap].min, capacidade: cap, tag: tag(slot, ocupados, cap) }
      end
    end

    livre = linhas.find { |l| l[:ocupados] < l[:capacidade] && l[:tag] != "pausa" }
    { aberto: true, proximo_livre: livre&.dig(:hora), linhas: linhas, mais: s + PASSO.minutes <= fecha }
  end

  def abertura(dia)
    oh = @car_wash.operating_hours.detect { |h| h.day_of_week == dia.wday }
    return nil unless oh&.opens_at
    dia.beginning_of_day + oh.opens_at.seconds_since_midnight.seconds
  end

  # cheio > pausa > Hora Off (horário fraco) > Pico (horário forte); senão nada.
  def tag(slot, ocupados, cap)
    return "cheio" if ocupados >= cap
    return "pausa" if @car_wash.pausado_para?(slot, @agora)
    return nil unless @car_wash.preco_dinamico_ativo?

    case @car_wash.nivel_demanda(slot)
    when "fraco" then @car_wash.hora_off_enabled ? "off" : nil
    when "forte" then @car_wash.hora_pico_enabled ? "pico" : nil
    end
  end

  # ── Amanhã ─────────────────────────────────────────────────────────────
  def amanha
    dia = @agora.to_date + 1
    rotulo = "#{DIAS_SEMANA[dia.wday][0, 3].downcase} #{dia.day} #{MESES[dia.month - 1]}"
    fechado = @car_wash.closed_on?(dia) ||
              @car_wash.operating_hours.none? { |h| h.day_of_week == dia.wday && h.opens_at && h.closes_at }

    # Sem contagem de Last Minute: ele só existe pros próximos 30 min
    # (CarWash::JANELA_LAST_MINUTE), nunca é marcado pro dia seguinte.
    chuva = @previsao && @previsao[:dias].find { |d| d[:data] == dia.iso8601 }&.dig(:chuva)

    marcados = @car_wash.appointments.occupying_capacity
                        .where(scheduled_at: dia.in_time_zone.all_day)
                        .includes(:service).order(:scheduled_at).to_a

    {
      rotulo:    rotulo,
      fechado:   fechado,
      total:     marcados.size,
      valor:     marcados.sum(&:effective_price).round(2),
      primeiro:  marcados.first&.scheduled_at&.strftime("%H:%M"),
      chuva:     chuva
    }
  end
end
