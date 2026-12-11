# Cartas Loov: lavagens bônus que contam pras cartas sem criar agendamento
# (users.lavagens_bonus, somadas às concluídas em User#lavagens_concluidas).
# Agendamento falso entraria no faturamento e nas estatísticas do lava-rápido.
#
# Dados de teste em produção:
#  - manoel@cliente.com ganha 100 lavagens (10 cartas pra abrir);
#  - ramiro@cliente.com recebe todas as cartas do catálogo que ainda não tem.
# Usuário que não existir no banco (ex.: desenvolvimento) é ignorado.
class AddLavagensBonusToUsers < ActiveRecord::Migration[7.1]
  # modelos próprios da migração: não dependem das validações do app
  class MUser < ActiveRecord::Base
    self.table_name = "users"
  end

  class MUserCard < ActiveRecord::Base
    self.table_name = "user_cards"
  end

  def up
    add_column :users, :lavagens_bonus, :integer, default: 0, null: false
    MUser.reset_column_information

    if (manoel = MUser.find_by(email: "manoel@cliente.com"))
      manoel.update_columns(lavagens_bonus: 100)
    end

    if (ramiro = MUser.find_by(email: "ramiro@cliente.com"))
      tem = MUserCard.where(user_id: ramiro.id).distinct.pluck(:carta)
      agora = Time.current
      faltam = Carta.chaves - tem
      if faltam.any?
        MUserCard.insert_all(faltam.map { |k| { user_id: ramiro.id, carta: k, created_at: agora, updated_at: agora } })
      end
    end
  end

  def down
    remove_column :users, :lavagens_bonus
  end
end
