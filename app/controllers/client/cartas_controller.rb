module Client
  # Cartas Loov: a coleção do cliente, a abertura da carta virada e a
  # escolha do carro que anda na rota (tela "Agendado").
  #
  #   GET   /client/cartas       coleção (HTML) ou resumo (JSON)
  #   POST  /client/cartas       abre uma carta (o servidor sorteia)
  #   PATCH /client/cartas/rota  carta do carro da rota (vazio = padrão)
  #
  # O app abre esta mesma página numa WebView (?app=1, sem a barra e o rodapé
  # do site), mandando o token do app só na primeira requisição.
  class CartasController < ApplicationController
    prepend_before_action :sessao_do_app, only: :index
    before_action :authenticate_user!
    before_action :ensure_client

    def index
      @embed  = params[:app] == "1"
      @resumo = resumo
      respond_to do |format|
        format.html
        format.json { render json: @resumo }
      end
    end

    # Abre uma carta se tiver direito. O lock evita abrir duas com um clique
    # duplo (as duas requisições contariam a mesma carta disponível).
    def create
      nova = nil
      current_user.with_lock do
        if current_user.cartas_para_abrir.positive?
          chave = Carta.sortear
          repetida = current_user.user_cards.exists?(carta: chave)
          current_user.user_cards.create!(carta: chave)
          nova = { carta: Carta.dados(chave), repetida: repetida }
        end
      end
      return render(json: { error: "Nenhuma carta pra abrir ainda." }, status: :unprocessable_entity) unless nova

      render json: nova.merge(resumo.slice(:para_abrir, :faltam))
    end

    def rota
      chave = params[:carta].presence
      if chave && !current_user.user_cards.exists?(carta: chave)
        return render json: { error: "Essa carta não é sua." }, status: :unprocessable_entity
      end

      current_user.update_column(:carta_rota, chave)
      render json: { carta_rota: chave }
    end

    private

    # Coleção agrupada por carta (repetidas contam), na ordem do catálogo
    def resumo
      lavagens = current_user.lavagens_concluidas
      minhas   = current_user.user_cards.group(:carta).pluck(:carta, Arel.sql("COUNT(*)"), Arel.sql("MIN(created_at)"))
                             .to_h { |k, n, em| [k, { qtd: n, desde: em }] }
      cartas = Carta.chaves.map do |k|
        tem = minhas[k]
        Carta.dados(k).merge(tem: tem.present?, qtd: tem ? tem[:qtd] : 0,
                             desde: tem && tem[:desde]&.in_time_zone("America/Sao_Paulo")&.strftime("%d/%m/%Y"))
      end
      {
        cartas: cartas,
        total: Carta.chaves.size,
        na_colecao: minhas.size,
        para_abrir: current_user.cartas_para_abrir(lavagens),
        faltam: current_user.lavagens_pra_proxima_carta(lavagens),
        por_carta: Carta::LAVAGENS_POR_CARTA,
        lavagens: lavagens,
        carta_rota: current_user.carta_da_rota&.dig(:chave),
        # o que o mapa do Agendado precisa pra desenhar o carro (app e site)
        rota: current_user.carta_da_rota&.slice(:nome, :pintura, :modelo_3d)
      }
    end

    # Dentro do app: o token (Bearer) da primeira requisição vira sessão no
    # cookie da WebView. Assim os fetch da página (abrir carta, escolher a da
    # rota) e o recarregar funcionam sem o token. Se a WebView guardou a
    # sessão de outra conta (trocou de login no app), vale a do token.
    def sessao_do_app
      return unless params[:app] == "1"
      token = request.authorization.to_s[/\ABearer (.+)\z/, 1]
      return if token.blank?

      usuario = begin
        Warden::JWTAuth::UserDecoder.new.call(token, :user, nil)
      rescue StandardError
        nil
      end
      return unless usuario

      atual = warden.user(:user)
      return if atual == usuario
      sign_out(:user) if atual
      bypass_sign_in(usuario, scope: :user)
    end

    def ensure_client
      return if current_user&.client?
      if request.format.json?
        render json: { error: "Acesso negado." }, status: :forbidden
      else
        redirect_to root_path
      end
    end
  end
end
