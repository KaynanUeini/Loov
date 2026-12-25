# Apaga a avaliação que uma varredura automática do site deixou no Italy Wash
# ("Avaliação de teste da varredura."). As quatro condições juntas garantem que
# só ela sai; em outro banco, onde ela não existe, não faz nada.
class RemoveAvaliacaoDeTeste < ActiveRecord::Migration[7.1]
  def up
    execute <<~SQL
      DELETE FROM reviews
      WHERE id = 469 AND car_wash_id = 81 AND rating = 4
        AND comment = 'Avaliação de teste da varredura.'
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
