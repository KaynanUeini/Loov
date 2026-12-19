module Internal
  # Gatilho do lembrete da véspera (e do aviso da análise de IA), chamado pelo GitHub Actions
  # (.github/workflows/lembretes-vespera.yml).
  #
  # Herda de ActionController::Base, não de ApplicationController: não tem
  # usuário logado, e os filtros do app (Devise, onboarding de dono) não se
  # aplicam. A proteção é o segredo compartilhado em CRON_SECRET.
  class RemindersController < ActionController::Base
    skip_forgery_protection

    def create
      secret = ENV["CRON_SECRET"].to_s
      return head :service_unavailable if secret.empty?

      token = request.authorization.to_s.delete_prefix("Bearer ").strip
      return head :unauthorized unless ActiveSupport::SecurityUtils.secure_compare(token, secret)

      # Aviso da análise de IA pega carona no mesmo gatilho diário (só faz
      # algo no dia 15 e no último dia do mês). Os workflows do GitHub só são
      # editados pelo site, então um gatilho novo exigiria mexer lá.
      ia = begin
        AiInsightReminders.run!
      rescue => e
        Rails.logger.error("[Internal::Reminders] aviso de IA falhou: #{e.message}")
        { ai_reminders: "erro" }
      end
      vales = begin
        LoyaltyRewardReminders.run!
      rescue => e
        Rails.logger.error("[Internal::Reminders] lembrete de vale falhou: #{e.message}")
        { vales_lembrados: "erro" }
      end
      # Pedidos de "não fui atendido" com o prazo do dono vencido (o card e o
      # painel já resolvem quando alguém olha; aqui é a rede de segurança).
      begin
        NaoAtendido.vencer!
      rescue => e
        Rails.logger.error("[Internal::Reminders] prazo de não atendido falhou: #{e.message}")
      end
      # Foto semanal da grade da Hora Off / Hora Pico: também pega carona no
      # gatilho diário e só grava na primeira passada de cada semana.
      fotos = begin
        { grades_fotografadas: DemandSnapshot.registrar_semana! }
      rescue => e
        Rails.logger.error("[Internal::Reminders] foto da grade falhou: #{e.message}")
        { grades_fotografadas: "erro" }
      end
      lembretes = AppointmentReminders.run!
      # Por último e com tempo contado (no máximo ~15 s): a chuva medida de
      # ontem em cada ponto com lava-rápido (WeatherAPI.com), pro histórico
      # que a análise de IA usa. O que não couber hoje a análise completa.
      chuva = begin
        { chuva_registrada: HistoricoChuva.registrar_ontem! }
      rescue => e
        Rails.logger.error("[Internal::Reminders] histórico de chuva falhou: #{e.message}")
        { chuva_registrada: "erro" }
      end
      render json: lembretes.merge(ia).merge(vales).merge(fotos).merge(chuva)
    end
  end
end
