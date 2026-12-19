# Histórico de chuva por dia e por ponto (~1 km), pra análise de IA saber
# quantos dias choveu nos últimos 30. Vem da WeatherAPI.com: o histórico do
# dia anterior (gatilho diário) e o total do dia da previsão. Tabela nova,
# não mexe em nada que já existe.
class CreateChuvaDiaria < ActiveRecord::Migration[7.1]
  def change
    create_table :chuva_diaria do |t|
      t.decimal :latitude,  precision: 6, scale: 2, null: false
      t.decimal :longitude, precision: 6, scale: 2, null: false
      t.date    :data,      null: false
      t.decimal :chuva_mm,  precision: 6, scale: 1, null: false, default: 0
      # "historico" (medido) vale mais que "previsao" e não é sobrescrito por ela.
      t.string  :fonte,     null: false, default: "previsao"
      t.timestamps
    end
    add_index :chuva_diaria, [:latitude, :longitude, :data], unique: true, name: "index_chuva_diaria_no_ponto_e_dia"
  end
end
