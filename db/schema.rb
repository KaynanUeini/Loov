# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[7.1].define(version: 2026_12_26_010000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "plpgsql"

  create_table "ai_insight_runs", force: :cascade do |t|
    t.bigint "ai_insight_id"
    t.bigint "car_wash_id", null: false
    t.string "status", null: false
    t.string "model"
    t.string "cycle_type"
    t.boolean "is_crisis_mode", default: false, null: false
    t.text "owner_input"
    t.text "prompt"
    t.text "raw_response"
    t.jsonb "parsed_content"
    t.boolean "parse_ok", default: false, null: false
    t.text "parse_error"
    t.integer "input_tokens"
    t.integer "output_tokens"
    t.integer "latency_ms"
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ai_insight_id"], name: "index_ai_insight_runs_on_ai_insight_id"
    t.index ["car_wash_id", "created_at"], name: "index_ai_insight_runs_on_car_wash_id_and_created_at"
    t.index ["car_wash_id"], name: "index_ai_insight_runs_on_car_wash_id"
    t.index ["created_at"], name: "index_ai_insight_runs_on_created_at"
    t.index ["status"], name: "index_ai_insight_runs_on_status"
  end

  create_table "ai_insights", force: :cascade do |t|
    t.bigint "car_wash_id", null: false
    t.string "insight_type"
    t.text "content"
    t.datetime "generated_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "owner_input"
    t.datetime "owner_input_at"
    t.text "previous_inputs"
    t.string "status", default: "ready", null: false
    t.text "error_message"
    t.index ["car_wash_id"], name: "index_ai_insights_on_car_wash_id"
  end

  create_table "appointments", force: :cascade do |t|
    t.bigint "user_id"
    t.bigint "car_wash_id", null: false
    t.bigint "service_id", null: false
    t.datetime "scheduled_at"
    t.string "status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "duration"
    t.string "payment_intent_client_secret"
    t.decimal "price_override", precision: 10, scale: 2
    t.boolean "walk_in", default: false, null: false
    t.string "walk_in_name"
    t.string "appointment_type", default: "regular", null: false
    t.datetime "acceptance_expires_at"
    t.decimal "prepayment_amount", precision: 10, scale: 2
    t.string "stripe_payment_intent_id"
    t.decimal "commission_amount", precision: 10, scale: 2
    t.integer "cancelled_by_id"
    t.string "cancellation_reason"
    t.string "cancelled_by_role"
    t.datetime "attended_at"
    t.datetime "reminder_sent_at"
    t.decimal "reward_discount", precision: 10, scale: 2
    t.decimal "preco_tabela", precision: 10, scale: 2
    t.decimal "preco_dinamico", precision: 10, scale: 2
    t.string "preco_tipo"
    t.datetime "acceptance_seen_at"
    t.string "metodo_pagamento", default: "cartao", null: false
    t.text "pix_codigo"
    t.string "pix_qr_url"
    t.string "idempotency_key"
    t.string "vehicle_plate"
    t.string "vehicle_model"
    t.datetime "confirmado_em"
    t.string "correcao_motivo"
    t.datetime "correcao_em"
    t.bigint "correcao_por_id"
    t.decimal "taxa_pagamento", precision: 10, scale: 2
    t.boolean "taxa_pagamento_real", default: false, null: false
    t.index ["acceptance_expires_at"], name: "index_appointments_on_acceptance_expires_at"
    t.index ["appointment_type"], name: "index_appointments_on_appointment_type"
    t.index ["attended_at"], name: "index_appointments_on_attended_at"
    t.index ["cancelled_by_id"], name: "index_appointments_on_cancelled_by_id"
    t.index ["car_wash_id", "scheduled_at", "status"], name: "idx_appointments_overlap_check"
    t.index ["car_wash_id"], name: "index_appointments_on_car_wash_id"
    t.index ["service_id"], name: "index_appointments_on_service_id"
    t.index ["stripe_payment_intent_id"], name: "index_appointments_on_stripe_payment_intent_id", unique: true, where: "(stripe_payment_intent_id IS NOT NULL)"
    t.index ["user_id", "idempotency_key"], name: "index_appointments_on_user_and_idempotency_key", unique: true, where: "(idempotency_key IS NOT NULL)"
    t.index ["user_id"], name: "index_appointments_on_user_id"
  end

  create_table "attendant_activities", force: :cascade do |t|
    t.bigint "car_wash_id", null: false
    t.bigint "attendant_id", null: false
    t.string "action", null: false
    t.string "title"
    t.text "body"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "items"
    t.index ["attendant_id"], name: "index_attendant_activities_on_attendant_id"
    t.index ["car_wash_id", "created_at"], name: "index_attendant_activities_on_car_wash_id_and_created_at"
    t.index ["car_wash_id"], name: "index_attendant_activities_on_car_wash_id"
  end

  create_table "attendant_invitations", force: :cascade do |t|
    t.integer "car_wash_id"
    t.integer "inviter_id"
    t.integer "attendant_id"
    t.string "email"
    t.string "token"
    t.string "status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "expires_at"
    t.datetime "used_at"
  end

  create_table "car_wash_closures", force: :cascade do |t|
    t.bigint "car_wash_id", null: false
    t.date "start_date"
    t.date "end_date"
    t.string "reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["car_wash_id"], name: "index_car_wash_closures_on_car_wash_id"
  end

  create_table "car_washes", force: :cascade do |t|
    t.string "name"
    t.string "address"
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "latitude"
    t.decimal "longitude"
    t.integer "capacity_per_slot", default: 2, null: false
    t.string "cep"
    t.string "logradouro"
    t.string "bairro"
    t.string "cidade"
    t.string "uf"
    t.string "numero"
    t.integer "num_employees"
    t.datetime "paused_until"
    t.datetime "paused_at"
    t.integer "last_minute_pct", default: 0, null: false
    t.boolean "vehicle_check_enabled", default: false, null: false
    t.string "vehicle_check_mode", default: "choose", null: false
    t.boolean "vehicle_check_skippable", default: true, null: false
    t.boolean "hora_off_enabled", default: false, null: false
    t.boolean "hora_pico_enabled", default: false, null: false
    t.boolean "hora_off_chuva_enabled", default: true, null: false
    t.integer "hora_off_desconto_max", default: 25, null: false
    t.integer "margem_minima", default: 35, null: false
    t.integer "hora_pico_pct", default: 15, null: false
    t.decimal "custo_lavagem", precision: 8, scale: 2
    t.integer "taxas_venda_pct", default: 10, null: false
    t.jsonb "custo_lavagem_calc", default: {}, null: false
    t.string "logo_key"
    t.string "capa_key"
    t.string "cor_marca"
    t.boolean "active", default: true, null: false
    t.index ["active"], name: "index_car_washes_on_active"
    t.index ["user_id"], name: "index_car_washes_on_user_id"
  end

  create_table "chuva_diaria", force: :cascade do |t|
    t.decimal "latitude", precision: 6, scale: 2, null: false
    t.decimal "longitude", precision: 6, scale: 2, null: false
    t.date "data", null: false
    t.decimal "chuva_mm", precision: 6, scale: 1, default: "0.0", null: false
    t.string "fonte", default: "previsao", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["latitude", "longitude", "data"], name: "index_chuva_diaria_no_ponto_e_dia", unique: true
  end

  create_table "custom_cost_lines", force: :cascade do |t|
    t.bigint "monthly_cost_id", null: false
    t.string "name", null: false
    t.decimal "amount", precision: 12, scale: 2, default: "0.0", null: false
    t.string "cost_type", null: false
    t.integer "position", default: 0
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["monthly_cost_id", "cost_type"], name: "index_custom_cost_lines_on_monthly_cost_id_and_cost_type"
    t.index ["monthly_cost_id"], name: "index_custom_cost_lines_on_monthly_cost_id"
  end

  create_table "demand_cells", force: :cascade do |t|
    t.bigint "car_wash_id", null: false
    t.integer "dia", null: false
    t.string "faixa", null: false
    t.string "nivel", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["car_wash_id", "dia", "faixa"], name: "index_demand_cells_on_car_wash_id_and_dia_and_faixa", unique: true
    t.index ["car_wash_id"], name: "index_demand_cells_on_car_wash_id"
  end

  create_table "demand_snapshots", force: :cascade do |t|
    t.bigint "car_wash_id", null: false
    t.date "semana", null: false
    t.jsonb "grade", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["car_wash_id", "semana"], name: "index_demand_snapshots_on_car_wash_id_and_semana", unique: true
    t.index ["car_wash_id"], name: "index_demand_snapshots_on_car_wash_id"
  end

  create_table "favorite_car_washes", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "car_wash_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["car_wash_id"], name: "index_favorite_car_washes_on_car_wash_id"
    t.index ["user_id", "car_wash_id"], name: "index_favorite_car_washes_on_user_id_and_car_wash_id", unique: true
    t.index ["user_id"], name: "index_favorite_car_washes_on_user_id"
  end

  create_table "loyalty_programs", force: :cascade do |t|
    t.bigint "car_wash_id", null: false
    t.integer "visits_required", default: 5, null: false
    t.string "reward_description", default: "Serviço gratuito", null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "reward_type", default: "gift", null: false
    t.decimal "reward_value", precision: 10, scale: 2
    t.bigint "reward_service_id"
    t.integer "valid_days", default: 45, null: false
    t.index ["car_wash_id"], name: "index_loyalty_programs_on_car_wash_id"
  end

  create_table "loyalty_rewards", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "car_wash_id", null: false
    t.bigint "earned_appointment_id", null: false
    t.bigint "appointment_id"
    t.string "reward_type", null: false
    t.decimal "reward_value", precision: 10, scale: 2
    t.bigint "reward_service_id"
    t.string "reward_service_title"
    t.string "description", null: false
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "reminder_sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["appointment_id"], name: "index_loyalty_rewards_on_appointment_id"
    t.index ["car_wash_id"], name: "index_loyalty_rewards_on_car_wash_id"
    t.index ["earned_appointment_id"], name: "index_loyalty_rewards_on_earned_appointment_id", unique: true
    t.index ["user_id", "car_wash_id", "used_at"], name: "index_loyalty_rewards_on_user_id_and_car_wash_id_and_used_at"
    t.index ["user_id"], name: "index_loyalty_rewards_on_user_id"
  end

  create_table "monthly_costs", force: :cascade do |t|
    t.bigint "car_wash_id", null: false
    t.integer "year"
    t.integer "month"
    t.decimal "rent"
    t.decimal "salaries"
    t.decimal "utilities"
    t.decimal "products"
    t.decimal "maintenance"
    t.decimal "other_fixed"
    t.decimal "other_variable"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "water", precision: 12, scale: 2, default: "0.0"
    t.decimal "electricity", precision: 12, scale: 2, default: "0.0"
    t.index ["car_wash_id"], name: "index_monthly_costs_on_car_wash_id"
  end

  create_table "nao_atendidos", force: :cascade do |t|
    t.bigint "appointment_id", null: false
    t.bigint "user_id", null: false
    t.bigint "car_wash_id", null: false
    t.text "relato"
    t.string "status", default: "aguardando", null: false
    t.datetime "prazo_em", null: false
    t.text "resposta_dono"
    t.bigint "respondido_por_id"
    t.datetime "respondido_em"
    t.bigint "decidido_por_id"
    t.datetime "decidido_em"
    t.decimal "valor", precision: 10, scale: 2
    t.string "estorno"
    t.datetime "contado_em"
    t.bigint "support_ticket_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["appointment_id"], name: "index_nao_atendidos_on_appointment_id", unique: true
    t.index ["car_wash_id", "contado_em"], name: "index_nao_atendidos_on_car_wash_id_and_contado_em"
    t.index ["car_wash_id"], name: "index_nao_atendidos_on_car_wash_id"
    t.index ["status", "prazo_em"], name: "index_nao_atendidos_on_status_and_prazo_em"
    t.index ["support_ticket_id"], name: "index_nao_atendidos_on_support_ticket_id"
    t.index ["user_id"], name: "index_nao_atendidos_on_user_id"
  end

  create_table "notification_reads", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "key", null: false
    t.datetime "read_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "key"], name: "index_notification_reads_on_user_id_and_key", unique: true
    t.index ["user_id"], name: "index_notification_reads_on_user_id"
  end

  create_table "operating_hours", force: :cascade do |t|
    t.bigint "car_wash_id", null: false
    t.integer "day_of_week"
    t.time "opens_at"
    t.time "closes_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "capacity"
    t.index ["car_wash_id"], name: "index_operating_hours_on_car_wash_id"
  end

  create_table "outreach_leads", force: :cascade do |t|
    t.string "name", null: false
    t.string "phone"
    t.string "email"
    t.text "address"
    t.string "bairro"
    t.string "cidade", default: "Osasco"
    t.decimal "rating", precision: 3, scale: 1
    t.text "reviews_sample"
    t.text "notes"
    t.string "status", default: "novo", null: false
    t.datetime "last_contact_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["phone"], name: "index_outreach_leads_on_phone", unique: true, where: "(phone IS NOT NULL)"
    t.index ["status"], name: "index_outreach_leads_on_status"
  end

  create_table "outreach_meetings", force: :cascade do |t|
    t.bigint "lead_id", null: false
    t.datetime "scheduled_at", null: false
    t.string "kind", default: "video"
    t.string "status", default: "agendado"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lead_id"], name: "index_outreach_meetings_on_lead_id"
  end

  create_table "outreach_messages", force: :cascade do |t|
    t.bigint "lead_id", null: false
    t.text "body", null: false
    t.string "channel", default: "whatsapp", null: false
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lead_id"], name: "index_outreach_messages_on_lead_id"
  end

  create_table "owner_messages", force: :cascade do |t|
    t.bigint "car_wash_id", null: false
    t.bigint "sender_id", null: false
    t.bigint "recipient_id"
    t.string "body", null: false
    t.string "target", default: "all", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["car_wash_id", "created_at"], name: "index_owner_messages_on_car_wash_id_and_created_at"
    t.index ["car_wash_id"], name: "index_owner_messages_on_car_wash_id"
    t.index ["recipient_id", "created_at"], name: "index_owner_messages_on_recipient_id_and_created_at"
    t.index ["recipient_id"], name: "index_owner_messages_on_recipient_id"
    t.index ["sender_id"], name: "index_owner_messages_on_sender_id"
  end

  create_table "payments", force: :cascade do |t|
    t.bigint "appointment_id", null: false
    t.decimal "amount"
    t.string "stripe_payment_id"
    t.string "status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "stripe_charge_id"
    t.index ["appointment_id"], name: "index_payments_on_appointment_id"
  end

  create_table "pending_changes", force: :cascade do |t|
    t.integer "car_wash_id"
    t.integer "attendant_id"
    t.string "change_type"
    t.text "payload"
    t.string "status"
    t.string "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "push_tokens", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token", null: false
    t.string "platform"
    t.datetime "last_seen_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token"], name: "index_push_tokens_on_token", unique: true
    t.index ["user_id"], name: "index_push_tokens_on_user_id"
  end

  create_table "reviews", force: :cascade do |t|
    t.bigint "appointment_id", null: false
    t.bigint "car_wash_id", null: false
    t.bigint "user_id", null: false
    t.integer "rating"
    t.string "tags"
    t.text "comment"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["appointment_id"], name: "index_reviews_on_appointment_id"
    t.index ["car_wash_id"], name: "index_reviews_on_car_wash_id"
    t.index ["user_id"], name: "index_reviews_on_user_id"
  end

  create_table "services", force: :cascade do |t|
    t.string "title"
    t.text "description"
    t.decimal "price"
    t.integer "duration"
    t.bigint "car_wash_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "category"
    t.decimal "last_minute_price"
    t.integer "last_minute_pct", default: 0, null: false
    t.boolean "hora_off_incluido"
    t.index ["car_wash_id"], name: "index_services_on_car_wash_id"
  end

  create_table "stripe_eventos", force: :cascade do |t|
    t.string "event_id", null: false
    t.string "tipo"
    t.string "payment_intent_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_stripe_eventos_on_event_id", unique: true
  end

  create_table "support_ticket_messages", force: :cascade do |t|
    t.bigint "support_ticket_id", null: false
    t.bigint "user_id", null: false
    t.text "body", null: false
    t.boolean "from_admin", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["support_ticket_id"], name: "index_support_ticket_messages_on_support_ticket_id"
    t.index ["user_id"], name: "index_support_ticket_messages_on_user_id"
  end

  create_table "support_tickets", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "car_wash_id"
    t.string "category", null: false
    t.text "description", null: false
    t.string "status", default: "open", null: false
    t.text "admin_reply"
    t.datetime "replied_at"
    t.datetime "resolved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "agent_draft"
    t.datetime "agent_drafted_at"
    t.boolean "agent_sent", default: false, null: false
    t.index ["car_wash_id"], name: "index_support_tickets_on_car_wash_id"
    t.index ["status"], name: "index_support_tickets_on_status"
    t.index ["user_id"], name: "index_support_tickets_on_user_id"
  end

  create_table "user_cards", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "carta", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "carta"], name: "index_user_cards_on_user_id_and_carta"
    t.index ["user_id"], name: "index_user_cards_on_user_id"
  end

  create_table "user_vehicles", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "model", null: false
    t.string "plate", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "plate"], name: "index_user_vehicles_on_user_id_and_plate", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.string "role", default: "client", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "full_name"
    t.string "phone"
    t.string "cpf"
    t.string "vehicle_model"
    t.string "stripe_customer_id"
    t.string "stripe_payment_method_id"
    t.string "stripe_card_last4"
    t.string "stripe_card_brand"
    t.datetime "blocked_at"
    t.string "vehicle_plate"
    t.string "stripe_card_holder"
    t.integer "stripe_card_exp_month"
    t.integer "stripe_card_exp_year"
    t.string "carta_rota"
    t.integer "lavagens_bonus", default: 0, null: false
    t.index ["blocked_at"], name: "index_users_on_blocked_at"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["stripe_customer_id"], name: "index_users_on_stripe_customer_id", unique: true, where: "(stripe_customer_id IS NOT NULL)"
  end

  create_table "vehicle_checks", force: :cascade do |t|
    t.bigint "car_wash_id", null: false
    t.bigint "appointment_id", null: false
    t.bigint "recorded_by_id", null: false
    t.string "plate"
    t.string "vehicle_model"
    t.string "mode", null: false
    t.jsonb "photos", default: [], null: false
    t.jsonb "marks", default: [], null: false
    t.text "notes"
    t.datetime "recorded_at", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["appointment_id"], name: "index_vehicle_checks_on_appointment_id", unique: true
    t.index ["car_wash_id", "plate"], name: "index_vehicle_checks_on_car_wash_id_and_plate"
    t.index ["car_wash_id"], name: "index_vehicle_checks_on_car_wash_id"
    t.index ["expires_at"], name: "index_vehicle_checks_on_expires_at"
    t.index ["recorded_by_id"], name: "index_vehicle_checks_on_recorded_by_id"
  end

  add_foreign_key "ai_insight_runs", "ai_insights"
  add_foreign_key "ai_insight_runs", "car_washes"
  add_foreign_key "ai_insights", "car_washes"
  add_foreign_key "appointments", "car_washes"
  add_foreign_key "appointments", "services"
  add_foreign_key "appointments", "users"
  add_foreign_key "attendant_activities", "car_washes"
  add_foreign_key "attendant_activities", "users", column: "attendant_id"
  add_foreign_key "car_wash_closures", "car_washes"
  add_foreign_key "car_washes", "users"
  add_foreign_key "custom_cost_lines", "monthly_costs"
  add_foreign_key "demand_cells", "car_washes"
  add_foreign_key "demand_snapshots", "car_washes"
  add_foreign_key "favorite_car_washes", "car_washes"
  add_foreign_key "favorite_car_washes", "users"
  add_foreign_key "loyalty_programs", "car_washes"
  add_foreign_key "loyalty_rewards", "car_washes"
  add_foreign_key "loyalty_rewards", "users"
  add_foreign_key "monthly_costs", "car_washes"
  add_foreign_key "nao_atendidos", "appointments"
  add_foreign_key "nao_atendidos", "car_washes"
  add_foreign_key "nao_atendidos", "support_tickets"
  add_foreign_key "nao_atendidos", "users"
  add_foreign_key "notification_reads", "users"
  add_foreign_key "operating_hours", "car_washes"
  add_foreign_key "outreach_meetings", "outreach_leads", column: "lead_id"
  add_foreign_key "outreach_messages", "outreach_leads", column: "lead_id"
  add_foreign_key "owner_messages", "car_washes"
  add_foreign_key "owner_messages", "users", column: "recipient_id"
  add_foreign_key "owner_messages", "users", column: "sender_id"
  add_foreign_key "payments", "appointments"
  add_foreign_key "push_tokens", "users"
  add_foreign_key "reviews", "appointments"
  add_foreign_key "reviews", "car_washes"
  add_foreign_key "reviews", "users"
  add_foreign_key "services", "car_washes"
  add_foreign_key "support_ticket_messages", "support_tickets"
  add_foreign_key "support_ticket_messages", "users"
  add_foreign_key "support_tickets", "car_washes"
  add_foreign_key "support_tickets", "users"
  add_foreign_key "user_cards", "users"
  add_foreign_key "user_vehicles", "users"
  add_foreign_key "vehicle_checks", "appointments"
  add_foreign_key "vehicle_checks", "car_washes"
  add_foreign_key "vehicle_checks", "users", column: "recorded_by_id"
end
