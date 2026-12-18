module Owner
  class NotificationsController < ApplicationController
    skip_before_action :verify_authenticity_token
    before_action :authenticate_user!
    before_action :ensure_owner_or_attendant

    # GET /owner/notifications — JSON pro app; no site, a página da Central
    # (porte da OwnerNotificacoesScreen) com a mesma lista embutida.
    def index
      respond_to do |format|
        format.html { @notifications = build_notifications }
        format.json { render json: build_notifications }
      end
    end

    # PATCH /owner/notifications/:id/read
    def read
      key = params[:id].to_s
      nr  = NotificationRead.find_or_initialize_by(user: current_user, key: key)
      nr.read_at = Time.current
      nr.save!
      render json: { ok: true }
    end

    # POST /owner/notifications/read_all
    def read_all
      current = build_notifications
      now     = Time.current
      current.each do |n|
        nr = NotificationRead.find_or_initialize_by(user: current_user, key: n[:id])
        nr.read_at = now
        nr.save!
      end
      render json: { ok: true, marked: current.size }
    end

    private

    def ensure_owner_or_attendant
      return if current_user&.owner? || current_user&.attendant?
      respond_to do |format|
        format.html { redirect_to root_path, alert: "Acesso negado." }
        format.json { render json: { error: "Acesso negado." }, status: :forbidden }
      end
    end

    # Backfill heurístico: AttendantActivity legada sem `items` ainda tem o
    # `body` formatado tipo "Nome alterou A de X para Y, B de M para N e C..."
    # Quebramos em itens pra renderizar como lista no app.
    def derive_items_from_body(body)
      text = body.to_s
      return [] if text.empty?
      # Remove o prefixo "<nome> alterou "
      stripped = text.sub(/\A.*?alterou\s+/i, '')
      # Última cláusula vem precedida de " e mais N mudanças" ou " e <coisa>".
      # Substitui o último " e " por separador especial pra split funcionar.
      with_sep = stripped.sub(/\s+e\s+(?=[^,]*\z)/, '__SEP__')
      parts = with_sep.split(/__SEP__|,\s+/).map(&:strip).reject(&:empty?)
      parts.map { |p| p.sub(/\A./) { |m| m.upcase } }
    rescue
      []
    end

    def build_notifications
      # linked_car_wash: o do dono ou, pro atendente, o da equipe dele. Com
      # car_washes.first o atendente ficava sem lava-rápido e só via suporte.
      car_wash = current_user.linked_car_wash
      reads    = current_user.notification_reads.pluck(:key, :read_at).to_h

      notifications = []

      # ── 1. Disponíveis aguardando aceite ────────────────────────────────────
      if car_wash
        car_wash.appointments
                .where(appointment_type: "disponivel", status: "pending_acceptance")
                .where("acceptance_expires_at > ?", Time.current)
                .includes(:user, :service)
                .each do |a|
          key = "disponivel-#{a.id}"
          notifications << {
            id:         key,
            type:       "disponivel",
            title:      "Pedido disponível aguardando aceite",
            desc:       "#{a.display_client} · #{a.service&.title} · #{a.scheduled_at.in_time_zone('America/Sao_Paulo').strftime('%H:%M')}",
            route:      "OwnerDisponivel",
            params:     { appointment_id: a.id },
            created_at: a.created_at.iso8601,
            read:       reads.key?(key)
          }
        end
      end

      # ── 1a. Cliente de Last Minute diz que não foi atendido ─────────────────
      # Fica na central enquanto o prazo de 24h pra responder estiver aberto.
      if car_wash
        NaoAtendido.vencer!(car_wash.nao_atendidos)
        car_wash.nao_atendidos.aguardando.includes(appointment: :service).each do |c|
          key = "nao_atendido-#{c.id}"
          notifications << {
            id:         key,
            type:       "nao_atendido",
            title:      "Cliente diz que não foi atendido",
            desc:       "#{c.appointment.display_client} · Last Minute das #{c.appointment.scheduled_at.in_time_zone('America/Sao_Paulo').strftime('%H:%M')} · responda até #{c.prazo_em.in_time_zone('America/Sao_Paulo').strftime('%d/%m às %H:%M')}",
            route:      "OwnerTabs",
            params:     { screen: "OwnerDashboard" },
            created_at: c.created_at.iso8601,
            read:       reads.key?(key)
          }
        end
      end

      # ── 1a'. Cliente cancelou (comum ou desistência do Last Minute) ─────────
      # Últimas 24h, pra quem não viu o push: a vaga voltou pra agenda.
      if car_wash
        car_wash.appointments
                .where(status: "cancelled", cancelled_by_role: "client")
                .where("appointments.updated_at > ?", 24.hours.ago)
                .includes(:user, :service)
                .order(updated_at: :desc).limit(20).each do |a|
          key  = "cliente_cancelou-#{a.id}"
          hora = a.scheduled_at.in_time_zone("America/Sao_Paulo").strftime("%d/%m às %H:%M")
          lm   = a.disponivel?
          notifications << {
            id:         key,
            type:       "cliente_cancelou",
            title:      lm ? "Cliente desistiu do Last Minute" : "Cliente cancelou um horário",
            desc:       "#{a.display_client} · #{a.service&.title} · #{hora}" +
                        (lm ? " · desistiu no prazo de 2 min, o valor pago voltou pra ele" : " · a vaga voltou pra sua agenda"),
            route:      "OwnerTabs",
            params:     { screen: "OwnerAgenda" },
            created_at: a.updated_at.iso8601,
            read:       reads.key?(key)
          }
        end
      end

      # ── 1b. Ciclo da análise de IA aberto (apenas owner) ─────────────────────
      # Fica na central enquanto o ciclo atual não tiver análise (até 3 dias
      # depois de abrir), pra quem não viu o push.
      if current_user.owner? && car_wash
        inicio = AiInsight.inicio_do_ciclo
        ultima = AiInsight.current_for(car_wash)
        gerou  = ultima&.ready? && ultima.generated_at.to_date >= inicio
        if !gerou && (Date.current - inicio).to_i <= 3
          txt = AiInsightReminders.texto(car_wash, inicio)
          key = "ai_cycle-#{inicio}"
          notifications << {
            id:         key,
            type:       "ai_insights_cycle",
            title:      txt[:title],
            desc:       txt[:body],
            route:      "OwnerAiInsights",
            params:     {},
            created_at: inicio.in_time_zone("America/Sao_Paulo").change(hour: 18).iso8601,
            read:       reads.key?(key)
          }
        end
      end

      # ── 2. Aprovações pendentes (apenas owner) ──────────────────────────────
      if current_user.owner? && car_wash
        car_wash.pending_changes.where(status: "pending").order(created_at: :desc).each do |pc|
          key = "pending_change-#{pc.id}"
          notifications << {
            id:         key,
            type:       "pending_change",
            title:      "Aprovação pendente",
            desc:       pc.description.to_s.truncate(120),
            route:      "OwnerMudancasPendentes",
            params:     {},
            created_at: pc.created_at.iso8601,
            read:       reads.key?(key)
          }
        end
      end

      # ── 3. Tickets de suporte com resposta nova ─────────────────────────────
      # Wrap em rescue: tabela support_ticket_messages pode não existir em
      # ambientes onde a migration ainda não rodou — não pode derrubar TODA
      # a tela de notificações por causa disso.
      begin
        current_user.support_tickets
                    .where(status: %w[open in_progress])
                    .includes(:messages)
                    .each do |t|
          last = t.messages.order(:created_at).last
          next unless last && last.from_admin?
          key = "support_reply-#{t.id}-#{last.id}"
          notifications << {
            id:         key,
            type:       "support_reply",
            title:      "Nova resposta do suporte",
            desc:       last.body.to_s.truncate(120),
            route:      "OwnerSupport",
            params:     { ticket_id: t.id },
            created_at: last.created_at.iso8601,
            read:       reads.key?(key)
          }
        end
      rescue ActiveRecord::StatementInvalid => e
        Rails.logger.warn("[Notifications] support_tickets ignorado: #{e.message.to_s.truncate(120)}")
      end

      # ── 4. Atividades do atendente (alterações diretas) ─────────────────────
      if current_user.owner? && car_wash
        AttendantActivity.where(car_wash: car_wash)
                         .where("created_at >= ?", 30.days.ago)
                         .order(created_at: :desc)
                         .each do |act|
          key = "attendant_activity-#{act.id}"
          # `items` = lista estruturada (uma string por mudança). Se a
          # atividade foi criada antes da coluna `items` existir, derivamos
          # do body legado parsing as cláusulas "alterou X de Y para Z e ..."
          items = act.items rescue nil
          items = [] unless items.is_a?(Array)
          items = derive_items_from_body(act.body) if items.empty?
          notifications << {
            id:         key,
            type:       "attendant_activity",
            title:      act.title,
            desc:       act.body.to_s.truncate(160),
            items:      items,
            route:      "OwnerGerenciar",
            params:     {},
            created_at: act.created_at.iso8601,
            read:       reads.key?(key)
          }
        end
      end

      # ── 5. AI Insights pronta (apenas owner: atendente não abre a análise) ──
      if current_user.owner? && car_wash
        insight = AiInsight.current_for(car_wash)
        if insight && insight.respond_to?(:ready?) && insight.ready? && !insight.expired?
          key = "ai_insight-#{insight.id}"
          notifications << {
            id:         key,
            type:       "ai_insight",
            title:      "Análise AI Insights pronta",
            desc:       "Sua análise do ciclo está disponível para revisão.",
            route:      "OwnerAiInsights",
            params:     {},
            created_at: insight.generated_at.iso8601,
            read:       reads.key?(key)
          }
        end
      end

      notifications.sort_by! { |n| -Time.iso8601(n[:created_at]).to_i }
      # Onde cada aviso leva no site (no app é a `route`).
      notifications.each { |n| n[:href] = href_do_site(n[:route], car_wash) }
      notifications
    end

    def href_do_site(route, car_wash)
      case route
      when "OwnerMudancasPendentes" then owner_pending_changes_path
      when "OwnerAiInsights"        then owner_financial_tracking_path
      when "OwnerSupport"           then suporte_path
      when "OwnerGerenciar"         then car_wash ? manage_car_wash_path(car_wash) : root_path
      else root_path
      end
    end
  end
end
