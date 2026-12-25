module Client
  # Carros do cliente. Toda resposta traz a lista inteira, com o principal na
  # frente, pro site e o app só redesenharem.
  #
  #   GET    /client/vehicles                → { principal, outros }
  #   POST   /client/vehicles                → cadastra (o primeiro vira o principal)
  #   PATCH  /client/vehicles/:id            → corrige modelo ou placa
  #   DELETE /client/vehicles/:id            → remove
  #   POST   /client/vehicles/:id/principal  → troca o principal
  class VehiclesController < ApplicationController
    skip_before_action :verify_authenticity_token, if: -> { request.format.json? }
    before_action :authenticate_user!
    before_action :ensure_client
    before_action :set_vehicle, only: [:update, :destroy, :principal]

    def index
      render json: lista
    end

    def create
      # Ainda sem carro nenhum: este é o principal.
      if current_user.vehicle_plate.blank? && current_user.vehicle_model.blank?
        dados = UserVehicle.new(vehicle_params.merge(user: current_user))
        return erro(dados) unless dados.valid?
        current_user.update!(vehicle_model: dados.model, vehicle_plate: dados.plate)
        return render json: lista, status: :created
      end
      if current_user.vehicle_plate.blank?
        return render json: { error: "Complete a placa do seu carro principal antes de adicionar outro." }, status: :unprocessable_entity
      end

      carro = current_user.user_vehicles.new(vehicle_params)
      carro.save ? render(json: lista, status: :created) : erro(carro)
    end

    def update
      @carro.update(vehicle_params) ? render(json: lista) : erro(@carro)
    end

    def destroy
      @carro.destroy
      render json: lista
    end

    def principal
      current_user.tornar_principal!(@carro)
      render json: lista
    end

    private

    def set_vehicle
      @carro = current_user.user_vehicles.find_by(id: params[:id])
      render json: { error: "Carro não encontrado." }, status: :not_found unless @carro
    end

    def vehicle_params
      params.require(:vehicle).permit(:model, :plate)
    end

    def erro(carro)
      render json: { error: carro.errors.map(&:message).uniq.join(". ") }, status: :unprocessable_entity
    end

    def lista
      { ok: true,
        principal: { model: current_user.vehicle_model, plate: current_user.vehicle_plate },
        outros: current_user.outros_carros }
    end

    def ensure_client
      render json: { error: "Acesso negado." }, status: :forbidden unless current_user&.client?
    end
  end
end
