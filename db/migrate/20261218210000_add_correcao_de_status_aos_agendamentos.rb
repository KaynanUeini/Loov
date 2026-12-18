# Desfazer "compareceu"/"falta" passa a exigir motivo (regra de 18/12). Guarda
# a última correção no próprio agendamento, pra suporte e admin verem quem
# desfez, quando e por quê.
class AddCorrecaoDeStatusAosAgendamentos < ActiveRecord::Migration[7.1]
  def change
    add_column :appointments, :correcao_motivo, :string
    add_column :appointments, :correcao_em, :datetime
    add_column :appointments, :correcao_por_id, :bigint
  end
end
