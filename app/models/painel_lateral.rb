# Terceira coluna do painel do dono no computador (só aparece quando sobra
# espaço à direita): Tempo no bairro, Vagas livres no resto do dia e Amanhã.
#
# Só leitura e só informação: a Hora Off e a Hora Pico continuam automáticas
# (PrecoDinamico); aqui o dono só enxerga o que já vai acontecer.
class PainelLateral
  PASSO       = CarWash::PASSO_LAST_MINUTE # 30 min, a mesma marca da agenda
  MAX_VAGAS   = 12                          # linhas de horário no bloco
  DIAS_SEMANA = %w[Domingo Segunda Terça Quarta Quinta Sexta Sábado].freeze
  MESES       = %w[jan fev mar abr mai jun jul ago set out nov dez].freeze

  def self.para(car_wash, agora: Time.current)
    new(car_wash, agora).dados
  end

  def initialize(car_wash, agora)
    @car_wash = car_wash
    @agora    = agora
  end

  def dados
    { tempo: tempo, vagas: vagas, amanha: amanha }
  end

  # ── Tempo ──────────────────────────────────────────────────────────────
  # A previsão é buscada pelo navegador do dono direto na Open-Meteo: o
  # servidor no Render divide o endereço de internet com outros sites e o
  # limite diário gratuito de lá se esgota. Aqui só vai a coordenada
  # arredondada (~1 km) e o nome do bairro.
  def tempo
    unless @car_wash.has_valid_coordinates?
      return { indisponivel: "sem_local",
               mensagem: "O lava-rápido está sem localização no mapa, então não dá pra buscar a previsão. Confira o endereço completo (rua, número, bairro e cidade) em Meu negócio e salve.",
               link: Rails.application.routes.url_helpers.manage_car_wash_path(@car_wash) }
    end

    { lat:   @car_wash.latitude.to_f.round(2),
      lng:   @car_wash.longitude.to_f.round(2),
      local: @car_wash.bairro.presence || "no seu bairro" }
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
    marcados = @car_wash.appointments.occupying_capacity
                        .where(scheduled_at: dia.in_time_zone.all_day)
                        .includes(:service).order(:scheduled_at).to_a

    {
      rotulo:    rotulo,
      fechado:   fechado,
      total:     marcados.size,
      valor:     marcados.sum(&:effective_price).round(2),
      primeiro:  marcados.first&.scheduled_at&.strftime("%H:%M"),
      data:      dia.iso8601 # o navegador acha a chance de chuva do dia por ela
    }
  end
end
