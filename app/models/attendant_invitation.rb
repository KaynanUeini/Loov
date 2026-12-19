class AttendantInvitation < ApplicationRecord
  belongs_to :car_wash
  belongs_to :inviter, class_name: "User"
  belongs_to :attendant, class_name: "User", optional: true

  # Convite vale 48h e só pode ser usado uma vez (ver utilizavel?).
    EXPIRA_EM = 48.hours

  STATUSES = %w[pending accepted].freeze

  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :token, presence: true, uniqueness: true
  validates :status, inclusion: { in: STATUSES }

  before_validation :generate_token, on: :create
  before_validation :define_expiracao, on: :create

  scope :pending,  -> { where(status: "pending") }
  scope :accepted, -> { where(status: "accepted") }

  def accepted?
    status == "accepted"
  end

  def pending?
    status == "pending"
  end

  def utilizavel?
    pending? && used_at.nil? && expires_at.present? && expires_at > Time.current
  end

  def expirado?
    expires_at.blank? || expires_at <= Time.current
  end

  def accept!(user)
    update!(status: "accepted", attendant: user, used_at: Time.current)
    # Não rebaixa dono/admin — preserva privilégio mais alto. Só promove
    # client → attendant.
    user.update!(role: "attendant") if user.role == "client"
  end

  private

  def define_expiracao
    self.expires_at ||= EXPIRA_EM.from_now
  end

  def generate_token
    self.token ||= SecureRandom.urlsafe_base64(32)
  end
end
