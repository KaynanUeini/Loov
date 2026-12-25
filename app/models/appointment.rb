class Appointment < ApplicationRecord
  belongs_to :user, optional: true
  belongs_to :car_wash
  belongs_to :service
  has_one :review, dependent: :destroy
  has_one :nao_atendido, dependent: :destroy
  # Vale de fidelidade usado neste atendimento (ver LoyaltyReward).
  has_one :vale_aplicado, class_name: "LoyaltyReward", foreign_key: :appointment_id, inverse_of: :appointment
  # Ficha do carro na entrada. delete (não destroy): a ficha é readonly e só
  # some junto com o atendimento quando a conta do lava-rápido é apagada.
  has_one :vehicle_check, dependent: :delete

  # Carro deste agendamento: o informado no "Agendar outro carro" ou, sem ele,
  # o do perfil do cliente.
  def placa_do_carro
    vehicle_plate.presence || user&.vehicle_plate.presence
  end

  def modelo_do_carro
    vehicle_plate.present? ? vehicle_model.presence : user&.vehicle_model.presence
  end

  # Fidelidade acompanha o status: concluir marca o vale aplicado como usado e,
  # se esta visita completou o cartão, dá um vale novo pra próxima; desfazer o
  # "compareceu" desfaz os dois. after_commit: o aviso de vale novo só sai com
  # o atendimento gravado.
  after_commit :sincronizar_fidelidade, on: [:create, :update], if: -> { saved_change_to_status? }
  # Last Minute: estima a taxa do pagamento pelo meio escolhido até o Stripe
  # dizer o valor real (registrar_taxa_real!).
  before_save :estimar_taxa_pagamento, if: -> { disponivel? && !taxa_pagamento_real? && (will_save_change_to_prepayment_amount? || will_save_change_to_metodo_pagamento? || taxa_pagamento.nil?) }

  # ── TIPOS ─────────────────────────────────────────────────────────────────
  TYPES = %w[regular disponivel].freeze

  # ── STATUS ────────────────────────────────────────────────────────────────
  # regular:            confirmed → attended | no_show | cancelled
  # disponivel:         pending_acceptance → confirmed → attended | no_show | cancelled
  #                     pending_acceptance → rejected  (dono recusou ou timeout)
  #                     awaiting_payment → pending_acceptance (banco confirmou o 3DS)
  #                     awaiting_payment → cancelled (cliente/banco não confirmou)
  #
  # awaiting_payment: reserva do site cujo banco pediu confirmação extra (3DS)
  # pros 35%. Segura a vaga enquanto o cliente confirma, mas o dono ainda não
  # vê nem é avisado — o pedido só existe pra ele depois do banco aprovar.
  #
  # Pix (metodo_pagamento "pix"): Pix não reserva valor como o cartão, então a
  # ordem inverte. pending_acceptance → (dono aceita) awaiting_pix → confirmed
  # quando o Pix cai, ou → cancelled se o cliente não paga em PIX_TTL. Em
  # awaiting_pix a vaga fica guardada pro cliente (some da vitrine), mas ainda
  # não é reserva: não entra na agenda nem no check-in.
  STATUSES = %w[confirmed pending_acceptance awaiting_payment awaiting_pix attended no_show cancelled rejected].freeze
  PAYMENT_AUTH_TTL = 5.minutes # tempo pro cliente confirmar no banco
  PIX_TTL          = 3.minutes # tempo pro cliente pagar o Pix depois do aceite
  METODOS_PAGAMENTO = %w[cartao pix].freeze

  # ── COMISSÃO E PRÉ-PAGAMENTO ──────────────────────────────────────────────
  PREPAYMENT_PCT   = 0.35  # 35% do valor total pago no app
  # Last Minute aceito: o cliente ainda pode desistir com estorno integral
  # por este tempo depois do aceite (ou do Pix pago). Depois, não cancela pelo
  # app e o sinal fica com o lava-rápido se ele não for.
  ARREPENDIMENTO_LM = 2.minutes
  COMMISSION_PCT   = 0.05  # 5% do valor total retido pela Loov
  # Taxa do Stripe sobre o que passa no app, por meio de pagamento. Quem paga
  # é o lava-rápido, no Last Minute. Serve só de estimativa até o pagamento
  # cair: aí vale o que o Stripe cobrou (registrar_taxa_real!). Conferir estes
  # números no painel do Stripe; mudou lá, muda aqui e na página inicial.
  TAXA_STRIPE = {
    "cartao" => { pct: 0.0399, fixo: 0.39 },
    "pix"    => { pct: 0.0119, fixo: 0.0 }
  }.freeze
  PREPAGO_MINIMO   = 0.50  # abaixo disso o Stripe não cobra: sem pré-pagamento
  ACCEPTANCE_TTL   = 3.minutes # timeout para aceite do dono

  # Receita líquida do dono por atendimento, em SQL (exige joins(:service)).
  # Mesma conta do effective_price menos a comissão: o preço ajustado no
  # check-in vale mais que o de tabela do serviço.
  GROSS_PRICE_SQL = "COALESCE(appointments.price_override, services.price)".freeze
  # Falta paga: o cliente pagou no app (sinal do comum, a parte do Last
  # Minute) e não veio. O que ele pagou fica com o lava-rápido, menos a taxa
  # da Loov (5% do total, só no Last Minute; o sinal do comum não tem taxa).
  # Fica de fora quando o "Não fui atendido" devolveu o dinheiro ao cliente.
  FALTA_PAGA_SQL = <<~SQL.squish.freeze
    appointments.status = 'no_show'
    AND COALESCE(appointments.prepayment_amount, 0) > 0
    AND appointments.stripe_payment_intent_id IS NOT NULL
    AND NOT EXISTS (SELECT 1 FROM nao_atendidos na
                    WHERE na.appointment_id = appointments.id AND na.contado_em IS NOT NULL)
  SQL
  # O que sai da parte do app no Last Minute: a taxa da Loov e a do pagamento.
  TAXAS_SQL = "(COALESCE(appointments.commission_amount, 0) + COALESCE(appointments.taxa_pagamento, 0))".freeze
  FALTA_NET_SQL = "COALESCE(appointments.prepayment_amount, 0) - #{TAXAS_SQL}".freeze
  # Receita líquida do dono: atendido rende o preço menos a taxa; falta paga
  # rende o que foi pago no app menos a taxa. Somar só sobre .faturados.
  NET_REVENUE_SQL = "(CASE WHEN appointments.status = 'no_show' THEN #{FALTA_NET_SQL} " \
                    "ELSE #{GROSS_PRICE_SQL} - #{TAXAS_SQL} END)".freeze

  # ── VALIDAÇÕES ────────────────────────────────────────────────────────────
  validates :scheduled_at,  presence: true
  validates :appointment_type, inclusion: { in: TYPES }
  validates :walk_in_name,  presence: true, if: :walk_in?

  # Flag para pular a validação de capacidade quando o caller tem um motivo
  # explícito (walk-in com override do dono, seed, migração, etc.). Todo caminho
  # "normal" de criação (cliente via app ou Disponível) continua obrigatório
  # a respeitar capacidade — a checagem no model é a rede de segurança final.
  attr_accessor :skip_capacity_check

  # Validações de "é um horário válido para marcar" rodam só na criação ou
  # quando o horário muda. Uma vez criado, o agendamento fica imune — senão
  # mudanças de status (compareceu/ausente) quebrariam em casos limítrofes
  # (ex: owner editou operating_hours depois, ou validação ficou mais estrita).
  validate :within_operating_hours, unless: -> { walk_in? || ja_aconteceu? },
           if: -> { new_record? || will_save_change_to_scheduled_at? || will_save_change_to_service_id? }
  validate :not_during_closure, unless: :walk_in?,
           if: -> { new_record? || will_save_change_to_scheduled_at? }
  # Só na reserva ou quando o serviço muda: confirmar presença (compareceu,
  # ausente) não pode travar porque a categoria do serviço mudou depois, ou
  # porque a regra ficou mais estrita (o dono ficava sem finalizar a pendência).
  validate :service_allows_disponivel, if: -> { disponivel? && (new_record? || will_save_change_to_service_id?) }
  validate :fits_in_capacity, unless: -> { skip_capacity_check || ja_aconteceu? },
           if: -> { new_record? || will_save_change_to_scheduled_at? || will_save_change_to_service_id? }

  # Horário que já começou e não está mudando: o dono só está acertando o que
  # aconteceu (trocar o serviço de uma pendência de ontem, por exemplo).
  # Capacidade e horário de fechar protegem a agenda daqui pra frente; no
  # passado não há o que proteger, e travar ali só impedia o acerto.
  def ja_aconteceu?
    persisted? && !will_save_change_to_scheduled_at? && scheduled_at.present? && scheduled_at <= Time.current
  end

  # ── SCOPES ────────────────────────────────────────────────────────────────
  scope :regular,            -> { where(appointment_type: "regular") }
  scope :disponivel,         -> { where(appointment_type: "disponivel") }
  scope :pending_acceptance, -> { where(status: "pending_acceptance") }
  scope :confirmed,          -> { where(status: "confirmed") }
  scope :attended,           -> { where(status: "attended") }
  scope :no_show,            -> { where(status: "no_show") }
  # O que entra no faturamento: atendidos e faltas pagas (FALTA_PAGA_SQL).
  scope :faltas_pagas,       -> { where(FALTA_PAGA_SQL) }
  scope :faturados,          -> { where("appointments.status = 'attended' OR (#{FALTA_PAGA_SQL})") }
  scope :cancelled,          -> { where(status: "cancelled") }
  scope :rejected,           -> { where(status: "rejected") }
  # A lavagem em que o cliente usou o vale de fidelidade não conta carimbo:
  # ela é a recompensa. O cartão novo começa a pontuar na visita seguinte.
  scope :que_contam_carimbo, -> {
    where.not(id: LoyaltyReward.where.not(used_at: nil).where.not(appointment_id: nil).select(:appointment_id))
  }

  # Agendamentos disponíveis com aceite expirado (para o job de limpeza)
  scope :expired_pending, -> {
    pending_acceptance
      .disponivel
      .where("acceptance_expires_at < ?", Time.current)
  }

  # ÚNICA fonte de verdade para "este agendamento ocupa uma vaga da
  # capacidade do lava-rápido agora". Use em todo lugar que precise
  # contar quantos agendamentos sobrepõem um horário — assim não dá
  # pra uma parte do código ficar out-of-sync com outra.
  #
  # Inclui:
  #   - confirmed       (reserva regular aceita)
  #   - attended        (inclui walk-ins, que são criados já como attended)
  #   - pending_acceptance apenas se o TTL do aceite ainda não expirou.
  #     Se o job de limpeza travar (Render free tier pode engolir jobs
  #     async), esse filtro evita que um pendente-zumbi bloqueie slot.
  scope :occupying_capacity, -> {
    where(
      "appointments.status IN (?) OR " \
      "(appointments.status IN (?) AND appointments.acceptance_expires_at > ?)",
      %w[confirmed attended],
      %w[pending_acceptance awaiting_payment awaiting_pix],
      Time.current
    )
  }

  # Expira aceites pendentes que já passaram do TTL de 3 min. Em Render free
  # tier o ActiveJob :async não é confiável (jobs morrem entre requests), então
  # a expiração é lazy: qualquer request relevante pode chamar este método
  # como rede de segurança. Throttled via cache pra não martelar o banco.
  # Retorna o número de registros expirados (0 se throttled ou nada a fazer).
  def self.expire_stale_disponivel_acceptances!
    # Throttle: no máximo uma execução por 30 segundos, app-wide. Se o cache
    # não estiver configurado ou falhar, roda mesmo assim (fail-open).
    if Rails.cache.respond_to?(:exist?) && Rails.cache.exist?("appointments:expire_stale:last_run")
      return 0
    end

    # awaiting_payment vale pros dois tipos: o agendamento comum com sinal
    # também segura o horário só enquanto o banco confirma.
    stale = where(status: %w[pending_acceptance awaiting_payment])
              .where("status = 'awaiting_payment' OR appointment_type = 'disponivel'")
              .where("acceptance_expires_at < ?", Time.current)

    # Um a um, pelo expire!: ele trava a linha e confere status e prazo de
    # novo antes de cancelar. O update_all de antes podia derrubar um pedido
    # que o dono aceitou entre a consulta e a gravação (já cobrado), e
    # liberava a reserva no cartão antes de saber se o cancelamento valeria.
    count = 0
    stale.order(:acceptance_expires_at).limit(100).each do |a|
      count += 1 if a.expire!
    end

    # Pix vencido: um a um, porque o Pix pode ter caído no último segundo (aí
    # confirma em vez de cancelar) e o dono é avisado de que a vaga voltou.
    where(status: "awaiting_pix").where("acceptance_expires_at < ?", Time.current).find_each do |a|
      a.expirar_pix!
      count += 1
    end

    begin
      Rails.cache.write("appointments:expire_stale:last_run", Time.current, expires_in: 30.seconds)
    rescue
      # cache indisponível — sem problema, na próxima chamada roda de novo
    end

    count
  rescue => e
    Rails.logger.warn("Appointment.expire_stale_disponivel_acceptances! failed: #{e.message}")
    0
  end

  # ── HELPERS DE TIPO ───────────────────────────────────────────────────────
  # Ficha de entrada obrigatória e ainda não feita: o dono ligou a ficha e
  # não deixou o atendente pular, então o carro só sai como atendido com a
  # ficha (fotos ou desenho, conforme o modo). Vale pro avulso também: ele
  # nasce atendido, mas com a ficha obrigatória o serviço só começa quando a
  # ficha é feita no pátio — antes o avulso escapava da regra e o tempo
  # corria sem ficha. Uma ficha pulada vale: com a ficha obrigatória
  # ninguém pula, então pulada só existe de quando ela era opcional.
  # Pendência de dia anterior não pede ficha: o carro já foi embora, não
  # tem o que registrar; o dono só diz se o cliente veio ou não.
  def ficha_pendente?
    return false unless car_wash.ficha_obrigatoria?
    return false if scheduled_at < Time.zone.now.beginning_of_day
    vehicle_check.nil?
  end

  # Quando este agendamento deixa de segurar vaga por falta de ficha (nil se
  # ele não está nessa situação: já tem ficha, foi finalizado ou não depende
  # de chegada). Mesma regra do effective_end_sql.
  def libera_vaga_em
    return nil if attended_at.present? || vehicle_check.present?
    return nil unless car_wash&.ficha_obrigatoria?
    return nil unless status == "confirmed" || (walk_in? && status == "attended")
    fim_dia = scheduled_at.in_time_zone("America/Sao_Paulo").beginning_of_day + 1.day
    [scheduled_at + OCCUPANCY_TOLERANCE_MIN.minutes, fim_dia].min
  end

  # Quando o serviço começou de verdade, pro tempo do painel: com a ficha
  # obrigatória, é a hora em que a ficha foi feita (o carro só entra depois
  # dela), não o horário marcado. nil = conta do horário marcado.
  def servico_desde
    return nil unless car_wash.ficha_obrigatoria?
    vehicle_check&.recorded_at
  end

  # Avulso ainda sendo feito. Ele nasce "attended" (lançamento direto do
  # dono), mas o painel mostra "em andamento" até o serviço acabar: a duração
  # do serviço contada da ficha obrigatória (ou do registro), e sem ficha
  # obrigatória feita ele nem começou. Os quadros e o "Faturado hoje" seguem
  # o card — atendido é o que terminou.
  def em_andamento?
    return false unless walk_in? && status == "attended"
    return true if ficha_pendente?
    minutos = service&.duration.to_i
    minutos = 30 if minutos <= 0 # mesmo padrão do app
    (servico_desde || scheduled_at) + minutos.minutes > Time.current
  end

  # Botão Ajuda do card: do horário do início até 24h depois, em agendamento
  # que chegou a ser confirmado (o dono pode ter marcado compareceu ou falta).
  def ajuda_disponivel?(agora = Time.current)
    user_id.present? && !walk_in && %w[confirmed attended no_show].include?(status) &&
      scheduled_at.present? && agora >= scheduled_at && agora <= scheduled_at + NaoAtendido::JANELA_AJUDA
  end

  # Last Minute pago no app: "Não fui atendido" vira pedido de devolução (o
  # resto vira chamado no suporte).
  def reembolso_possivel?
    disponivel? && stripe_payment_intent_id.present? && prepayment_amount.to_f.positive?
  end

  def disponivel?
    appointment_type == "disponivel"
  end

  # Ver FALTA_PAGA_SQL.
  def falta_paga?
    status == "no_show" && prepayment_amount.to_f.positive? && stripe_payment_intent_id.present? &&
      !nao_atendido&.contado?
  end

  # Nome da falta paga no Financeiro: a reserva do Last Minute ou o sinal do
  # agendamento comum, sempre dizendo que o cliente faltou.
  def rotulo_falta
    disponivel? ? "Reserva Last Minute · falta" : "Sinal · falta"
  end

  # O que a falta paga deixa pro lava-rápido (0 se não é falta paga).
  def receita_falta
    falta_paga? ? (prepayment_amount.to_f - taxas_total).round(2) : 0.0
  end

  def regular?
    appointment_type == "regular"
  end

  # ── HELPERS DE STATUS ─────────────────────────────────────────────────────
  def pending_acceptance?
    status == "pending_acceptance"
  end

  def awaiting_payment?
    status == "awaiting_payment"
  end

  def awaiting_pix?
    status == "awaiting_pix"
  end

  def pix?
    metodo_pagamento == "pix"
  end

  def confirmed?
    status == "confirmed"
  end

  def attended?
    status == "attended"
  end

  def rejected?
    status == "rejected"
  end

  def cancelled?
    status == "cancelled"
  end

  # Tempo restante para aceite (em segundos), nil se não aplicável
  def seconds_until_expiry
    return nil unless (pending_acceptance? || awaiting_pix?) && acceptance_expires_at.present?
    [(acceptance_expires_at - Time.current).to_i, 0].max
  end

  # Last Minute pendente cujo horário já chegou: não pode mais ser aceito.
  def horario_passou?
    scheduled_at.present? && scheduled_at <= Time.current
  end

  def acceptance_expired?
    acceptance_expires_at.present? && acceptance_expires_at < Time.current
  end

  # O que o cliente do Last Minute vê na espera. O banco não tem status de
  # aceite expirado: os 3 minutos acabando gravam "cancelled", o mesmo da
  # desistência do cliente, e a espera dizia "Você cancelou" pra quem só
  # esperou o lava-rápido. A hora separa os dois: o cliente só consegue
  # cancelar antes do prazo, então cancelado depois dele é tempo esgotado.
  # Pendente com o prazo vencido também é: a limpeza é preguiçosa e pode
  # levar alguns segundos pra gravar.
  def status_para_cliente
    return status unless disponivel? && acceptance_expires_at.present?
    return "expired" if pending_acceptance? && acceptance_expired?
    # Pix aceito e não pago a tempo: não é recusa nem tempo do lava-rápido.
    return "pix_expired" if awaiting_pix? && acceptance_expired?
    return "pix_expired" if cancelled? && pix? && pix_codigo.present? && updated_at >= acceptance_expires_at
    return "expired" if cancelled? && updated_at >= acceptance_expires_at
    status
  end

  # Tentativa de agendamento comum que nunca chegou a existir: o banco recusou
  # o sinal ou o cliente não concluiu a confirmação (3DS). Não aparece na
  # Agenda nem nas notificações (confirmar_sinal! zera acceptance_expires_at;
  # recusar_sinal! mantém).
  def tentativa_sem_efeito?
    regular? && cancelled? && acceptance_expires_at.present? && stripe_payment_intent_id.present?
  end

  # Passou do horário (duração + 15 min, a mesma conta da Agenda) e o dono
  # ainda não disse se o cliente veio. Não conclui sozinho: contaria carimbo
  # e faturamento de quem talvez não tenha ido.
  def horario_encerrado?
    confirmed? && scheduled_at.present? && scheduled_at + ((service&.duration.presence || 30).to_i + 15).minutes < Time.current
  end

  # O que a Agenda do cliente mostra sobre a situação e o dinheiro deste
  # pedido: { rotulo:, texto: }. Texto separado pra cartão e Pix: antes do
  # aceite o Pix não pagou nem reservou nada.
  def situacao_para_cliente
    brl = ->(v) { format("R$ %.2f", v.to_f).tr(".", ",") }
    pago   = prepayment_amount.to_f
    total  = effective_price
    resto  = [total - pago, 0].max
    meio   = pix? ? "Pix" : "cartão"
    pagou  = stripe_payment_intent_id.present? && pago.positive?
    st     = status_para_cliente
    hora   = ->(t) { t&.in_time_zone("America/Sao_Paulo")&.strftime("%H:%M") }
    por_loja = %w[owner attendant agent closure admin].include?(cancelled_by_role.to_s)

    return visita_sem_resposta(pago, brl) if horario_encerrado?

    if regular?
      return { rotulo: "Confirmado", texto: pagou ? "Sinal de #{brl.(pago)} pago no cartão · #{brl.(resto)} no lava-rápido" : "#{brl.(total)} no lava-rápido" } if confirmed?
      return { rotulo: "Concluído", texto: pagou ? "Sinal de #{brl.(pago)} no cartão · #{brl.(resto)} no lava-rápido" : "#{brl.(total)} no lava-rápido" } if attended?
      return { rotulo: "Falta registrada", texto: pagou ? "Sinal de #{brl.(pago)} não volta em caso de falta" : nil } if status == "no_show"
      if cancelled?
        quem = por_loja ? "Cancelado pelo lava-rápido" : "Cancelado"
        texto = pagou ? "Sinal de #{brl.(pago)} estornado ao cartão · o banco leva até 10 dias úteis pra mostrar na fatura" : "Nada foi cobrado"
        return { rotulo: quem, texto: texto }
      end
      return { rotulo: status.humanize, texto: nil }
    end

    # Last Minute
    case st
    when "pending_acceptance"
      { rotulo: "Esperando o lava-rápido", texto: pix? ? "Nada pago ainda · se ele aceitar, você paga #{brl.(pago)} no Pix até #{hora.(acceptance_expires_at)}" :
                                                         "#{brl.(pago)} reservados no cartão até a resposta (às #{hora.(acceptance_expires_at)})" }
    when "awaiting_pix"
      { rotulo: "Aceito · pague o Pix", texto: "Pague #{brl.(pago)} no Pix até #{hora.(acceptance_expires_at)} pra garantir a vaga · #{brl.(resto)} no lava-rápido" }
    when "confirmed"
      { rotulo: "Confirmado", texto: pago.positive? ? "#{brl.(pago)} pagos no #{meio} · #{brl.(resto)} no lava-rápido" : "#{brl.(total)} no lava-rápido" }
    when "attended"
      { rotulo: "Concluído", texto: pago.positive? ? "#{brl.(pago)} pagos no #{meio} · #{brl.(resto)} no lava-rápido" : nil }
    when "no_show"
      { rotulo: "Falta registrada", texto: pago.positive? ? "#{brl.(pago)} pagos no #{meio} não voltam em caso de falta" : nil }
    when "rejected"
      { rotulo: "Recusado", texto: pix? ? "Nada foi pago" : "A reserva de #{brl.(pago)} no cartão foi liberada · some da fatura em alguns dias" }
    when "expired"
      { rotulo: "Tempo esgotado", texto: pix? ? "O lava-rápido não respondeu a tempo · nada foi pago" : "O lava-rápido não respondeu a tempo · a reserva de #{brl.(pago)} no cartão foi liberada" }
    when "pix_expired"
      { rotulo: "Pix não pago", texto: "O Pix venceu antes do pagamento · nada foi cobrado" }
    when "cancelled"
      if acceptance_expires_at.nil? && pagou
        # Já estava confirmado (aceito) e foi cancelado: só a loja cancela.
        { rotulo: "Cancelado pelo lava-rápido", texto: "#{brl.(pago)} devolvidos ao #{meio} · o banco leva até 10 dias úteis pra mostrar" }
      else
        { rotulo: "Você cancelou", texto: pix? || !pagou ? "Nada foi pago" : "A reserva de #{brl.(pago)} no cartão foi liberada · some da fatura em alguns dias" }
      end
    else
      { rotulo: st.to_s.humanize, texto: nil }
    end
  end

  # ── VALORES ───────────────────────────────────────────────────────────────
  def effective_price
    price_override.present? ? price_override.to_f : service.price.to_f
  end

  # O dono mexeu no preço deste atendimento (check-in)? price_override também
  # guarda o preço do Last Minute congelado na reserva — isso não é ajuste
  # manual. Na reserva do Last Minute o sinal foi calculado sobre o preço
  # daquele momento, então dá pra reconstruí-lo sem coluna extra.
  def preco_ajustado?
    return false if price_override.blank?
    # Preço da Hora Off ou da Hora Pico também não é ajuste do dono: compara
    # com o que elas decidiram na reserva (antes do vale, se houve).
    if preco_tipo.present?
      return (price_override.to_f + reward_discount.to_f - preco_dinamico.to_f).abs > 0.05
    end
    # Desconto do vale de fidelidade não é ajuste do dono: o preço antes do
    # vale tem que bater com o de tabela (ou o do Last Minute).
    if reward_discount.to_f.positive?
      base = disponivel? ? service.preco_last_minute : service.price.to_f
      return (price_override.to_f + reward_discount.to_f - base).abs > 0.05
    end
    return true unless disponivel? && prepayment_amount.to_f.positive?

    (price_override.to_f - prepayment_amount.to_f / PREPAYMENT_PCT).abs > 0.05
  end

  # Grava o preço decidido por PrecoDinamico num atendimento ainda não salvo.
  # price_override só quando o preço difere da tabela (é o que o resto da base
  # espera); os campos preco_* só quando a Hora Off ou a Hora Pico decidiram.
  # O vale, se houver, entra depois e abate deste preço.
  def aplicar_preco(resultado)
    self.price_override = resultado.preco != resultado.tabela ? resultado.preco : nil
    if resultado.dinamico?
      self.preco_tabela   = resultado.tabela
      self.preco_dinamico = resultado.preco
      self.preco_tipo     = resultado.tipo
    else
      self.preco_tabela = self.preco_dinamico = self.preco_tipo = nil
    end
  end

  # Calcula e armazena os valores de pré-pagamento e comissão
  def calculate_disponivel_amounts!
    total = effective_price
    self.prepayment_amount = (total * PREPAYMENT_PCT).round(2)
    self.commission_amount = (total * COMMISSION_PCT).round(2)
  end

  # Valor que vai para o dono do que foi pago no app: menos a taxa da Loov e
  # a do pagamento.
  def owner_prepayment_net
    return 0 unless prepayment_amount.present? && commission_amount.present?
    (prepayment_amount.to_f - taxas_total).round(2)
  end

  def estimar_taxa_pagamento
    self.taxa_pagamento = self.class.estimar_taxa_pagamento(prepayment_amount, metodo_pagamento)
  end

  # Taxa da Loov + taxa do pagamento (as duas só no Last Minute).
  def taxas_total
    (commission_amount.to_f + taxa_pagamento.to_f).round(2)
  end

  # Quanto o Stripe cobra por um pagamento desse valor nesse meio.
  def self.estimar_taxa_pagamento(valor, metodo)
    return 0.0 if valor.to_f < PREPAGO_MINIMO
    t = TAXA_STRIPE.fetch(metodo.to_s, TAXA_STRIPE["cartao"])
    (valor.to_f * t[:pct] + t[:fixo]).round(2)
  end

  # Troca a estimativa pelo que o Stripe cobrou de fato (a taxa da cobrança,
  # na moeda da conta). Se o Stripe não responder, a estimativa fica e o erro
  # vai pro log: o número do dono não some, só continua estimado.
  def registrar_taxa_real!(intent = nil)
    return unless disponivel? && stripe_payment_intent_id.present?
    intent = Stripe::PaymentIntent.retrieve(id: stripe_payment_intent_id, expand: ["latest_charge.balance_transaction"]) if intent.nil? || !intent.latest_charge.is_a?(Stripe::Charge)
    bt = intent.latest_charge&.balance_transaction
    unless bt.respond_to?(:fee)
      Rails.logger.warn("[Appointment##{id}] taxa real do Stripe ainda indisponível; fica a estimada")
      return
    end
    update_columns(taxa_pagamento: (bt.fee / 100.0).round(2), taxa_pagamento_real: true, updated_at: Time.current)
  rescue Stripe::StripeError => e
    Rails.logger.error("[Appointment##{id}] taxa real do Stripe falhou: #{e.class}: #{e.message}; fica a estimada")
  end

  # ── DISPLAY ───────────────────────────────────────────────────────────────
  def display_client
    return walk_in_name.presence || "Avulso" if walk_in?
    return "Cliente" unless user

    raw = user.full_name.presence
    # Nome é "limpo" se tem espaço (e.g. "Maria Silva") OU não tem
    # underscore nem dígito (registros legais sem espaço como "Carla").
    return raw if raw && (raw.include?(" ") || (!raw.include?("_") && !raw.match?(/\d/)))

    # Fallback: nome ausente ou parece username de email (ex: seeds legacy
    # com full_name = "premium_mariavalenina4"). Limpa prefixo comum,
    # remove dígitos finais e formata cada palavra capitalizada.
    base = (raw || user.email.to_s.split("@").first.to_s).downcase
    cleaned = base.sub(/\A(premiumm?_|free_|trial_|user_|client_)/, "")
                  .gsub(/\d+\z/, "")
                  .tr("_.", " ")
                  .strip
    return "Cliente" if cleaned.empty?
    cleaned.split.map(&:capitalize).join(" ")
  end

  def reviewable?
    status == "confirmed" && scheduled_at < Time.current && review.nil? && !walk_in?
  end

  # ── FIDELIDADE ────────────────────────────────────────────────────────────

  # Aplica o vale livre do cliente neste lava-rápido (se houver) a um
  # atendimento ainda não salvo, sobre o preço `base`. Devolve o vale (pra
  # reservar depois do save, com #reservar!) ou nil.
  def aplicar_vale_disponivel(base)
    return nil if walk_in? || user.nil?
    vale = LoyaltyReward.disponivel_para(user, car_wash)
    return nil unless vale
    vale.lock!
    vale.aplicar_em(self, base)
    vale
  end

  def sincronizar_fidelidade
    agora = Time.current
    if attended?
      LoyaltyReward.where(appointment_id: id, used_at: nil).update_all(used_at: attended_at || agora, updated_at: agora)
      emitir_vale_se_completou
    elsif status_before_last_save == "attended"
      LoyaltyReward.where(appointment_id: id).update_all(used_at: nil, updated_at: agora)
      # O vale que esta visita tinha dado some, se ainda não foi usado.
      LoyaltyReward.where(earned_appointment_id: id, used_at: nil).delete_all
    end
  rescue => e
    Rails.logger.error("[Appointment##{id}] fidelidade: #{e.class}: #{e.message}")
  end

  def emitir_vale_se_completou
    return if walk_in? || user_id.nil?
    # Visita paga com o vale não conta carimbo, então não completa cartão.
    return if LoyaltyReward.where(appointment_id: id).where.not(used_at: nil).exists?
    programa = car_wash.loyalty_program
    return unless programa&.active? && scheduled_at >= programa.created_at

    visitas = programa.cartao_para(user)[:visits_total]
    return unless visitas.positive? && (visitas % programa.visits_required).zero?

    programa.emitir_vale!(self)
  end

  # ── TRANSIÇÕES DE STATUS (DISPONÍVEL) ────────────────────────────────────

  # Por que o último accept! recusou (pro painel do dono mostrar).
  attr_reader :erro_aceite

  # Dono aceita → captura o pré-pagamento e confirma (cartão) ou gera o Pix.
  #
  # Tudo sob a trava da linha: aceitar, recusar, cancelar e expirar disputam
  # o mesmo pedido, e cada transição confere o status e o prazo DENTRO da
  # trava. Antes o último a gravar vencia: um aceite no mesmo segundo do
  # cancelamento capturava os 35% e deixava o pedido cancelado sem estorno.
  def accept!(stripe_service = nil)
    stripe_service ||= StripeService.new
    @erro_aceite = nil
    aceito = false
    gerou_pix = false
    with_lock do
      if !(pending_acceptance? && disponivel?)
        @erro_aceite = "Este pedido não está mais esperando aceite."
      elsif acceptance_expired?
        @erro_aceite = "O tempo de aceite expirou."
      elsif horario_passou?
        @erro_aceite = "O horário deste pedido já passou."
      elsif pix? && prepayment_amount.to_f >= PREPAGO_MINIMO
        # Pix: o aceite gera o código e a vaga espera o pagamento (PIX_TTL).
        gerou_pix = aceito = gerar_pix_na_trava!(stripe_service)
        @erro_aceite = "Não conseguimos gerar o Pix pro cliente agora. Tente aceitar de novo." unless aceito
      elsif !pix? && prepayment_amount.to_f >= PREPAGO_MINIMO && stripe_payment_intent_id.blank?
        # Cartão sem a reserva dos 35% feita: aceitar confirmaria sem cobrar.
        @erro_aceite = "O pagamento do cliente ainda não foi reservado. Aguarde alguns segundos."
      else
        # Captura antes de gravar: se o Stripe falhar, o pedido continua
        # pendente (o dono tenta de novo) em vez de confirmado sem cobrança.
        stripe_service.capture(stripe_payment_intent_id) if stripe_payment_intent_id.present?
        update!(status: "confirmed", acceptance_expires_at: nil, confirmado_em: Time.current)
        aceito = true
      end
    end
    agendar_expiracao_pix if gerou_pix
    aceito
  rescue => e
    Rails.logger.error("Appointment#accept! failed: #{e.class}: #{e.message}")
    @erro_aceite ||= "Não foi possível aceitar o agendamento."
    false
  end

  # ── PIX ──────────────────────────────────────────────────────────────────
  # Aceito: cria a cobrança Pix (vence em PIX_TTL) e guarda o "copia e cola".
  # Se o Stripe não gerar o código, o pedido continua esperando o aceite e o
  # dono vê o erro.
  def gerar_pix!(stripe_service = StripeService.new)
    ok = with_lock { awaiting_pix? || (pending_acceptance? && gerar_pix_na_trava!(stripe_service)) }
    agendar_expiracao_pix if ok
    ok
  end

  # Chamado com a linha já travada (accept!). A chave de idempotência por
  # agendamento faz dois aceites quase juntos receberem o MESMO código Pix do
  # Stripe, em vez de dois códigos em que pagar um não confirma o pedido.
  def gerar_pix_na_trava!(stripe_service)
    intent = stripe_service.create_pix_intent(
      idempotency_key: "pix-#{id}",
      amount_cents: (prepayment_amount.to_f * 100).round,
      cliente:      user,
      expira_em:    PIX_TTL.to_i,
      metadata:     { appointment_id: id, kind: "last_minute_pix" },
      # Modo de teste: com um e-mail comum o Stripe "paga" sozinho em ~3 min e
      # ignora o vencimento. fill_never nunca paga e vence no prazo, como um
      # Pix real não pago; pagar fica no "Simular pagamento (teste)".
      email_teste:  (StripeService.teste? ? "fill_never@loov.app" : nil)
    )
    qr = intent.next_action&.pix_display_qr_code
    raise "Stripe não devolveu o código Pix (status #{intent.status})" unless qr&.data.present?
    update!(
      status:                   "awaiting_pix",
      stripe_payment_intent_id: intent.id,
      pix_codigo:               qr.data,
      pix_qr_url:               qr.image_url_png,
      acceptance_expires_at:    Time.current + PIX_TTL
    )
    true
  rescue => e
    Rails.logger.error("[Appointment##{id}] gerar_pix! falhou: #{e.class}: #{e.message}")
    false
  end

  def agendar_expiracao_pix
    ExpireDisponivelAcceptanceJob.set(wait: PIX_TTL + 5.seconds).perform_later(id)
  rescue => e
    Rails.logger.warn("[Appointment##{id}] não agendou a expiração do Pix: #{e.message}")
  end

  # Pix caiu: a vaga vira reserva. Idempotente (webhook e polling chamam).
  def confirmar_pix!
    mudou = false
    with_lock do
      if awaiting_pix?
        update!(status: "confirmed", acceptance_expires_at: nil, confirmado_em: Time.current)
        mudou = true
      end
    end
    avisar_dono_pix(:pago) if mudou
    mudou
  end

  # Tempo do Pix acabou. Se o pagamento caiu no último segundo, confirma; se
  # não, cancela a cobrança e devolve a vaga pro Last Minute.
  def expirar_pix!(stripe_service = StripeService.new)
    return false unless awaiting_pix?
    intent = (stripe_service.retrieve(stripe_payment_intent_id) rescue nil) if stripe_payment_intent_id.present?
    return confirmar_pix! if intent&.status == "succeeded"
    begin
      stripe_service.cancel(stripe_payment_intent_id) if stripe_payment_intent_id.present? && intent&.status != "canceled"
    rescue => e
      Rails.logger.warn("[Appointment##{id}] cancelar Pix vencido: #{e.message}")
    end
    mudou = false
    with_lock do
      if awaiting_pix?
        update!(status: "cancelled")
        mudou = true
      end
    end
    avisar_dono_pix(:vencido) if mudou
    mudou
  end

  # Só no modo de teste do Stripe: troca o Pix por um que o próprio Stripe
  # paga em segundos ("succeed_immediately"). A confirmação chega pelo mesmo
  # caminho do Pix real (webhook ou conferir_pix!).
  def simular_pix_pago!(stripe_service = StripeService.new)
    return false unless awaiting_pix? && StripeService.teste?
    stripe_service.cancel(stripe_payment_intent_id) rescue nil
    intent = stripe_service.create_pix_intent(
      amount_cents: (prepayment_amount.to_f * 100).round,
      cliente:      user,
      expira_em:    [seconds_until_expiry.to_i, 60].max,
      metadata:     { appointment_id: id, kind: "last_minute_pix", simulado: true },
      email_teste:  "succeed_immediately@loov.app"
    )
    update_columns(stripe_payment_intent_id: intent.id, updated_at: Time.current)
    Rails.cache.delete("pix:conferido:#{id}")
    true
  rescue => e
    Rails.logger.error("[Appointment##{id}] simular_pix_pago! falhou: #{e.class}: #{e.message}")
    false
  end

  # Rede de segurança do webhook: quem está olhando a tela (cliente ou dono)
  # pergunta ao Stripe, no máximo a cada 5 s por pedido, se o Pix já caiu.
  def conferir_pix!
    return unless awaiting_pix? && stripe_payment_intent_id.present?
    chave = "pix:conferido:#{id}"
    return if Rails.cache.exist?(chave)
    Rails.cache.write(chave, true, expires_in: 5.seconds)
    intent = StripeService.new.retrieve(stripe_payment_intent_id)
    confirmar_pix! if intent.status == "succeeded"
    expirar_pix! if acceptance_expired?
  rescue => e
    Rails.logger.warn("[Appointment##{id}] conferir_pix!: #{e.message}")
  end

  def avisar_dono_pix(como)
    owner = car_wash&.user
    return unless owner
    atendentes = User.where(id: car_wash.attendant_invitations.accepted.select(:attendant_id)).to_a
    horario = scheduled_at.in_time_zone("America/Sao_Paulo").strftime("%H:%M")
    title, body = if como == :pago
      ["Pix pago · #{horario}", "#{display_client} pagou o Pix e está a caminho. A vaga entrou na agenda."]
    elsif como == :desistiu
      ["Cliente desistiu do Pix", "A vaga das #{horario} voltou pro Last Minute. Nenhum carro a caminho."]
    else
      ["Cliente não pagou o Pix", "A vaga das #{horario} voltou pro Last Minute. Nenhum carro a caminho."]
    end
    notifier = ExpoPushNotifier.new
    ([owner] + atendentes).uniq.reject { |u| u == user }.each do |destino|
      notifier.notify_user(destino, title: title, body: body,
        data: { type: "disponivel_pix", appointment_id: id, car_wash_id: car_wash_id, pago: como == :pago })
    end
  rescue => e
    Rails.logger.warn("[Appointment##{id}] aviso do Pix ao dono: #{e.message}")
  end

  # Lava-rápido cancelou um Last Minute (ou um agendamento comum com sinal):
  # o cliente recebe de volta o que pagou
  # (ou a reserva no cartão é desfeita, se ainda não tinha virado cobrança).
  # Quando é o CLIENTE que não vai, não há estorno: a vaga ficou presa pra ele.
  # Devolve :ok, :none (não havia pagamento) ou :failed (estorno manual).
  def estornar_prepagamento!
    return :none unless stripe_payment_intent_id.present?
    StripeService.new.refund(stripe_payment_intent_id)
    :ok
  rescue => e
    Rails.logger.error("[Appointment##{id}] estorno do Last Minute falhou: #{e.class}: #{e.message}")
    abrir_chamado_de_estorno_manual
    :failed
  end

  # Sinal do agendamento comum (cliente com 2 faltas recentes). Diferente do
  # Last Minute, aqui não existe aceite do dono: o horário é confirmado na
  # hora, então o valor é cobrado de uma vez (autoriza e captura). Uma
  # autorização sem captura venceria antes de agendamentos de até 15 dias.
  # Devolve [:ok] | [:action, client_secret] | [:declined, mensagem].
  def cobrar_sinal!
    self.prepayment_amount = (effective_price * PREPAYMENT_PCT).round(2)
    save!(validate: false)
    user.stripe_customer!
    intent = StripeService.new.create_payment_intent(
      amount_cents:      (prepayment_amount.to_f * 100).round,
      customer_id:       user.stripe_customer_id,
      payment_method_id: user.stripe_payment_method_id,
      metadata:          { appointment_id: id, kind: "regular_deposit" },
      idempotency_key:   "sinal-#{id}"
    )
    update_columns(stripe_payment_intent_id: intent.id, updated_at: Time.current)
    case intent.status
    when "requires_capture"
      confirmar_sinal!
    when "requires_action"
      [:action, intent.client_secret]
    else
      recusar_sinal!(intent.id)
    end
  rescue Stripe::CardError
    recusar_sinal!(stripe_payment_intent_id, "O cartão recusou o sinal. Tente outro cartão.")
  rescue Stripe::StripeError => e
    Rails.logger.error("[Appointment##{id}] sinal: #{e.class}: #{e.message}")
    recusar_sinal!(stripe_payment_intent_id, "Não conseguimos falar com o processador do cartão agora. Tente de novo em instantes.")
  end

  # Banco autorizou (direto ou depois do 3DS): cobra e confirma o horário.
  def confirmar_sinal!
    StripeService.new.capture(stripe_payment_intent_id)
    update_columns(status: "confirmed", acceptance_expires_at: nil, updated_at: Time.current)
    [:ok]
  end

  def recusar_sinal!(intent_id, msg = "Não conseguimos cobrar o sinal nesse cartão. Tente outro cartão.")
    StripeService.new.cancel(intent_id) if intent_id.present? rescue nil
    update_columns(status: "cancelled", updated_at: Time.current)
    [:declined, msg]
  end

  # Estorno automático falhou: abre um chamado no nome do cliente, já com a
  # explicação da Loov. Ele vê no Suporte que o caso está com a equipe, e o
  # admin vê na fila de chamados o que precisa estornar à mão.
  def abrir_chamado_de_estorno_manual(tipo = :estorno)
    return unless user
    codigo = "LV-#{id.to_s.rjust(4, '0')}"
    if tipo == :liberacao
      ticket = user.support_tickets.create!(
        category: "financeiro", status: "open", car_wash: car_wash,
        description: "Liberação manual da reserva #{codigo}"
      )
      ticket.messages.create!(
        user: User.find_by(role: "admin") || user, from_admin: true,
        body: "A reserva #{codigo} foi encerrada, mas o Stripe não confirmou a liberação do valor reservado " \
              "no seu cartão. Nada foi cobrado; a equipe Loov confere e te avisa por aqui. Se o valor " \
              "continuar aparecendo como reservado, ele cai sozinho em até 7 dias."
      )
      return
    end
    ticket = user.support_tickets.create!(
      category: "financeiro", status: "open", car_wash: car_wash,
      description: "Estorno manual da reserva #{codigo}"
    )
    ticket.messages.create!(
      user:       User.find_by(role: "admin") || user,
      from_admin: true,
      body:       "#{car_wash&.name || 'O lava-rápido'} cancelou sua reserva #{codigo} e o estorno " \
                  "automático não foi concluído. A equipe Loov vai fazer o estorno manualmente e te avisa por aqui."
    )
  rescue => e
    Rails.logger.error("[Appointment##{id}] não abriu chamado de estorno manual: #{e.message}")
  end

  # Dono rejeita → libera a reserva no cartão (sem cobrança) e rejeita.
  # Condicional sob trava: só recusa o que ainda espera aceite.
  def reject!(stripe_service = nil)
    mudou = transicionar!("rejected") { pending_acceptance? && disponivel? }
    liberar_reserva!(stripe_service) if mudou
    mudou
  end

  # Timeout expirou → cancela sem cobrança. Só se o prazo de fato acabou e o
  # pedido ainda está esperando (aceite do dono ou confirmação do banco): a
  # limpeza nunca derruba uma reserva já aceita ou cobrada.
  def expire!(stripe_service = nil)
    mudou = transicionar!("cancelled") do
      (awaiting_payment? || (pending_acceptance? && disponivel?)) && acceptance_expired?
    end
    liberar_reserva!(stripe_service) if mudou
    mudou
  end

  # Cliente desiste do Last Minute antes do aceite (ou do Pix aceito e não
  # pago). Devolve true se cancelou.
  def desistir!(stripe_service = nil)
    estava_no_pix = false
    mudou = transicionar!("cancelled") do
      estava_no_pix = awaiting_pix?
      %w[pending_acceptance awaiting_payment awaiting_pix].include?(status)
    end
    return false unless mudou
    liberar_reserva!(stripe_service)
    avisar_dono_pix(:desistiu) if estava_no_pix
    true
  end

  # Até quando o cliente pode desistir do Last Minute aceito (nil = não pode).
  def arrependimento_ate
    return nil unless disponivel? && status == "confirmed" && confirmado_em.present?
    limite = confirmado_em + ARREPENDIMENTO_LM
    limite > Time.current && scheduled_at > Time.current ? limite : nil
  end

  # Cliente desiste do Last Minute já aceito, dentro dos 2 minutos: cancela,
  # devolve o sinal inteiro e avisa o dono. Devolve :ok, :failed (estorno vai
  # pra chamado manual) ou nil (fora do prazo / mudou de situação).
  def desistir_apos_aceite!(por:)
    mudou = transicionar!("cancelled") do
      disponivel? && status == "confirmed" && confirmado_em.present? &&
        Time.current <= confirmado_em + ARREPENDIMENTO_LM && scheduled_at > Time.current
    end
    return nil unless mudou
    update_columns(cancelled_by_role: "client", cancelled_by_id: por.id,
                   cancellation_reason: "Desistiu no prazo de 2 minutos após o aceite")
    estorno = estornar_prepagamento!
    avisar_dono_cancelamento_do_cliente(estorno)
    estorno
  end

  # Push pro dono e a equipe quando o CLIENTE cancela um horário que já era
  # da agenda (comum, ou Last Minute no prazo de arrependimento). Antes o
  # agendamento só sumia da agenda do dono, sem aviso (QA P1.1).
  def avisar_dono_cancelamento_do_cliente(estorno = :none)
    owner = car_wash&.user
    return unless owner
    horario = scheduled_at.in_time_zone("America/Sao_Paulo").strftime("%H:%M de %d/%m")
    dinheiro = if estorno == :none || prepayment_amount.to_f <= 0
      "Nada a estornar."
    else
      "O sinal de #{format('R$ %.2f', prepayment_amount.to_f).tr('.', ',')} volta pro cliente."
    end
    title = disponivel? ? "Cliente desistiu do Last Minute" : "Cliente cancelou um horário"
    body  = "#{display_client} cancelou o horário das #{horario}. A vaga voltou a ficar livre. #{dinheiro}"
    atendentes = User.where(id: car_wash.attendant_invitations.accepted.select(:attendant_id)).to_a
    notifier = ExpoPushNotifier.new
    ([owner] + atendentes).uniq.each do |destino|
      notifier.notify_user(destino, title: title, body: body,
        data: { type: "cliente_cancelou", appointment_id: id, car_wash_id: car_wash_id })
    end
  rescue => e
    Rails.logger.warn("[Appointment##{id}] aviso de cancelamento ao dono: #{e.message}")
  end

  # Falta só depois de 15 min da hora marcada (regra de 18/12).
  TOLERANCIA_FALTA = 15.minutes
  def falta_liberada_em
    scheduled_at + TOLERANCIA_FALTA
  end

  # Desfaz "compareceu"/"falta" (engano do lavador). Volta a confirmado só se
  # o carro couber de novo na capacidade: enquanto estava marcado como falta a
  # vaga pode ter sido vendida a outro. Devolve false se não couber.
  def reverter_status!(motivo:, por:)
    ok = false
    self.class.transaction do
      lock!
      raise ActiveRecord::Rollback unless %w[attended no_show].include?(status)
      update_columns(status: "confirmed", attended_at: nil, correcao_motivo: motivo,
                     correcao_em: Time.current, correcao_por_id: por&.id, updated_at: Time.current)
      # Com ele de volta, o pico na janela que ele ainda ocupa não pode passar
      # da capacidade. Se a janela já passou, ele não ocupa nada e cabe.
      inicio = [scheduled_at, Time.current].max
      fim    = inicio + (service&.duration.to_i.positive? ? service.duration.to_i : 30).minutes
      pico   = self.class.peak_concurrency_during(car_wash: car_wash, start_at: inicio, end_at: fim)
      raise ActiveRecord::Rollback if pico > car_wash.capacity_for(inicio)
      ok = true
    end
    reload unless ok
    ok
  end

  # Muda o status só se a condição (avaliada com a linha travada e recarregada)
  # ainda vale. Devolve true se mudou.
  def transicionar!(novo_status)
    mudou = false
    with_lock do
      if yield
        update_columns(status: novo_status, updated_at: Time.current)
        mudou = true
      end
    end
    mudou
  rescue => e
    Rails.logger.error("[Appointment##{id}] transição para #{novo_status} falhou: #{e.class}: #{e.message}")
    false
  end

  # Desfaz a reserva no Stripe (pré-autorização do cartão ou Pix não pago).
  # Se o Stripe falhar, a falha não some no log: abre um chamado que o
  # cliente vê no Suporte e o admin vê na fila, com o caso pra resolver.
  def liberar_reserva!(stripe_service = nil)
    return :none if stripe_payment_intent_id.blank?
    (stripe_service || StripeService.new).cancel(stripe_payment_intent_id)
    :ok
  rescue Stripe::InvalidRequestError => e
    # Já cancelado/capturado do lado do Stripe: confere antes de chamar de falha.
    intent = (StripeService.new.retrieve(stripe_payment_intent_id) rescue nil)
    return :ok if intent&.status == "canceled"
    Rails.logger.error("[Appointment##{id}] liberar reserva: #{e.message}")
    abrir_chamado_de_estorno_manual(:liberacao)
    :failed
  rescue => e
    Rails.logger.error("[Appointment##{id}] liberar reserva: #{e.class}: #{e.message}")
    abrir_chamado_de_estorno_manual(:liberacao)
    :failed
  end

  # ── VALIDAÇÕES PRIVADAS ───────────────────────────────────────────────────
  private

  def visita_sem_resposta(pago, brl)
    depois = car_wash&.loyalty_program&.active? ? "O carimbo e a avaliação aparecem" : "A avaliação aparece"
    sinal  = stripe_payment_intent_id.present? && pago.positive? ? "#{brl.(pago)} pagos no app · " : ""
    { rotulo: "Horário encerrado", texto: "#{sinal}Esperando o lava-rápido confirmar sua visita. #{depois} depois disso." }
  end

  def within_operating_hours
    return unless scheduled_at && car_wash
    day_of_week    = scheduled_at.wday
    operating_hour = car_wash.operating_hours.find_by(day_of_week: day_of_week)

    unless operating_hour
      errors.add(:scheduled_at, "fora do intervalo de funcionamento: nenhum horário definido para este dia")
      return
    end

    opens_at          = Time.parse(operating_hour.opens_at.to_s).seconds_since_midnight
    closes_at         = Time.parse(operating_hour.closes_at.to_s).seconds_since_midnight
    scheduled_seconds = scheduled_at.to_time.seconds_since_midnight

    # Considera a duração do serviço: o fim do atendimento também precisa caber
    # dentro do horário de funcionamento. Ex: fecha 17:00, serviço de 60 min;
    # 16:30 seria rejeitado porque termina 17:30.
    duration_seconds = service&.duration.to_i * 60
    end_seconds      = scheduled_seconds + duration_seconds

    unless scheduled_seconds >= opens_at && end_seconds <= closes_at
      errors.add(:scheduled_at, "fora do intervalo de funcionamento")
    end
  end

  # Rede de segurança final — qualquer caminho que salva um Appointment sem
  # ter checado capacidade explicitamente cai aqui. Conta quantos outros
  # agendamentos ocupam a mesma janela (mesma regra do `available_times`)
  # e falha se já está no limite da capacidade do lava-rápido.
  #
  # Para pular essa checagem (walk-in com override do dono, seed, etc.):
  #   appointment.skip_capacity_check = true
  def fits_in_capacity
    return unless car_wash && service && scheduled_at

    cap = car_wash.capacity_for(scheduled_at)
    duration_min = service.duration.to_i
    return if duration_min <= 0

    end_at = scheduled_at + duration_min.minutes
    peak = self.class.peak_concurrency_during(
      car_wash:   car_wash,
      start_at:   scheduled_at,
      end_at:     end_at,
      exclude_id: persisted? ? id : nil
    )

    if peak + 1 > cap
      errors.add(:scheduled_at, "horário sem capacidade disponível (#{peak + 1}/#{cap} simultâneos durante a janela)")
    end
  end

  # Pico de concorrência durante [start_at, end_at) entre agendamentos que
  # ocupam capacidade no car_wash. Sweep de eventos (+1 entrada, -1 saída):
  # contar overlap direto somaria atendimentos sequenciais que terminam e
  # começam back-to-back, super-estimando o uso real da pista.
  #
  # Fim efetivo de cada agendamento, na ordem:
  # - Finalizado (attended_at): libera dali, mesmo antes da duração.
  # - Ficha feita: o serviço começou nela, então vai até ficha + duração.
  # - Ainda não começou (confirmado sem ficha, ou avulso esperando a ficha
  #   obrigatória): segura a vaga "de agora até agora + duração" — o carro
  #   atrasado ainda vai ocupar a pista quando entrar. Antes a vaga de um
  #   13:30 de 5 min ficava livre às 13:35 mesmo sem o carro ter entrado, e o
  #   Last Minute podia vender o mesmo espaço.
  # - Tolerância de 30 min depois da hora marcada. Passou disso sem ficha, o
  #   cliente não veio: a vaga solta NA HORA (antes ela ainda ficava presa por
  #   mais uma duração inteira — um 10:00 de 60 min segurava até 11:30). Se ele
  #   chegar depois, a ficha volta a ocupar o pátio pela duração. O painel
  #   mostra "vaga liberada" no card, sem pedir nada ao lavador. Só com a
  #   ficha obrigatória: é ela que diz que o carro não entrou. Sem ela, o
  #   agendamento segura pelo menos a hora marcada + duração.
  # - Virou pendência de dia anterior (passou a meia-noite de Brasília do dia
  #   marcado): solta também. Um 23:30 sem resposta travava o Last Minute da
  #   madrugada.
  # libera_vaga_em é a mesma regra em Ruby, pro card.
  OCCUPANCY_TOLERANCE_MIN = 30

  def self.effective_end_sql(agora = Time.current)
    dur   = "(services.duration * interval '1 minute')"
    ficha = "(SELECT MAX(vc.recorded_at) FROM vehicle_checks vc WHERE vc.appointment_id = appointments.id)"
    obrig = "(SELECT cw.vehicle_check_enabled AND NOT cw.vehicle_check_skippable " \
            "FROM car_washes cw WHERE cw.id = appointments.car_wash_id)"
    now   = "CAST(#{connection.quote(agora.utc.strftime('%Y-%m-%d %H:%M:%S'))} AS timestamp)"
    # Meia-noite seguinte ao dia marcado, em Brasília, de volta em UTC (a coluna é UTC sem fuso).
    fim_dia = "((date_trunc('day', (appointments.scheduled_at AT TIME ZONE 'UTC') AT TIME ZONE 'America/Sao_Paulo') " \
              "+ interval '1 day') AT TIME ZONE 'America/Sao_Paulo') AT TIME ZONE 'UTC'"
    tol   = "appointments.scheduled_at + interval '#{OCCUPANCY_TOLERANCE_MIN} minutes'"
    # Fim de quem ainda não começou. Solto = fim <= agora.
    rola  = "(CASE WHEN #{now} >= #{fim_dia} THEN LEAST(#{tol}, #{fim_dia}) " \
              "WHEN #{now} < #{tol} THEN GREATEST(appointments.scheduled_at + #{dur}, #{now} + #{dur}) " \
              "ELSE #{tol} END)"
    # Sem ficha obrigatória, "sem ficha" não quer dizer "não chegou": o carro
    # pode estar sendo lavado. Ali segura pelo menos a hora marcada + duração.
    nao_comecou = "(CASE WHEN COALESCE(#{obrig}, false) THEN #{rola} " \
                  "ELSE GREATEST(appointments.scheduled_at + #{dur}, #{rola}) END)"
    "COALESCE(appointments.attended_at, CASE " \
      "WHEN #{ficha} IS NOT NULL THEN GREATEST(appointments.scheduled_at + #{dur}, #{ficha} + #{dur}) " \
      "WHEN appointments.status = 'confirmed' OR (appointments.walk_in AND COALESCE(#{obrig}, false)) THEN #{nao_comecou} " \
      "ELSE appointments.scheduled_at + #{dur} END)"
  end

  # Ocupação de várias lojas carregada numa consulta só, pra listagens (o
  # Last Minute olha 20+ lojas por carregamento). Dentro do bloco,
  # peak_concurrency_during usa estes intervalos em memória em vez de ir ao
  # banco uma vez por loja — com o banco no Neon, cada ida custava ~15 ms e a
  # lista inteira passava de 1,5 s. Fora do bloco, nada muda.
  def self.with_preloaded_occupancy(car_wash_ids, from:, to:)
    rows = occupying_capacity
      .joins(:service)
      .where(car_wash_id: car_wash_ids)
      .where("appointments.scheduled_at < ? AND #{effective_end_sql} > ?", to, from)
      .pluck(:car_wash_id, Arel.sql("appointments.scheduled_at"), Arel.sql(effective_end_sql))
    by_cw = Hash.new { |h, k| h[k] = [] }
    rows.each { |cw_id, s, e| by_cw[cw_id] << [s, e] }

    previous = Thread.current[:loov_preloaded_occupancy]
    Thread.current[:loov_preloaded_occupancy] = { ids: car_wash_ids.to_set, from: from, to: to, ranges: by_cw }
    yield
  ensure
    Thread.current[:loov_preloaded_occupancy] = previous
  end

  def self.peak_concurrency_during(car_wash:, start_at:, end_at:, exclude_id: nil)
    pre = Thread.current[:loov_preloaded_occupancy]
    ranges =
      if pre && exclude_id.nil? && pre[:ids].include?(car_wash.id) && start_at >= pre[:from] && end_at <= pre[:to]
        # Mesmo filtro da consulta abaixo, aplicado aos intervalos já carregados.
        pre[:ranges][car_wash.id].select { |s, e| s < end_at && e > start_at }
      else
        scope = occupying_capacity
          .joins(:service)
          .where(car_wash_id: car_wash.id)
          .where(
            "appointments.scheduled_at < ? AND #{effective_end_sql} > ?",
            end_at, start_at
          )
        scope = scope.where.not(id: exclude_id) if exclude_id
        scope.pluck(
          Arel.sql("appointments.scheduled_at"),
          Arel.sql(effective_end_sql)
        )
      end
    return 0 if ranges.empty?

    events = ranges.flat_map { |s, e|
      cs = [s, start_at].max
      ce = [e, end_at].min
      [[cs, +1], [ce, -1]]
    }.sort_by { |t, d| [t, d] } # -1 antes de +1 no mesmo instante (back-to-back não acumula)

    peak = 0
    current = 0
    events.each do |_t, d|
      current += d
      peak = current if current > peak
    end
    peak
  end

  # O Last Minute vende lavagem — de qualquer duração. O corte aqui era por
  # tempo (≤ 60 min), o que recusava a "Lavagem Completa" mesmo quando ela
  # cabia folgada antes do fechamento, e ao mesmo tempo deixava passar
  # polimento e higienização curtos, que não são o produto.
  #
  # Caber no horário não é problema desta validação: within_operating_hours já
  # exige que o atendimento TERMINE dentro do expediente, e a listagem só
  # oferece slot em que o serviço cabe.
  def service_allows_disponivel
    return unless service.present?
    return if service.last_minute?

    errors.add(:service, "não disponível no Last Minute — só serviços de lavagem. Use o agendamento normal.")
  end

  # Bloqueia agendamentos em dias que o owner marcou como fechado (ex: férias,
  # manutenção). Roda em todos os paths de criação (regular, disponível, API)
  # porque é validação de model — controllers não precisam duplicar.
  #
  # Fail-open: se a tabela car_wash_closures não existir (migration pendente
  # no ambiente) ou outra falha de schema, permite o agendamento e loga. Não
  # queremos derrubar o fluxo de reserva por causa de uma validação opcional.
  def not_during_closure
    return unless scheduled_at && car_wash
    return unless closures_table_present?

    closing = car_wash.car_wash_closures.where(
      "start_date <= ? AND end_date >= ?",
      scheduled_at.to_date,
      scheduled_at.to_date
    ).first
    if closing
      reason = closing.reason.presence || "fechamento programado"
      errors.add(:scheduled_at, "lava-rápido fechado neste dia: #{reason}")
    end
  rescue => e
    Rails.logger.warn("not_during_closure skipped: #{e.class}: #{e.message}")
  end

  def closures_table_present?
    # Memoizado no process — só consulta information_schema uma vez.
    self.class.closures_table_present?
  end

  def self.closures_table_present?
    @closures_table_present ||= ActiveRecord::Base.connection.data_source_exists?("car_wash_closures")
  rescue
    false
  end
end
