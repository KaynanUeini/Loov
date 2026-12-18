class OperatingHour < ApplicationRecord
  belongs_to :car_wash

  validates :day_of_week, presence: true, inclusion: { in: 0..6 }, uniqueness: { scope: :car_wash_id }
  validates :opens_at, presence: true
  validates :closes_at, presence: true
  # Capacidade do dia. Nil = usa o default do lava-rápido (capacity_per_slot).
  validates :capacity, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :capacity, numericality: { less_than_or_equal_to: 99, message: "vai de 1 a 99 carros por horário" },
                       allow_nil: true, if: :capacity_changed?
  validate :closes_after_opens

  # Capacidade que a agenda aplica neste dia: a própria, ou o default do
  # lava-rápido quando não configurada. Sempre >= 1 — capacidade zero deixaria
  # a agenda do dia indisponível sem o dono entender o porquê.
  def effective_capacity
    [(capacity.presence || car_wash&.capacity_per_slot).to_i, 1].max
  end

  # Método para converter o day_of_week (0-6) em um nome legível
  def day_of_week_name
    return "Desconhecido" if day_of_week.nil?

    days = %w[Domingo Segunda-feira Terça-feira Quarta-feira Quinta-feira Sexta-feira Sábado]
    days[day_of_week] || "Desconhecido"
  end

  private

  def closes_after_opens
    if opens_at && closes_at && closes_at <= opens_at
      Rails.logger.error "Validation failed: closes_at (#{closes_at}) must be after opens_at (#{opens_at})"
      errors.add(:closes_at, "must be after the opening time")
    end
  end
end
