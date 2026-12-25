# Outros carros do cliente. O principal continua em users (vehicle_model e
# vehicle_plate), que é o que o app e as telas do dono já leem; aqui ficam os
# demais, pra escolher qual vai na hora de agendar.
class CreateUserVehicles < ActiveRecord::Migration[7.1]
  def change
    create_table :user_vehicles do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.string :model, null: false
      t.string :plate, null: false
      t.timestamps
    end
    add_index :user_vehicles, [:user_id, :plate], unique: true
  end
end
