# Quando o agendamento virou confirmado (aceite no cartão ou Pix pago). Conta
# o prazo de arrependimento do Last Minute: o cliente cancela com estorno
# integral até 2 minutos depois disso. Só acrescenta a coluna; os
# agendamentos antigos ficam com ela vazia (fora do prazo).
class AddConfirmadoEmAosAgendamentos < ActiveRecord::Migration[7.1]
  def change
    add_column :appointments, :confirmado_em, :datetime
  end
end
