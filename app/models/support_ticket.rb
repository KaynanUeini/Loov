class SupportTicket < ApplicationRecord
  belongs_to :user
  belongs_to :car_wash, optional: true
  has_many :messages, class_name: "SupportTicketMessage", dependent: :destroy

  CATEGORIES = %w[
    financeiro
    agendamento
    cadastro
    tecnico
    disponivel
    atendente
    cancelamento
    outro
  ].freeze

  STATUSES = %w[open in_progress resolved].freeze

  # agent_draft guarda a resposta sugerida pela IA e também recados internos:
  # o motivo de ela não ter sugerido nada, a escalação e o cancelamento
  # pendente. Recado não é resposta: nunca vai pro cliente. Texto novo gravado
  # em agent_draft que não seja resposta precisa começar com um destes.
  RECADOS_INTERNOS = ["[A IA ", "[A resposta da IA ", "[Erro ao gerar ", "[Escalado:", "pending_cancel:"].freeze

  scope :com_rascunho, -> {
    RECADOS_INTERNOS.reduce(where.not(agent_draft: [nil, ""]).where(agent_sent: false)) do |q, inicio|
      q.where.not("support_tickets.agent_draft LIKE ?", "#{sanitize_sql_like(inicio)}%")
    end
  }

  def self.recado_interno?(texto) = texto.to_s.strip.start_with?(*RECADOS_INTERNOS)

  # nil | "recado" (não é resposta) | "completar" (a IA deixou [entre
  # colchetes] o que a equipe precisa preencher) | "pronto".
  def tipo_do_rascunho
    return nil if agent_draft.blank?
    return "recado" if self.class.recado_interno?(agent_draft)
    agent_draft.match?(/\[[^\]]+\]/) ? "completar" : "pronto"
  end

  validates :category, inclusion: { in: CATEGORIES }
  validates :status,   inclusion: { in: STATUSES }

  scope :recent,  -> { order(updated_at: :desc) }
  scope :pending, -> { where(status: %w[open in_progress]) }

  # Push pra quem abriu o chamado quando a equipe responde pelo painel admin.
  # Sem isso, a resposta ficava parada até a pessoa abrir o Suporte por conta
  # própria. Falha de push nunca derruba a resposta.
  def notify_reply!(body)
    ExpoPushNotifier.new.notify_user(
      user,
      title: "Suporte Loov respondeu",
      body:  body.to_s.squish.truncate(120),
      data:  { type: "support_reply", ticket_id: id, role: user.role }
    )
  rescue => e
    Rails.logger.error("[SupportTicket] push da resposta ##{id} falhou: #{e.message}")
  end

  def resolved?
    status == "resolved"
  end

  def status_label
    {
      "open"        => "Aberto",
      "in_progress" => "Em andamento",
      "resolved"    => "Resolvido"
    }[status] || status
  end
end
