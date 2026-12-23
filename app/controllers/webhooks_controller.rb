class WebhooksController < ApplicationController
  # Stripe envia webhooks sem CSRF token — necessário pular a verificação
  skip_before_action :verify_authenticity_token

  # POST /webhooks/stripe
  def stripe
    payload    = request.body.read
    sig_header = request.env["HTTP_STRIPE_SIGNATURE"]
    endpoint_secret = ENV["STRIPE_WEBHOOK_SECRET"]

    begin
      event = Stripe::Webhook.construct_event(payload, sig_header, endpoint_secret)
    rescue JSON::ParserError => e
      Rails.logger.error("Stripe webhook JSON error: #{e.message}")
      render json: { error: "Invalid payload" }, status: :bad_request
      return
    rescue Stripe::SignatureVerificationError => e
      Rails.logger.error("Stripe webhook signature error: #{e.message}")
      render json: { error: "Invalid signature" }, status: :bad_request
      return
    end

    # Evento de outro modo (teste x produção) não mexe em nada: uma chave de
    # teste nunca confirma reserva real, e vice-versa.
    if event.respond_to?(:livemode) && event.livemode == StripeService.teste?
      Rails.logger.error("Stripe webhook: evento #{event.id} livemode=#{event.livemode} com chave em modo #{StripeService.modo}; ignorado")
      render json: { received: true, ignored: "modo" }
      return
    end

    # Reenvio do mesmo evento: já tratado, responde 200 pro Stripe parar.
    unless StripeEvento.registrar!(event)
      Rails.logger.info("Stripe webhook: evento #{event.id} repetido; ignorado")
      render json: { received: true, duplicate: true }
      return
    end

    case event.type

    # PaymentIntent autorizado com sucesso pelo cliente
    # (cliente pagou no checkout, aguardando aceite do dono)
    when "payment_intent.amount_capturable_updated"
      handle_intent_authorized(event.data.object)

    # PaymentIntent capturado (dono aceitou)
    when "payment_intent.succeeded"
      handle_intent_captured(event.data.object)

    # PaymentIntent cancelado (dono recusou ou timeout)
    when "payment_intent.canceled"
      handle_intent_cancelled(event.data.object)

    # Pix vencido sem pagamento
    when "payment_intent.payment_failed"
      handle_intent_failed(event.data.object)

    else
      Rails.logger.info("Stripe webhook: evento não tratado #{event.type}")
    end

    render json: { received: true }
  rescue => e
    # Falhou no meio: tira o registro pra o reenvio do Stripe tratar de novo.
    StripeEvento.where(event_id: event.id).delete_all if defined?(event) && event
    Rails.logger.error("Stripe webhook: erro ao tratar #{event&.id}: #{e.class}: #{e.message}")
    render json: { error: "erro interno" }, status: :internal_server_error
  end

  private

  def handle_intent_authorized(intent)
    appointment = Appointment.find_by(stripe_payment_intent_id: intent.id)
    return unless appointment

    Rails.logger.info("Stripe: PaymentIntent #{intent.id} autorizado para appointment ##{appointment.id}")
    # O status do agendamento já é pending_acceptance — nada a fazer aqui
    # O aceite acontece via painel do dono
  end

  def handle_intent_captured(intent)
    appointment = Appointment.find_by(stripe_payment_intent_id: intent.id)
    return unless appointment

    Rails.logger.info("Stripe: PaymentIntent #{intent.id} pago — appointment ##{appointment.id} (#{appointment.status})")
    # Cartão capturado ou Pix pago: a taxa estimada vira a que o Stripe cobrou.
    appointment.registrar_taxa_real!
    return unless appointment.pix?
    unless valor_confere?(intent, appointment)
      Rails.logger.error("Stripe: Pix #{intent.id} com valor/moeda diferente do pedido ##{appointment.id} " \
                         "(#{intent.amount} #{intent.currency}); não confirmado — conferir à mão")
      return
    end
    if appointment.awaiting_pix?
      # Pix caiu dentro do prazo: a vaga vira reserva.
      appointment.confirmar_pix!
    elsif appointment.cancelled?
      # Caiu depois que a vaga foi liberada (ou o cliente desistiu): devolve.
      Rails.logger.warn("Stripe: Pix #{intent.id} pago com o pedido ##{appointment.id} cancelado — estornando")
      appointment.estornar_prepagamento!
    end
  end

  def handle_intent_failed(intent)
    appointment = Appointment.find_by(stripe_payment_intent_id: intent.id)
    return unless appointment&.awaiting_pix?
    Rails.logger.info("Stripe: Pix #{intent.id} falhou/venceu — appointment ##{appointment.id}")
    appointment.expirar_pix!
  end

  def handle_intent_cancelled(intent)
    appointment = Appointment.find_by(stripe_payment_intent_id: intent.id)
    return unless appointment

    Rails.logger.info("Stripe: PaymentIntent #{intent.id} cancelado — appointment ##{appointment.id}")

    # Pix cancelado do lado do Stripe: devolve a vaga como Pix vencido.
    return appointment.expirar_pix! if appointment.awaiting_pix?

    # Reserva derrubada do lado do Stripe com o pedido ainda esperando: o
    # pedido cai junto (condicional, sob trava — não mexe em aceito).
    appointment.transicionar!("cancelled") { appointment.pending_acceptance? || appointment.awaiting_payment? }
  end

  # O valor pago é o sinal do pedido, em reais.
  def valor_confere?(intent, appointment)
    esperado = (appointment.prepayment_amount.to_f * 100).round
    intent.amount.to_i == esperado && intent.currency.to_s.downcase == "brl"
  end
end
