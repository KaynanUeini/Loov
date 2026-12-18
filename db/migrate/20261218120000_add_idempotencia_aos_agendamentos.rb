# Idempotência da criação de agendamento (comum e Last Minute) e registro dos
# eventos do Stripe já processados.
#
# Só acrescenta: coluna nova (nula em todos os registros antigos) e tabela
# nova. Nenhum dado existente é alterado ou apagado, e o índice único é
# parcial (só onde a chave existe), então os agendamentos antigos, sem chave,
# não podem colidir.
class AddIdempotenciaAosAgendamentos < ActiveRecord::Migration[7.1]
  def change
    add_column :appointments, :idempotency_key, :string
    add_index :appointments, [:user_id, :idempotency_key], unique: true,
              where: "idempotency_key IS NOT NULL", name: "index_appointments_on_user_and_idempotency_key"

    create_table :stripe_eventos do |t|
      t.string :event_id, null: false
      t.string :tipo
      t.string :payment_intent_id
      t.timestamps
    end
    add_index :stripe_eventos, :event_id, unique: true
  end
end
