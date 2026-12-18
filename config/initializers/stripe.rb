Stripe.api_key = ENV["STRIPE_SECRET_KEY"]

# Modo do Stripe no log de cada boot (teste/producao/sem_chave), sem expor a
# chave. "Simular pagamento" e o Pix de teste só existem com chave de teste
# (StripeService.teste?): com chave sk_live nada disso aparece.
Rails.application.config.after_initialize do
  modo = ENV["STRIPE_SECRET_KEY"].to_s.start_with?("sk_test", "rk_test") ? "teste" : (ENV["STRIPE_SECRET_KEY"].present? ? "producao" : "sem_chave")
  Rails.logger.info("[Stripe] modo=#{modo}")
end
