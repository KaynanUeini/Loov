module Admin
  class CarWashesController < Admin::BaseController
    def index
      car_washes = CarWash.all.order(created_at: :desc)
      car_washes = car_washes.where("name ILIKE ?", "%#{params[:q]}%") if params[:q].present?

      owners = User.where(id: car_washes.map(&:user_id).uniq).index_by(&:id)

      render json: car_washes.map { |cw|
        owner = owners[cw.user_id]
        {
          id:           cw.id,
          name:         cw.name,
          owner:        owner&.display_name || owner&.email&.split("@")&.first&.capitalize,
          owner_email:  owner&.email,
          active:       cw.active,
          services:     cw.services.count,
          appointments: cw.appointments.count,
          revenue:      cw.appointments.where(status: "attended").joins(:service).sum(Appointment::GROSS_PRICE_SQL).to_f
        }
      }
    end

    # GET /admin/car_washes/parados — donos que criaram a conta e não
    # terminaram a configuração (mesma regra do onboarding: lava-rápido com
    # horários e serviços). Fora: contas excluídas e bloqueadas.
    def parados
      donos = User.where(role: "owner").where.not("email LIKE ?", "%.invalid")
      donos = donos.where(blocked_at: nil) if User.column_names.include?("blocked_at")
      donos = donos.includes(car_washes: [:operating_hours, :services]).order(created_at: :desc)

      render json: donos.filter_map { |u|
        cw = u.car_washes.min_by(&:created_at)
        etapa = if cw.nil? then "lava_rapido"
                elsif cw.operating_hours.empty? then "horarios"
                elsif cw.services.empty? then "servicos"
                end
        next unless etapa

        digitos = u.phone.to_s.gsub(/\D/, "")
        digitos = "55#{digitos}" if digitos.length.between?(10, 11)
        {
          id:         u.id,
          nome:       u.display_name.presence || u.email.split("@").first,
          email:      u.email,
          telefone:   u.phone.presence,
          whatsapp:   (digitos.length >= 12 ? digitos : nil),
          lava:       cw&.name,
          cidade:     cw&.cidade,
          etapa:      etapa,
          criado_em:  u.created_at.iso8601,
          dias:       (Date.current - u.created_at.to_date).to_i
        }
      }
    end

    def show
      cw    = CarWash.find(params[:id])
      owner = cw.user
      reviews = cw.reviews

      render json: {
        id:                 cw.id,
        name:               cw.name,
        address:            cw.address,
        active:             cw.active,
        owner:              owner&.display_name || owner&.email&.split("@")&.first&.capitalize,
        owner_email:        owner&.email,
        avg_rating:         reviews.any? ? reviews.average(:rating).to_f.round(1) : nil,
        review_count:       reviews.count,
        total_appointments: cw.appointments.count,
        total_revenue:      cw.appointments.where(status: "attended").joins(:service).sum(Appointment::GROSS_PRICE_SQL).to_f
      }
    end

    def activate
      cw = CarWash.find(params[:id])
      cw.update!(active: true)
      render json: { ok: true, message: "#{cw.name} ativado." }
    rescue => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def deactivate
      cw = CarWash.find(params[:id])
      cw.update!(active: false)
      render json: { ok: true, message: "#{cw.name} desativado." }
    rescue => e
      render json: { error: e.message }, status: :unprocessable_entity
    end
  end
end
