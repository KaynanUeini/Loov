class HomeController < ApplicationController
  def index
    # Dono e atendente veem o dashboard, que não usa nada da vitrine dos
    # clientes. Antes, toda abertura do painel montava as listas e as médias
    # de avaliação de todas as lojas (consultas que crescem com o número de
    # lojas); com o banco lento isso passava do rack-timeout e virava 500 —
    # o 500 do dashboard de 17/12, enquanto Agenda e Financeiro funcionavam.
    if user_signed_in? && (current_user.owner? || current_user.attendant?)
      carregar_dashboard
      return
    end

    # ── IDs de lava-rápidos abertos AGORA ─────────────────────────────────
    now       = Time.current.in_time_zone("America/Sao_Paulo")
    now_sec   = now.seconds_since_midnight.to_i
    today_dow = now.wday

    @open_car_wash_ids = OperatingHour
      .where(day_of_week: today_dow)
      .select do |oh|
        opens  = oh.opens_at.seconds_since_midnight.to_i  rescue 0
        closes = oh.closes_at.seconds_since_midnight.to_i rescue 86400
        now_sec >= opens && now_sec < closes
      end
      .map(&:car_wash_id)
      .to_set

    # ── BASE ───────────────────────────────────────────────────────────────
    @car_washes = CarWash.no_ar # desativado ou sem terminar o cadastro não aparece

    # ── ORDENAR POR DISTÂNCIA ──────────────────────────────────────────────
    if params[:latitude].present? && params[:longitude].present?
      begin
        latitude       = params[:latitude].to_f
        longitude      = params[:longitude].to_f
        with_coords    = @car_washes.select(&:has_valid_coordinates?).sort_by { |cw| cw.distance_to([latitude, longitude], :km) }
        without_coords = @car_washes.reject(&:has_valid_coordinates?)
        @car_washes    = with_coords + without_coords
      rescue => e
        Rails.logger.error("Erro ao calcular distância: #{e.message}")
      end
    end

    # ── BUSCA: nome, endereço e serviço ───────────────────────────────────
    @search_results = []
    if params[:search].present?
      term = params[:search].strip
      cw_ids_by_service = Service
        .where("title ILIKE ?", "%#{term}%")
        .pluck(:car_wash_id)
        .uniq

      matched = @car_washes.select do |cw|
        cw.name.match?(/#{Regexp.escape(term)}/i) ||
        cw.address.to_s.match?(/#{Regexp.escape(term)}/i) ||
        cw_ids_by_service.include?(cw.id)
      end

      @search_results = matched.sort_by { |cw| @open_car_wash_ids.include?(cw.id) ? 0 : 1 }
    end

    # ── SEÇÕES: abertos primeiro ───────────────────────────────────────────
    # Aumentado de 8 → 50 pra suportar dezenas de lava-rápidos seedados
    # (60+ bairros de SP, agora também Osasco). Os filtros client-side
    # (Aberto agora / Perto de mim / Melhores avaliados / categoria) já
    # filtram visualmente; o gargalo era apenas o cap no controller.
    @nearby_car_washes = @car_washes
      .first(80)
      .sort_by { |cw| @open_car_wash_ids.include?(cw.id) ? 0 : 1 }
      .first(50)


    @location_name = params[:location_name].presence

    # ── ABA DISPONÍVEIS ────────────────────────────────────────────────────
    @disponivel_slots        = []
    @disponivel_has_location = params[:latitude].present? && params[:longitude].present?

    if user_signed_in? && current_user.client? && @disponivel_has_location
      lat        = params[:latitude].to_f
      lon        = params[:longitude].to_f
      nearby_open = CarWash.no_ar
        .where(id: @open_car_wash_ids.to_a)
        .select(&:has_valid_coordinates?)
        .select { |cw| cw.distance_to([lat, lon], :km) <= 5.0 }
        .sort_by { |cw| cw.distance_to([lat, lon], :km) }
        .first(6)

      nearby_open.each do |cw|
        wash_services = cw.services.last_minute.order(:price)
        next if wash_services.empty?

        # Este bloco tinha a QUINTA cópia da regra de vaga, e a mais divergente
        # das cinco: contava agendamentos com scheduled_at IGUAL ao candidato,
        # não sobrepostos. Uma lavagem de 90 min começando 10:00 não bloqueava
        # 10:30 aqui, então a home web anunciava vaga que o app e o checkout
        # recusavam. Agora pergunta ao model, como os outros.
        available_slot = cw.last_minute_slot(now)
        next unless available_slot

        # Ter vaga não basta: o serviço precisa CABER — terminar antes de
        # fechar e ter capacidade pela duração inteira, que é o que o checkout
        # cobra.
        cabem = wash_services.select { |s| cw.last_minute_cabe?(available_slot, s) }
        next if cabem.empty?

        # Mesmo preço que a lista do Last Minute mostra (Hora Off / Hora Pico).
        precos = PrecoDinamico.new(cw, agora: now)

        @disponivel_slots << {
          car_wash:    cw,
          slot:        available_slot,
          services:    cabem,
          min_price:   cabem.map { |s| precos.para(s, available_slot, last_minute: true).preco }.min,
          distance_km: cw.distance_to([lat, lon], :km).round(1)
        }
      end
    end
  end

  private

  # Números do dashboard do dono/atendente (home "/").
  def carregar_dashboard
    @car_wash = current_car_wash
    if @car_wash
      today_start     = Time.current.beginning_of_day
      today_end       = Time.current.end_of_day
      @today_total    = @car_wash.appointments.where(scheduled_at: today_start..today_end).where.not(status: "cancelled").count
      # Mesma regra do painel (Owner::CheckinsController#index): avulso em
      # andamento fica em "Em aberto" e fora do faturado até terminar.
      atendidos_hoje  = @car_wash.appointments
                          .where(scheduled_at: today_start..today_end, status: "attended")
                          .includes(:service, :vehicle_check, :car_wash)
                          .to_a
      andamento       = atendidos_hoje.select(&:em_andamento?)
      concluidos      = atendidos_hoje - andamento
      @today_attended = concluidos.size
      @today_pending  = @car_wash.appointments.where(scheduled_at: today_start..today_end, status: "confirmed").count + andamento.size
      faltas_hoje     = @car_wash.appointments.faltas_pagas.where(scheduled_at: today_start..today_end)
      # O faturado explica de onde veio: lavagens e faltas pagas, em separado.
      @today_faltas   = { count: faltas_hoje.count, revenue: faltas_hoje.sum(Appointment::FALTA_NET_SQL).to_f }
      @today_revenue  = concluidos.sum { |a| a.effective_price - a.taxas_total } + @today_faltas[:revenue]
      @upcoming_count = @car_wash.appointments
                          .where(status: "confirmed")
                          .where(scheduled_at: Time.current..7.days.from_now)
                          .count

      # ── CHECKLIST DE ATIVAÇÃO ─────────────────────────────────────────
      if current_user.owner?
        step_hours   = @car_wash.operating_hours.any?
        step_service = @car_wash.services.any?
        @activation_complete = step_hours && step_service

        unless @activation_complete
          @activation_steps = [
            {
              key:   :hours,
              done:  step_hours,
              label: "Cadastre seus horários de funcionamento",
              cta:   "Configurar",
              url:   manage_car_wash_path(@car_wash, anchor: "hours"),
              icon:  "fa-clock"
            },
            {
              key:   :service,
              done:  step_service,
              label: "Adicione pelo menos um serviço",
              cta:   "Adicionar",
              url:   manage_car_wash_path(@car_wash, anchor: "services"),
              icon:  "fa-tag"
            }
          ]
        end
      end
    end
  end
end
