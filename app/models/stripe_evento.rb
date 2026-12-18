# Evento do Stripe já processado pelo webhook. O Stripe reenvia eventos (rede,
# timeout, retry manual no painel); o mesmo event_id só é tratado uma vez.
class StripeEvento < ApplicationRecord
  validates :event_id, presence: true

  # true se este processo ficou com o evento; false se ele já foi registrado.
  def self.registrar!(event)
    obj = event.data&.object
    create!(event_id: event.id, tipo: event.type, payment_intent_id: obj.respond_to?(:id) ? obj.id : nil)
    true
  rescue ActiveRecord::RecordNotUnique
    false
  end
end
