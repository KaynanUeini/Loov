# Taxa do pagamento (Stripe) de cada reserva do Last Minute. Quem paga é o
# lava-rápido: sai da parte paga no app, junto com a taxa da Loov.
# Nasce estimada pela tabela do Stripe (cartão ou Pix) e é trocada pelo valor
# que o Stripe cobrou de fato quando o pagamento cai (taxa_pagamento_real).
class AddTaxaPagamentoToAppointments < ActiveRecord::Migration[7.1]
  def up
    add_column :appointments, :taxa_pagamento, :decimal, precision: 10, scale: 2
    add_column :appointments, :taxa_pagamento_real, :boolean, default: false, null: false

    # Reservas que já existem: estimativa pela mesma tabela do modelo.
    execute <<~SQL
      UPDATE appointments
         SET taxa_pagamento = ROUND(CASE WHEN metodo_pagamento = 'pix'
                                         THEN prepayment_amount * 0.0119
                                         ELSE prepayment_amount * 0.0399 + 0.39 END, 2)
       WHERE appointment_type = 'disponivel'
         AND prepayment_amount >= 0.50
    SQL
  end

  def down
    remove_column :appointments, :taxa_pagamento_real
    remove_column :appointments, :taxa_pagamento
  end
end
