ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "ostruct"
require "minitest/mock"

# ── Stripe falso ────────────────────────────────────────────────────────────
# Nenhum teste fala com o Stripe de verdade. O StripeFake registra cada
# chamada (com a chave de idempotência) e devolve objetos no formato que o
# código lê. Cada teste pode trocar o status devolvido na criação.
module StripeFake
  class << self
    attr_accessor :calls, :status_criacao, :falhar_em, :intents

    def reset!
      self.calls = []
      self.status_criacao = "requires_capture"
      self.falhar_em = []
      self.intents = {}
    end

    def registra(metodo, *args, **kw)
      calls << [metodo, args, kw]
      raise Stripe::APIConnectionError, "falha simulada em #{metodo}" if falhar_em.include?(metodo)
    end

    def chamadas(metodo)
      calls.select { |c| c[0] == metodo }
    end

    def novo_intent(status, extra = {})
      id = "pi_teste_#{SecureRandom.hex(6)}"
      intents[id] = OpenStruct.new({ id: id, status: status, client_secret: "#{id}_secret", latest_charge: nil,
                                     amount: extra[:amount], currency: "brl", next_action: nil }.merge(extra))
    end
  end
  reset!

  # Substitui os métodos do StripeService no ambiente de teste.
  module Servico
    def capture(id, **kw)
      StripeFake.registra(:capture, id, **kw)
      i = StripeFake.intents[id]
      i.status = "succeeded" if i
      i || OpenStruct.new(id: id, status: "succeeded")
    end

    def cancel(id, **kw)
      StripeFake.registra(:cancel, id, **kw)
      i = StripeFake.intents[id]
      i.status = "canceled" if i
      i || OpenStruct.new(id: id, status: "canceled")
    end

    def refund(id, **kw)
      StripeFake.registra(:refund, id, **kw)
      OpenStruct.new(id: "re_teste")
    end

    def retrieve(id)
      StripeFake.registra(:retrieve, id)
      StripeFake.intents[id] || OpenStruct.new(id: id, status: "requires_capture")
    end

    def create_payment_intent(amount_cents:, idempotency_key: nil, **kw)
      StripeFake.registra(:create_payment_intent, amount_cents, idempotency_key: idempotency_key)
      StripeFake.novo_intent(StripeFake.status_criacao, amount: amount_cents)
    end

    def create_pix_intent(amount_cents:, idempotency_key: nil, **kw)
      StripeFake.registra(:create_pix_intent, amount_cents, idempotency_key: idempotency_key)
      qr = OpenStruct.new(data: "00020126pix#{SecureRandom.hex(4)}", image_url_png: "https://example.test/qr.png")
      StripeFake.novo_intent("requires_action", amount: amount_cents,
                             next_action: OpenStruct.new(pix_display_qr_code: qr))
    end
  end
end
StripeService.prepend(StripeFake::Servico)

# O cliente "já tem" Customer no Stripe: nada de chamada de rede.
module StripeFake
  module Cliente
    def stripe_customer!
      update_columns(stripe_customer_id: "cus_teste") if stripe_customer_id.blank?
      OpenStruct.new(id: stripe_customer_id)
    end
  end
end
User.prepend(StripeFake::Cliente)

# Push e e-mail não saem nos testes.
class ExpoPushNotifier
  def notify_user(*) = true
end

module ActiveSupport
  class TestCase
    # Sem paralelismo: os testes de concorrência abrem threads próprias.
    parallelize(workers: 1)

    setup do
      StripeFake.reset!
      ActionMailer::Base.deliveries.clear
      # A lista guardada 30 s na memória não passa de um teste pro outro.
      CarWashesController::LISTA_GUARDADA.clear
    end

    # ── Dados de teste ──────────────────────────────────────────────────────
    def cria_usuario(role: "client", **attrs)
      @seq_usuario = (@seq_usuario || 0) + 1
      User.create!({
        email: "u#{@seq_usuario}-#{SecureRandom.hex(3)}@teste.loov",
        password: "senha12345", password_confirmation: "senha12345",
        role: role, full_name: "Cliente Teste", phone: "11987654321"
      }.merge(attrs))
    end

    # Lava-rápido aberto todos os dias de abre..fecha (horas cheias).
    def cria_lava_rapido(capacidade: 2, abre: 0, fecha: 23, dono: nil, **attrs)
      dono ||= cria_usuario(role: "owner", full_name: "Dono Teste")
      cw = CarWash.create!({ user: dono, name: "Lava Teste #{SecureRandom.hex(2)}", address: "Rua Teste, 1",
                             capacity_per_slot: capacidade, latitude: -23.55, longitude: -46.63 }.merge(attrs))
      (0..6).each do |d|
        cw.operating_hours.create!(day_of_week: d, opens_at: format("%02d:00", abre), closes_at: format("%02d:59", fecha))
      end
      cw
    end

    def cria_servico(cw, titulo: "Lavagem Simples", duracao: 30, preco: 50, categoria: nil)
      cw.services.create!(title: titulo, duration: duracao, price: preco, category: categoria)
    end

    def cria_agendamento(cw, servico, usuario, quando, status: "confirmed", tipo: "regular", **attrs)
      a = Appointment.new({ car_wash: cw, service: servico, user: usuario, scheduled_at: quando,
                            status: status, appointment_type: tipo }.merge(attrs))
      a.skip_capacity_check = true
      a.save!(validate: false)
      a
    end
  end
end

module ActionDispatch
  class IntegrationTest
    include Devise::Test::IntegrationHelpers

    def json
      JSON.parse(response.body)
    end
  end
end
