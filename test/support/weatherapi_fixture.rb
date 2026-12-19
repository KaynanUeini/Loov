# Resposta da WeatherAPI.com (forecast.json) no formato documentado, só com os
# campos que a Loov lê. Usada pelos testes do painel, da previsão e da Hora Off.
module WeatherapiFixture
  def weatherapi_json(chuva_hoje: 70, chuva_amanha: 85, chuva_depois: 5, temp: 26.6, codigo: 1003, dia: 1)
    datas = %w[2026-12-18 2026-12-19 2026-12-20]
    chances = [chuva_hoje, chuva_amanha, chuva_depois]
    {
      "location" => { "name" => "Sao Paulo", "tz_id" => "America/Sao_Paulo", "localtime" => "2026-12-18 13:10" },
      "current"  => { "temp_c" => temp, "is_day" => dia, "condition" => { "text" => "Partly cloudy", "code" => codigo } },
      "forecast" => { "forecastday" => datas.each_with_index.map do |data, i|
        { "date" => data,
          "day"  => { "maxtemp_c" => [30.2, 22.4, 29.0][i], "mintemp_c" => [19.0, 17.0, 18.0][i],
                      "daily_chance_of_rain" => chances[i], "totalprecip_mm" => [3.2, 12.5, 0.0][i], "condition" => { "code" => [1003, 1189, 1000][i] } },
          "hour" => (0..23).map { |h| { "time" => format("%s %02d:00", data, h), "chance_of_rain" => (i.zero? && h.between?(16, 18)) ? 70 : 10 } } }
      end }
    }
  end

  # history.json de um dia: só o total de chuva medido.
  def weatherapi_historico_json(data, mm)
    { "forecast" => { "forecastday" => [{ "date" => data.to_s, "day" => { "totalprecip_mm" => mm } }] } }
  end
end
