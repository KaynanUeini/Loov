# Os nomes já cadastrados passam a ter a primeira letra maiúscula, como os
# novos (User.nome_proprio): "matheus vazques" → "Matheus Vazques",
# "JORGE DOS SANTOS" → "Jorge dos Santos". Contas excluídas ficam como estão.
class NormalizarNomesDosUsuarios < ActiveRecord::Migration[7.1]
  def up
    User.where.not(full_name: [nil, ""]).where.not(full_name: "Conta excluída").find_each do |u|
      novo = User.nome_proprio(u.full_name)
      u.update_columns(full_name: novo) if novo != u.full_name
    end
  end

  def down; end
end
