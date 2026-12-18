module Owner
  # Terceira coluna do painel do dono no computador: Tempo, Vagas livres e
  # Amanhã (PainelLateral). Só o dono: o bloco de Amanhã fala de dinheiro.
  class PainelLateralController < ApplicationController
    before_action :authenticate_user!
    before_action :ensure_owner

    def show
      car_wash = current_car_wash
      return render json: { error: "Lava-rápido não encontrado." }, status: :not_found unless car_wash

      render json: PainelLateral.para(car_wash)
    end

    private

    def ensure_owner
      render json: { error: "Acesso negado." }, status: :forbidden unless current_user&.owner?
    end
  end
end
