# Lava-rápido ativo ou desativado pelo admin (Admin::CarWashesController
# ativa e desativa; o painel admin e o Assistente CEO contam os ativos).
#
# A coluna estava no schema.rb, com índice, mas nenhuma migração a criava:
# quem montou o banco pelo schema tinha a coluna, a produção não, e o painel
# admin quebrava com "column car_washes.active does not exist". Idempotente:
# não faz nada onde a coluna já existe.
class AddActiveToCarWashes < ActiveRecord::Migration[7.1]
  def up
    unless column_exists?(:car_washes, :active)
      # Todos começam ativos: hoje nenhum lava-rápido está desativado.
      add_column :car_washes, :active, :boolean, default: true, null: false
    end
    add_index :car_washes, :active unless index_exists?(:car_washes, :active)
  end

  def down
    remove_index :car_washes, :active if index_exists?(:car_washes, :active)
    remove_column :car_washes, :active if column_exists?(:car_washes, :active)
  end
end
