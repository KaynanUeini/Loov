# Pix no Last Minute: o cliente escolhe Pix, o lava-rápido aceita e só então
# sai o código Pix (Pix não reserva valor como o cartão). metodo_pagamento diz
# como os 35% são pagos; pix_codigo e pix_qr_url guardam o "copia e cola" e a
# imagem do QR que o Stripe devolve, pra não perguntar a ele a cada polling.
class AddPixToAppointments < ActiveRecord::Migration[7.1]
  def change
    add_column :appointments, :metodo_pagamento, :string, null: false, default: "cartao"
    add_column :appointments, :pix_codigo, :text
    add_column :appointments, :pix_qr_url, :string
  end
end
