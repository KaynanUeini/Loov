# Cartas Loov: cada carta que o cliente tirou (pode repetir) e qual delas
# anda na rota da tela "Agendado" (users.carta_rota; nil = carro padrão).
class CreateUserCards < ActiveRecord::Migration[7.1]
  def change
    create_table :user_cards do |t|
      t.references :user, null: false, foreign_key: true
      t.string :carta, null: false   # chave do catálogo (Carta::CATALOGO)
      t.timestamps
    end
    add_index :user_cards, [:user_id, :carta]

    add_column :users, :carta_rota, :string
  end
end
