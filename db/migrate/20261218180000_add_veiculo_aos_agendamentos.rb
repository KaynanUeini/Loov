# Carro do agendamento. Vazio = o carro do perfil do cliente (como sempre foi).
# Preenchido quando o cliente usa "Agendar outro carro" no mesmo horário: é o
# que diferencia duas reservas legítimas do mesmo cliente de uma duplicada.
# Só acrescenta colunas; nenhum agendamento existente é alterado.
class AddVeiculoAosAgendamentos < ActiveRecord::Migration[7.1]
  def change
    add_column :appointments, :vehicle_plate, :string
    add_column :appointments, :vehicle_model, :string
  end
end
