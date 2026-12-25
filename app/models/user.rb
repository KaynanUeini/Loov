class User < ApplicationRecord
  devise :database_authenticatable, :registerable,
  :recoverable, :rememberable, :validatable,
  :jwt_authenticatable, jwt_revocation_strategy: Devise::JWT::RevocationStrategies::Null

  has_many :appointments,          dependent: :destroy
  has_many :car_washes,            dependent: :destroy
  has_many :support_tickets,       dependent: :destroy
  has_many :notification_reads,    dependent: :destroy
  has_many :push_tokens,           dependent: :destroy
  has_many :loyalty_rewards,       dependent: :delete_all
  has_many :favorite_car_washes,   dependent: :destroy
  has_many :favorite_shops,        through: :favorite_car_washes, source: :car_wash
  has_many :sent_invitations,      class_name: "AttendantInvitation", foreign_key: :inviter_id,   dependent: :destroy
  has_many :attendant_invitations, class_name: "AttendantInvitation", foreign_key: :attendant_id, dependent: :nullify
  has_many :user_vehicles,         dependent: :delete_all
  has_many :user_cards,            dependent: :delete_all

  validates :role, presence: true, inclusion: { in: %w(client owner attendant admin), message: "deve ser 'client', 'owner', 'attendant' ou 'admin'" }
  validates :full_name, presence: { message: "é obrigatório" }, if: :client?
  validates :phone,     presence: { message: "é obrigatório" }, if: :client?
  # No cadastro do dono pelo site ou app o WhatsApp é obrigatório (a Loov usa
  # pra ajudar na configuração). Só ali: donos antigos, seeds e testes seguem
  # salvando sem telefone.
  attr_accessor :exige_whatsapp
  validates :phone,     presence: { message: "é obrigatório" }, if: -> { owner? && exige_whatsapp }
  validates :cpf, format: { with: /\A\d{3}\.\d{3}\.\d{3}-\d{2}\z/, message: "formato inválido (ex: 000.000.000-00)" }, allow_blank: true
  # Dígito verificador do CPF e telefone brasileiro plausível. Só quando o
  # campo muda: cadastro antigo com dado ruim não trava o salvamento de outra
  # coisa (veículo, nome), e nenhum dado existente é apagado.
  validate :cpf_valido, if: -> { cpf.present? && will_save_change_to_cpf? }
  validate :telefone_valido, if: -> { phone.present? && will_save_change_to_phone? }
  # Um regex cobre os dois padrões brasileiros: antigo ABC1234 e Mercosul
  # ABC1D23 (a 5ª posição aceita letra ou dígito).
  # Placa antiga (ABC1234) ou Mercosul (ABC1D23), já normalizada.
  FORMATO_PLACA = /\A[A-Z]{3}[0-9][A-Z0-9][0-9]{2}\z/

  # Maiúsculas, só letras e números; nil quando vazia.
  def self.normalizar_placa(valor)
    valor.to_s.upcase.gsub(/[^A-Z0-9]/, "").presence
  end

  validates :vehicle_plate, format: { with: FORMATO_PLACA, message: "placa inválida (ex: ABC1D23 ou ABC1234)" }, allow_blank: true

  # before_validation, não before_save: a normalização precisa acontecer ANTES
  # do regex acima, senão "abc-1234" seria rejeitado sem nunca ser normalizado.
  before_validation :normalize_vehicle_plate

  # O carro digitado como principal já estava na lista dos outros: sai de lá.
  after_save -> { user_vehicles.where(plate: vehicle_plate).delete_all }, if: -> { saved_change_to_vehicle_plate? && vehicle_plate.present? }

  # Nome sempre com a primeira letra de cada palavra maiúscula, mesmo que a
  # pessoa tenha digitado tudo em minúscula (ou maiúscula): "jorge DOS santos"
  # vira "Jorge dos Santos". As partículas ficam minúsculas, menos no começo.
  PARTICULAS_NOME = %w[da das de del do dos].freeze
  before_validation :normalizar_nome, if: :will_save_change_to_full_name?

  def self.nome_proprio(nome)
    palavras = nome.to_s.strip.split(/\s+/)
    # Nome digitado todo em maiúsculas é grito, não sigla: normaliza tudo.
    # Fora disso, sigla curta em maiúsculas ("QA", "TI", "JR") fica como a
    # pessoa escreveu — antes "Teste QA" virava "Teste Qa".
    tudo_maiusculo = nome.to_s == nome.to_s.upcase
    palavras.each_with_index.map { |palavra, i|
      baixa = palavra.downcase
      if i.positive? && PARTICULAS_NOME.include?(baixa)
        baixa
      elsif !tudo_maiusculo && palavra.length.between?(2, 3) && palavra == palavra.upcase && palavra.match?(/\A[[:alpha:]]+\z/)
        palavra
      else
        # "ana-maria" → "Ana-Maria", "d'ávila" → "D'Ávila".
        baixa.split(/([-'’])/).map { |pedaco| pedaco.match?(/\A[-'’]\z/) ? pedaco : pedaco.capitalize }.join
      end
    }.join(" ")
  end

  def normalizar_nome
    self.full_name = self.class.nome_proprio(full_name) if full_name.present?
  end

  # CPF com os dois dígitos verificadores certos (e não 111.111.111-11).
  def self.cpf_valido?(cpf)
    d = cpf.to_s.gsub(/\D/, "").chars.map(&:to_i)
    return false unless d.size == 11 && d.uniq.size > 1
    dv = ->(n) { r = d.first(n).each_with_index.sum { |x, i| x * (n + 1 - i) } % 11; r < 2 ? 0 : 11 - r }
    dv.(9) == d[9] && dv.(10) == d[10]
  end

  # Fixo (10 dígitos) ou celular (11, começando com 9), com DDD de 11 a 99.
  def self.telefone_valido?(tel)
    d = tel.to_s.gsub(/\D/, "")
    d = d[2..] if d.size > 11 && d.start_with?("55")
    return false unless [10, 11].include?(d.size)
    return false unless d[0, 2].to_i.between?(11, 99) && !d[0, 2].include?("0")
    d.size == 10 ? d[2].to_i.between?(2, 5) : d[2] == "9"
  end

  def cpf_valido
    errors.add(:cpf, "inválido: confira os números") unless self.class.cpf_valido?(cpf)
  end

  def telefone_valido
    errors.add(:phone, "inválido: use DDD + número (ex: (11) 98765-4321)") unless self.class.telefone_valido?(phone)
  end

  def client?;    role == "client";    end
  def owner?;     role == "owner";     end
  def attendant?; role == "attendant"; end
  def admin?;     role == "admin";     end

  # ── Cartas Loov ──────────────────────────────────────────────────────
  # Lavagens que contam pra carta: agendamentos concluídos (compareceu) mais
  # as lavagens bônus dadas pela Loov (users.lavagens_bonus).
  def lavagens_concluidas
    appointments.attended.count + (self[:lavagens_bonus] || 0)
  end

  # Cartas que ainda pode abrir: uma a cada Carta::LAVAGENS_POR_CARTA
  # lavagens, menos as que já abriu.
  def cartas_para_abrir(lavagens = lavagens_concluidas)
    [lavagens / Carta::LAVAGENS_POR_CARTA - user_cards.count, 0].max
  end

  # Quantas lavagens faltam pra próxima carta (1..10)
  def lavagens_pra_proxima_carta(lavagens = lavagens_concluidas)
    Carta::LAVAGENS_POR_CARTA - lavagens % Carta::LAVAGENS_POR_CARTA
  end

  # Carta que anda na rota: só vale se ele ainda tem a carta
  def carta_da_rota
    return nil if carta_rota.blank? || !Carta.existe?(carta_rota)
    user_cards.exists?(carta: carta_rota) ? Carta.dados(carta_rota) : nil
  end

  def display_name
    full_name.presence || email.split("@").first.capitalize
  end

  # Primeiro nome pra saudação ("Oi, Kaynan."). Nil quando o nome não parece
  # nome de gente (vazio, ou com _ e dígitos de username): melhor um "Oi!"
  # do que "Oi, Premium_maria4."
  def greeting_name
    first = full_name.to_s.strip.split(/\s+/).first
    return nil if first.blank? || first.match?(/[_\d@]/)
    first.capitalize
  end

  def normalize_vehicle_plate
    return if vehicle_plate.nil?
    self.vehicle_plate = vehicle_plate.to_s.upcase.gsub(/[^A-Z0-9]/, "").presence
  end

  def initials
    if full_name.present?
      full_name.split(" ").first(2).map { |n| n[0] }.join.upcase
    else
      email[0].upcase
    end
  end

  def profile_complete?
    full_name.present? && phone.present?
  end

  # "ABC1234" → "ABC-1234". Mercosul (ABC1D23) não usa hífen, sai como está.
  def vehicle_plate_display
    plate = vehicle_plate.to_s
    return nil if plate.blank?
    plate.match?(/\A[A-Z]{3}[0-9]{4}\z/) ? "#{plate[0, 3]}-#{plate[3, 4]}" : plate
  end

  # Os carros além do principal, na ordem em que entraram.
  def outros_carros
    user_vehicles.order(:id).map { |v| { id: v.id, model: v.model, plate: v.plate } }
  end

  # Troca o carro principal: o antigo vai pra lista. O agendamento feito com o
  # principal não guarda a placa (lê do perfil), então antes da troca ela é
  # gravada nele: senão o lava-rápido esperaria um carro e chegaria outro.
  def tornar_principal!(carro)
    transaction do
      lock!
      antiga, modelo = vehicle_plate, vehicle_model
      if antiga.present?
        appointments.where(vehicle_plate: [nil, ""]).update_all(vehicle_plate: antiga, vehicle_model: modelo)
      end
      nova, novo_modelo = carro.plate, carro.model
      carro.destroy!
      update!(vehicle_plate: nova, vehicle_model: novo_modelo)
      user_vehicles.create!(plate: antiga, model: modelo.presence || "Meu carro") if antiga.present?
    end
  end

  # Como o carro aparece pro dono: placa primeiro, que é o que identifica no
  # pátio; modelo como complemento.
  def vehicle_label
    [vehicle_plate_display, vehicle_model.presence].compact.join(" · ").presence
  end

  # Dono que ainda não terminou a configuração (local, operação, horários e
  # serviços): só tem acesso ao assistente. Quem já teve atendimento passou por
  # isso: se apagar os horários pra refazer, não volta a ficar preso.
  def cadastro_pendente?
    return false unless owner?
    cw = car_washes.order(:created_at).first
    cw.nil? || cw.em_configuracao?
  end

  def linked_car_wash
    if owner?
      car_washes.first
    elsif attendant?
      accepted = attendant_invitations.accepted.includes(:car_wash).first
      accepted&.car_wash
    end
  end

  # ── STRIPE ────────────────────────────────────────────────────────────────

  def has_payment_method?
    stripe_payment_method_id.present?
  end

  # Garante que o cliente tem um Customer no Stripe, criando se necessário
  def stripe_customer!
    if stripe_customer_id.present?
      Stripe::Customer.retrieve(stripe_customer_id)
    else
      customer = Stripe::Customer.create(
        email:    email,
        name:     display_name,
        metadata: { loov_user_id: id }
        )
      update_column(:stripe_customer_id, customer.id)
      customer
    end
  rescue Stripe::StripeError => e
    Rails.logger.error("User#stripe_customer! error: #{e.message}")
    raise
  end

  # Salva um PaymentMethod no cliente e o define como padrão
  def attach_payment_method!(payment_method_id)
    previous = stripe_payment_method_id
    customer = stripe_customer!
    pm = Stripe::PaymentMethod.attach(payment_method_id, { customer: customer.id })
    Stripe::Customer.update(customer.id, { invoice_settings: { default_payment_method: pm.id } })
    update!(
      stripe_payment_method_id: pm.id,
      stripe_card_last4:        pm.card&.last4,
      stripe_card_brand:        pm.card&.brand&.capitalize,
      stripe_card_holder:       pm.billing_details&.name.presence,
      stripe_card_exp_month:    pm.card&.exp_month,
      stripe_card_exp_year:     pm.card&.exp_year
      )
    # Trocou de cartão: o antigo sai do Stripe também. Cartão que a Loov não
    # usa mais não deve continuar disponível pra cobrança.
    if previous.present? && previous != pm.id
      Stripe::PaymentMethod.detach(previous) rescue nil
    end
    pm
  rescue Stripe::StripeError => e
    Rails.logger.error("User#attach_payment_method! error: #{e.message}")
    raise
  end

  # Remove o cartão salvo
  def detach_payment_method!
    return unless stripe_payment_method_id.present?
    Stripe::PaymentMethod.detach(stripe_payment_method_id) rescue nil
    update!(stripe_payment_method_id: nil, stripe_card_last4: nil, stripe_card_brand: nil,
            stripe_card_holder: nil, stripe_card_exp_month: nil, stripe_card_exp_year: nil)
  end

  # ── Tour da home ────────────────────────────────────────────────────────
  # Last Minute + Perto de você explicados na home: só pra quem criou a conta a
  # partir do lançamento dele. Quem já usava a Loov não vê. Visto fica num
  # NotificationRead, então vale pro app e pro site juntos.
  TOUR_HOME_DESDE = Time.zone.parse("2026-10-13 21:00")
  TOUR_HOME_CHAVE = "tour_home".freeze

  def mostrar_tour_home?
    client? && created_at >= TOUR_HOME_DESDE &&
      !NotificationRead.exists?(user_id: id, key: TOUR_HOME_CHAVE)
  end

  def concluir_tour_home!
    nr = NotificationRead.find_or_initialize_by(user_id: id, key: TOUR_HOME_CHAVE)
    nr.read_at = Time.current
    nr.save!
  end

  # ── Limite de agendamentos e faltas ──────────────────────────────────────
  # O agendamento comum não tem custo pro cliente; sem regra, um só cliente
  # podia prender vários horários de graça e não aparecer. A régua é em
  # degraus e aparece antes de confirmar:
  #   · até 3 agendamentos comuns futuros ao mesmo tempo, 3 por lava-rápido/dia
  #   · 2 faltas em 90 dias → por 60 dias o agendamento comum pede sinal (35%)
  #   · 3 faltas em 90 dias → agendamento comum bloqueado por 30 dias
  # Só conta falta de agendamento COMUM: no Last Minute a falta já custa os
  # 35% pagos, e o Last Minute continua liberado em qualquer degrau.
  LIMITE_AGENDAMENTOS = 3
  LIMITE_MESMO_DIA    = 3 # no mesmo lava-rápido, no mesmo dia (vários carros da família)
  JANELA_FALTAS       = 90.days
  DIAS_SINAL          = 60.days
  DIAS_BLOQUEIO       = 30.days

  def faltas_recentes
    appointments.where(status: "no_show", appointment_type: "regular")
                .where("scheduled_at >= ?", JANELA_FALTAS.ago)
  end

  # nil | { tipo: :sinal | :bloqueio, ate: Time, faltas: n }
  def restricao_agendamento
    datas = faltas_recentes.order(scheduled_at: :desc).pluck(:scheduled_at)
    return nil if datas.size < 2
    ultima = datas.first
    if datas.size >= 3 && ultima + DIAS_BLOQUEIO > Time.current
      { tipo: :bloqueio, ate: ultima + DIAS_BLOQUEIO, faltas: datas.size }
    elsif ultima + DIAS_SINAL > Time.current
      { tipo: :sinal, ate: ultima + DIAS_SINAL, faltas: datas.size }
    end
  end

  # Texto do aviso de falta, no degrau em que o cliente acabou de cair.
  # Usado no push (quando o dono marca) e na central de notificações.
  def aviso_de_falta(appointment)
    shop = appointment.car_wash&.name || "O lava-rápido"
    quando = appointment.scheduled_at.in_time_zone("America/Sao_Paulo").strftime("%H:%M de %d/%m")
    base = "#{shop} registrou que você não compareceu às #{quando}. Se você foi, conteste pelo Suporte."
    r = restricao_agendamento
    regra =
      if r&.dig(:tipo) == :bloqueio
        " Com #{r[:faltas]} faltas em 90 dias, o agendamento comum fica bloqueado até " \
          "#{r[:ate].in_time_zone('America/Sao_Paulo').strftime('%d/%m')}. O Last Minute continua liberado."
      elsif r&.dig(:tipo) == :sinal
        " Com 2 faltas em 90 dias, até #{r[:ate].in_time_zone('America/Sao_Paulo').strftime('%d/%m')} o " \
          "agendamento comum pede um sinal de #{(Appointment::PREPAYMENT_PCT * 100).round}% no cartão."
      else
        " Com 2 faltas em 90 dias, o agendamento comum passa a pedir um sinal no cartão."
      end
    base + regra
  end

  def agendamentos_comuns_ativos
    appointments.where(appointment_type: "regular", status: %w[confirmed awaiting_payment])
                .where("scheduled_at > ?", Time.current)
  end

  # ── Exclusão de conta ─────────────────────────────────────────────────────
  # Domínio .invalid nunca recebe e-mail (RFC 2606): marca a conta excluída
  # sem coluna nova e sem colidir com o e-mail de ninguém.
  DOMINIO_EXCLUIDA = "conta-excluida.invalid".freeze

  def conta_excluida?
    email.to_s.end_with?("@#{DOMINIO_EXCLUIDA}")
  end

  # Devise consulta isto a cada login E a cada requisição com token do app:
  # conta excluída ou bloqueada pelo admin deixa de entrar na hora, inclusive
  # com um token antigo que ainda não venceu.
  def active_for_authentication?
    super && !conta_excluida? && !(has_attribute?(:blocked_at) && blocked_at.present?)
  end

  def inactive_message
    conta_excluida? ? :conta_excluida : (has_attribute?(:blocked_at) && blocked_at.present? ? :conta_bloqueada : super)
  end

  # Cliente e funcionário: a conta vira anônima na hora. Não é um destroy:
  # apagar a linha levaria junto os atendimentos do caixa e do financeiro do
  # lava-rápido (e as avaliações), que são registro do negócio, não dado da
  # pessoa. Sai tudo o que identifica alguém; fica o histórico sem dono.
  #
  # Dono: não exclui sozinho (há clientes com horário marcado, Last Minute
  # pago e financeiro a fechar). Vira um chamado pra equipe concluir.
  #
  # Devolve :excluida ou :solicitada.
  def excluir_conta!
    return solicitar_exclusao! if owner?

    agora = Time.current
    transaction do
      # Agendamentos futuros: o horário volta pro lava-rápido. Pedido de Last
      # Minute ainda em aceite tem a reserva no cartão desfeita; o já aceito
      # segue a regra de sempre (o cliente desistiu, não há reembolso).
      appointments.where(status: %w[confirmed pending_acceptance awaiting_payment awaiting_pix])
                  .where("scheduled_at > ?", agora).find_each do |a|
        if %w[pending_acceptance awaiting_payment awaiting_pix].include?(a.status) && a.stripe_payment_intent_id.present?
          StripeService.new.cancel(a.stripe_payment_intent_id) rescue nil
        end
        a.update_columns(status: "cancelled", cancelled_by_id: id, cancelled_by_role: role,
                         cancellation_reason: "Conta do cliente excluída", updated_at: agora)
      end

      # Funcionário sai da equipe do lava-rápido.
      AttendantInvitation.where(attendant_id: id).destroy_all if attendant?

      push_tokens.destroy_all
      favorite_car_washes.destroy_all
      notification_reads.destroy_all
      user_vehicles.delete_all

      update_columns(
        email:                 "excluida-#{id}-#{SecureRandom.hex(4)}@#{DOMINIO_EXCLUIDA}",
        encrypted_password:    Devise::Encryptor.digest(self.class, SecureRandom.hex(32)),
        full_name:             "Conta excluída",
        phone: nil, cpf: nil, vehicle_model: nil, vehicle_plate: nil,
        reset_password_token: nil, reset_password_sent_at: nil, remember_created_at: nil,
        stripe_payment_method_id: nil, stripe_card_last4: nil, stripe_card_brand: nil,
        stripe_card_holder: nil, stripe_card_exp_month: nil, stripe_card_exp_year: nil,
        updated_at: agora
      )
    end

    # Fora da transação: o cartão e o cadastro no Stripe saem por último e,
    # se o Stripe falhar, a conta já está anônima do lado da Loov.
    if stripe_customer_id.present?
      Stripe::Customer.delete(stripe_customer_id) rescue Rails.logger.warn("[User##{id}] Stripe customer não removido")
      update_column(:stripe_customer_id, nil)
    end
    :excluida
  end

  def solicitar_exclusao!
    aberto = support_tickets.pending.where(category: "cadastro")
                            .where("description LIKE ?", "Exclusão de conta%").first
    return :solicitada if aberto

    ticket = support_tickets.create!(
      category: "cadastro", status: "open", car_wash: car_washes.first,
      description: "Exclusão de conta solicitada pelo dono"
    )
    ticket.messages.create!(user: self, from_admin: false,
                            body: "Quero excluir minha conta e o meu lava-rápido da Loov.")
    ticket.messages.create!(
      user:       User.find_by(role: "admin") || self,
      from_admin: true,
      body:       "Recebemos seu pedido de exclusão. Antes de concluir, a equipe Loov confere os " \
                  "agendamentos marcados, os pagamentos do Last Minute e o financeiro, e te avisa por " \
                  "aqui. Se mudar de ideia, é só responder nesta conversa."
    )
    :solicitada
  end

  # Card display string ex: "Visa •••• 4242"
  def card_display
    return nil unless has_payment_method?
    "#{stripe_card_brand} •••• #{stripe_card_last4}"
  end
end
