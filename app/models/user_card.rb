# Uma carta que o cliente tirou (Cartas Loov). Repetida conta de novo.
class UserCard < ApplicationRecord
  belongs_to :user

  validates :carta, presence: true, inclusion: { in: ->(_) { Carta.chaves } }

  def dados = Carta.dados(carta)
end
