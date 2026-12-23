class Owner::OnboardingController < ApplicationController
  # As três actions de save já respondem JSON e agora também servem o wizard
  # do app (auth por Bearer/JWT, sem sessão e sem CSRF token).
  skip_before_action :verify_authenticity_token
  before_action :authenticate_user!
  before_action :ensure_owner!

  def show
    # Lava-rápido já criado (aqui ou no app) mas sem horários ou serviços:
    # retoma no primeiro passo que falta, como o app. Completo: vai pro painel.
    car_wash = current_user.car_washes.order(:created_at).first
    return unless car_wash

    has_hours    = car_wash.operating_hours.any?
    has_services = car_wash.services.any?
    return redirect_to root_path if has_hours && has_services

    @resume = cadastro_salvo(car_wash).merge(car_wash_id: car_wash.id, step: has_hours ? 4 : 3)
  end

  # GET /owner/onboarding/status — o app usa pra decidir se abre o wizard e em
  # qual passo entrar. No web isso não é preciso: o redirect do
  # ApplicationController já traz pra cá o dono que não terminou.
  def status
    car_wash = current_user.car_washes.order(:created_at).first
    has_hours    = car_wash.present? && car_wash.operating_hours.any?
    has_services = car_wash.present? && car_wash.services.any?

    falta = !(car_wash.present? && has_hours && has_services)

    render json: {
      needs_onboarding: falta,
      # Sem acesso ao painel até terminar (User#cadastro_pendente?).
      bloqueado:        current_user.cadastro_pendente?,
      car_wash_id:      car_wash&.id,
      car_wash_name:    car_wash&.name,
      has_car_wash:     car_wash.present?,
      has_hours:        has_hours,
      has_services:     has_services,
      cadastro:         (cadastro_salvo(car_wash) if car_wash && falta)
    }
  end

  # GET /owner/localizar?logradouro=..&numero=..&bairro=..&cidade=..&uf=..&cep=..
  # Onde o endereço digitado cai no mapa, pro pino começar perto. O dono
  # arrasta até a porta: nenhum serviço gratuito acerta o número no Brasil.
  def localizar
    campos = params.permit(:cep, :logradouro, :numero, :bairro, :cidade, :uf)
    achado = CarWash.new(campos).localizar
    return head(:no_content) unless achado
    render json: achado
  rescue => e
    Rails.logger.error("[localizar] #{e.class}: #{e.message}")
    head :no_content
  end

  def save_car_wash
    address = [
      params.dig(:car_wash, :logradouro),
      params.dig(:car_wash, :numero),
      params.dig(:car_wash, :bairro),
      params.dig(:car_wash, :cidade),
      params.dig(:car_wash, :uf)
    ].select(&:present?).join(", ")

    # Quem volta de Horários pra Operação (o app deixa) manda este passo de
    # novo: atualiza o cadastro em andamento em vez de criar outro lava-rápido.
    @car_wash = cadastro_em_andamento || current_user.car_washes.build
    dados = car_wash_params
    # Reenvio sem pino e com o mesmo endereço: fica o pino já confirmado.
    dados = dados.except(:latitude, :longitude) if dados[:latitude].blank? && @car_wash.address == address
    @car_wash.assign_attributes(dados)
    @car_wash.address = address

    # Sem número ou sem pino, a rota do cliente termina no lugar errado. Quem
    # não tem número manda "S/N".
    faltas = []
    faltas << "Informe o número do endereço." if @car_wash.numero.blank?
    faltas << "Marque no mapa a entrada do lava-rápido." unless @car_wash.has_valid_coordinates?
    return recusa(faltas) if faltas.any?

    if @car_wash.save
      render json: { success: true, car_wash_id: @car_wash.id }
    else
      recusa(@car_wash.errors.full_messages)
    end
  end

  # A tela manda a semana inteira: o dia que não veio marcado está fechado, e
  # sai da agenda se tinha sido salvo antes. Ou salva tudo, ou nada.
  def save_hours
    @car_wash = current_user.car_washes.find(params[:car_wash_id])
    dias = (params[:hours].presence || {}).each_pair.select { |_, h| h[:enabled] == "1" }
    return recusa(["Selecione pelo menos um dia de funcionamento."]) if dias.empty?

    OperatingHour.transaction do
      @car_wash.operating_hours.where.not(day_of_week: dias.map { |dia, _| dia.to_i }).destroy_all
      dias.each do |dia, h|
        hour = @car_wash.operating_hours.find_or_initialize_by(day_of_week: dia.to_i)
        hour.update!(opens_at: "#{h[:opens_at]}:00", closes_at: "#{h[:closes_at]}:00")
      end
    end
    render json: { success: true }
  rescue ActiveRecord::RecordInvalid => e
    recusa(["#{e.record.day_of_week_name}: confira o horário. O fechamento tem que ser depois da abertura."])
  rescue ActiveRecord::RecordNotFound
    render json: { success: false, errors: ["Lava-rápido não encontrado"] }, status: :not_found
  end

  # Ou salva todos os serviços, ou nenhum: um recusado (preço zero, por exemplo)
  # sumia calado e a tela dizia que tinha dado certo.
  def save_services
    @car_wash = current_user.car_washes.find(params[:car_wash_id])
    servicos = (params[:services].presence || {}).each_pair.map(&:last).reject { |s| s[:title].blank? }
    return recusa(["Cadastre pelo menos um serviço."]) if servicos.empty?

    Service.transaction do
      servicos.each do |service|
        @car_wash.services.create!(
          title: service[:title].to_s.split.map(&:capitalize).join(" "),
          category: service[:category],
          # O que está incluído: "lavagem simples" com aspiração num lava-rápido e
          # sem no outro é o mesmo título com serviço diferente. Aparece no card
          # que o cliente vê, então vale já no cadastro.
          description: service[:description].to_s.strip.presence,
          price: service[:price].to_f,
          duration: service[:duration].to_i
        )
      end
    end
    render json: { success: true }
  rescue ActiveRecord::RecordInvalid => e
    recusa([mensagem_do_servico(e.record)])
  rescue ActiveRecord::RecordNotFound
    render json: { success: false, errors: ["Lava-rápido não encontrado"] }, status: :not_found
  end

  private

  # Tudo o que já foi salvo, pra quem retoma o cadastro poder voltar: reenviar
  # um passo com campos vazios apagaria o que estava lá.
  def cadastro_salvo(car_wash)
    campos = %w[name cep logradouro numero bairro cidade uf capacity_per_slot num_employees]
    campos += %w[latitude longitude] if car_wash.has_valid_coordinates?
    car_wash.slice(*campos).merge(
      days: car_wash.operating_hours.to_h { |h| [h.day_of_week, { opens: h.opens_at.strftime("%H:%M"), closes: h.closes_at.strftime("%H:%M") }] }
    )
  end

  # O lava-rápido criado neste assistente e ainda sem horário ou sem serviço.
  def cadastro_em_andamento
    car_wash = current_user.car_washes.order(:created_at).first
    return if car_wash.nil? || (car_wash.operating_hours.any? && car_wash.services.any?)
    car_wash
  end

  def recusa(erros)
    render json: { success: false, errors: erros }, status: :unprocessable_entity
  end

  def mensagem_do_servico(servico)
    motivo = if servico.errors.include?(:price)       then "o preço precisa ser maior que zero"
             elsif servico.errors.include?(:duration) then "a duração precisa ser maior que zero"
             elsif servico.errors.include?(:category) then "escolha uma categoria da lista"
             else servico.errors.full_messages.to_sentence
             end
    "#{servico.title}: #{motivo}."
  end

  def ensure_owner!
    return if current_user.owner?

    if api_request?
      render json: { success: false, errors: ["Acesso restrito ao dono"] }, status: :forbidden
    else
      redirect_to root_path
    end
  end

  def car_wash_params
    params.require(:car_wash).permit(:name, :cep, :logradouro, :numero, :bairro, :cidade, :uf, :capacity_per_slot, :num_employees, :latitude, :longitude)
  end
end
