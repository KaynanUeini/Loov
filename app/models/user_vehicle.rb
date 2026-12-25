# Um dos outros carros do cliente (o principal fica em User#vehicle_plate).
class UserVehicle < ApplicationRecord
  LIMITE = 5

  belongs_to :user

  before_validation do
    self.plate = User.normalizar_placa(plate)
    self.model = model.to_s.strip.first(60).presence
  end

  validates :model, presence: { message: "Informe o modelo do carro" }
  validates :plate, presence: { message: "Informe a placa" }
  validates :plate, format: { with: User::FORMATO_PLACA, message: "Placa inválida (ex: ABC1D23 ou ABC1234)" }, allow_blank: true
  validates :plate, uniqueness: { scope: :user_id, message: "Este carro já está cadastrado" }
  validate :nao_e_o_principal
  validate :dentro_do_limite, on: :create

  private

  def nao_e_o_principal
    errors.add(:plate, "Este carro já está cadastrado") if plate.present? && plate == user&.vehicle_plate
  end

  def dentro_do_limite
    errors.add(:base, "Você já cadastrou #{LIMITE} carros além do principal") if user && user.user_vehicles.where.not(id: nil).count >= LIMITE
  end
end
