class StripeService
  # Toda operação que move dinheiro vai com chave de idempotência: um retry
  # (rede caiu, duplo clique, webhook repetido) devolve o resultado da
  # primeira chamada em vez de capturar, estornar ou cobrar de novo. As
  # chaves derivam do PaymentIntent ou do agendamento, então duas chamadas da
  # mesma operação sempre usam a mesma chave.
  def capture(payment_intent_id)
    Stripe::PaymentIntent.capture(payment_intent_id, {}, { idempotency_key: "captura-#{payment_intent_id}" })
  end

  # Devolve o pagamento. Se o valor ainda está só reservado (pré-autorização
  # sem captura), não existe cobrança pra estornar: cancela a autorização.
  def refund(payment_intent_id, reason: "requested_by_customer")
    intent = Stripe::PaymentIntent.retrieve(payment_intent_id)

    if intent.status == "requires_capture"
      cancel(payment_intent_id)
    elsif intent.status == "canceled"
      intent # nada a devolver: a reserva já caiu
    elsif intent.latest_charge.present?
      Stripe::Refund.create(
        { charge: intent.latest_charge, reason: reason },
        { idempotency_key: "estorno-#{payment_intent_id}" }
      )
    else
      Stripe::PaymentIntent.cancel(payment_intent_id)
    end
  end

  # Libera uma pré-autorização (o valor some da fatura do cliente sem virar
  # cobrança). reject!/expire! já chamavam este método, que não existia —
  # o NoMethodError era engolido pelo rescue e a recusa falhava calada.
  def cancel(payment_intent_id)
    Stripe::PaymentIntent.cancel(payment_intent_id, {}, { idempotency_key: "libera-#{payment_intent_id}" })
  end

  # Pré-autoriza (capture_method manual): o valor fica reservado no cartão e
  # só vira cobrança no capture. payment_method_types fixo em cartão porque
  # o confirm imediato com métodos automáticos exigiria return_url.
  def create_payment_intent(amount_cents:, currency: "brl", customer_id:, payment_method_id:, metadata: {}, idempotency_key: nil)
    opcoes = idempotency_key ? { idempotency_key: idempotency_key } : {}
    Stripe::PaymentIntent.create({
      amount:               amount_cents,
      currency:             currency,
      customer:             customer_id,
      payment_method:       payment_method_id,
      payment_method_types: ["card"],
      capture_method:       "manual",
      confirm:              true,
      # Se o banco pedir 3DS, a próxima ação fica no formato que o Stripe.js
      # resolve no navegador (stripe.handleNextAction), sem return_url.
      use_stripe_sdk:       true,
      metadata:             metadata
    }, opcoes)
  end

  # Cobrança Pix do Last Minute, criada no aceite do dono. Pix não tem
  # captura manual: o valor sai quando o cliente paga. Vence em `expira_em`
  # segundos (mínimo do Stripe: 60). O "copia e cola" e o QR voltam em
  # next_action.pix_display_qr_code. Nome, e-mail e CPF (quando o cliente tem)
  # vão nos dados de cobrança, que o Pix pede.
  # email_teste: no modo de teste do Stripe, o e-mail de cobrança escolhe o
  # cenário (ex.: "succeed_immediately@…" paga em segundos).
  def create_pix_intent(amount_cents:, cliente:, expira_em:, metadata: {}, email_teste: nil, idempotency_key: nil)
    cliente.stripe_customer!
    dados = { name: cliente.full_name.presence || cliente.email, email: email_teste || cliente.email }
    cpf = cliente.cpf.to_s.gsub(/\D/, "")
    dados[:tax_id] = cpf if cpf.length == 11
    opcoes = idempotency_key ? { idempotency_key: idempotency_key } : {}
    Stripe::PaymentIntent.create({
      amount:                 amount_cents,
      currency:               "brl",
      customer:               cliente.stripe_customer_id,
      payment_method_types:   ["pix"],
      payment_method_data:    { type: "pix", billing_details: dados },
      payment_method_options: { pix: { expires_after_seconds: [expira_em.to_i, 60].max } },
      confirm:                true,
      metadata:               metadata
    }, opcoes)
  end

  # Chave de teste do Stripe: nada é cobrado de verdade.
  def self.teste?
    Stripe.api_key.to_s.start_with?("sk_test")
  end

  # Modo do Stripe em uma palavra, pra log e admin (nunca expõe a chave).
  def self.modo
    chave = Stripe.api_key.to_s
    return "sem_chave" if chave.blank?
    chave.start_with?("sk_test", "rk_test") ? "teste" : "producao"
  end

  def retrieve(payment_intent_id)
    Stripe::PaymentIntent.retrieve(payment_intent_id)
  end
end
