class PendingChange < ApplicationRecord
  belongs_to :car_wash
  belongs_to :attendant, class_name: "User"

  STATUSES    = %w[pending approved rejected].freeze
  CHANGE_TYPES = %w[manage_car_wash monthly_costs].freeze

  validates :change_type, inclusion: { in: CHANGE_TYPES }
  validates :status,      inclusion: { in: STATUSES }
  validates :payload,     presence: true

  scope :pending,  -> { where(status: "pending") }
  scope :approved, -> { where(status: "approved") }
  scope :rejected, -> { where(status: "rejected") }

  after_create_commit :notify_owner_of_pending!

  def payload_data
    JSON.parse(payload) rescue {}
  end

  # ── Gerenciar lava-rápido pelo atendente ────────────────────────────────
  # A tela manda o formulário inteiro; aqui fica só o que mudou de fato, pra
  # o dono aprovar o que o atendente mexeu e nada mais (antes a aprovação
  # listava nome, endereço e todos os horários quando só o pino tinha saído
  # do lugar). Devolve { payload:, description: } ou nil se nada mudou.
  CAMPOS_CAR_WASH = %w[name address cep logradouro numero bairro cidade uf capacity_per_slot latitude longitude].freeze

  def self.para_car_wash(car_wash, params)
    params = params.to_h.deep_stringify_keys
    mudou = {}
    CAMPOS_CAR_WASH.each do |k|
      next unless params.key?(k)
      mudou[k] = params[k] unless mesmo_valor?(k, car_wash.public_send(k), params[k])
    end
    # Mexeu no pino: os dois juntos (e a posição de antes, pro mapa).
    antes = nil
    if mudou.key?("latitude") || mudou.key?("longitude")
      mudou["latitude"]  = params["latitude"]
      mudou["longitude"] = params["longitude"]
      antes = { "latitude" => car_wash.latitude&.to_f, "longitude" => car_wash.longitude&.to_f }
    end

    horarios = so_mudados(params["operating_hours_attributes"]) { |a| horario_mudou?(car_wash, a) }
    servicos = so_mudados(params["services_attributes"]) { |a| servico_mudou?(car_wash, a) }
    mudou["operating_hours_attributes"] = horarios if horarios.any?
    mudou["services_attributes"]        = servicos if servicos.any?
    return nil if mudou.empty?

    resumo = {
      "horarios" => horarios.values.map { |a| resumo_horario(car_wash, a) },
      "servicos" => servicos.values.map { |a| resumo_servico(car_wash, a) }
    }
    { payload: { car_wash_params: mudou, antes: antes, resumo: resumo }.compact, description: descricao(mudou) }
  end

  def self.mesmo_valor?(k, atual, novo)
    case k
    when "latitude", "longitude" then (atual.to_f - novo.to_f).abs < 0.000001
    when "capacity_per_slot"     then atual.to_i == novo.to_i
    when "cep"                   then atual.to_s.gsub(/\D/, "") == novo.to_s.gsub(/\D/, "")
    else atual.to_s.strip == novo.to_s.strip
    end
  end

  def self.destruir?(a) = %w[1 true].include?(a["_destroy"].to_s)

  # Aceita o formato do formulário ({ "0" => {...} }) e o do app (lista).
  def self.so_mudados(attrs)
    lista = attrs.is_a?(Hash) ? attrs.values : Array(attrs)
    lista.select { |a| a.is_a?(Hash) && yield(a) }.each_with_index.to_h { |a, i| [i.to_s, a] }
  end

  def self.hhmm(t) = t.respond_to?(:strftime) ? t.strftime("%H:%M") : t.to_s[0, 5]

  def self.horario_mudou?(cw, a)
    return true if a["id"].blank? || destruir?(a)
    oh = cw.operating_hours.find_by(id: a["id"]) or return true
    hhmm(oh.opens_at) != hhmm(a["opens_at"]) || hhmm(oh.closes_at) != hhmm(a["closes_at"]) ||
      (a.key?("capacity") && oh.capacity.to_s != a["capacity"].to_s)
  end

  def self.servico_mudou?(cw, a)
    return true if a["id"].blank? || destruir?(a)
    sv = cw.services.find_by(id: a["id"]) or return true
    sv.title.to_s.strip != a["title"].to_s.strip || sv.description.to_s.strip != a["description"].to_s.strip ||
      sv.price.to_f != a["price"].to_f || sv.duration.to_i != a["duration"].to_i ||
      (a.key?("category") && sv.category.to_s != a["category"].to_s) ||
      (a.key?("last_minute_pct") && sv.last_minute_pct.to_i != a["last_minute_pct"].to_i)
  end

  DIAS = %w[Domingo Segunda Terça Quarta Quinta Sexta Sábado].freeze
  def self.resumo_horario(cw, a)
    oh  = a["id"].present? ? cw.operating_hours.find_by(id: a["id"]) : nil
    dia = DIAS[(oh&.day_of_week || a["day_of_week"]).to_i]
    return "#{dia}: fechado" if destruir?(a)
    antes = oh ? "#{hhmm(oh.opens_at)}–#{hhmm(oh.closes_at)} → " : ""
    "#{dia}: #{antes}#{hhmm(a['opens_at'])}–#{hhmm(a['closes_at'])}"
  end

  def self.resumo_servico(cw, a)
    sv = a["id"].present? ? cw.services.find_by(id: a["id"]) : nil
    nome = a["title"].presence || sv&.title || "Serviço"
    return "#{sv&.title || nome}: removido" if destruir?(a)
    return "#{nome}: novo · R$ #{format('%.2f', a['price'].to_f).tr('.', ',')}" unless sv
    partes = []
    partes << "nome" if sv.title.to_s.strip != a["title"].to_s.strip
    partes << "preço R$ #{format('%.2f', sv.price.to_f).tr('.', ',')} → R$ #{format('%.2f', a['price'].to_f).tr('.', ',')}" if sv.price.to_f != a["price"].to_f
    partes << "duração #{sv.duration} → #{a['duration']} min" if sv.duration.to_i != a["duration"].to_i
    partes << "descrição" if sv.description.to_s.strip != a["description"].to_s.strip
    partes << "categoria" if a.key?("category") && sv.category.to_s != a["category"].to_s
    partes << "Last Minute" if a.key?("last_minute_pct") && sv.last_minute_pct.to_i != a["last_minute_pct"].to_i
    "#{nome}: #{partes.join(', ')}"
  end

  # "Mudou a posição no mapa", "Mudou horários e serviços"…
  def self.descricao(m)
    partes = []
    partes << "a posição no mapa" if m.key?("latitude")
    partes << "o endereço" if (m.keys & %w[address cep logradouro numero bairro cidade uf]).any?
    partes << "o nome" if m.key?("name")
    partes << "a capacidade" if m.key?("capacity_per_slot")
    partes << "os horários" if m.key?("operating_hours_attributes")
    partes << "os serviços" if m.key?("services_attributes")
    "Mudou " + (partes.size > 1 ? partes[0..-2].join(", ") + " e " + partes[-1] : partes[0].to_s)
  end

  def approved?
    status == "approved"
  end

  def rejected?
    status == "rejected"
  end

  def pending?
    status == "pending"
  end

  private

  # Push pro dono do lava-rápido quando o atendente cria uma alteração
  # pendente de aprovação.
  def notify_owner_of_pending!
    return unless pending?
    owner = car_wash&.user
    return unless owner
    return if owner == attendant   # safety: nunca notifica o próprio autor

    title = case change_type
            when "manage_car_wash" then "Alteração no Gerenciar lava-rápido"
            when "monthly_costs"   then "Alteração nos custos mensais"
            else "Alteração aguardando aprovação"
            end
    body = "#{attendant&.display_name || 'Um atendente'} pediu aprovação · #{description.to_s.truncate(120)}"

    ExpoPushNotifier.new.notify_user(
      owner,
      title: title,
      body:  body,
      data:  { type: "pending_change", pending_change_id: id, change_type: change_type }
    )
  rescue => e
    Rails.logger.warn("[PendingChange] push falhou: #{e.class}: #{e.message}")
  end
end
