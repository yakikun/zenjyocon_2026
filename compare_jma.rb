# frozen_string_literal: true
require 'json'
require_relative 'data'
require_relative 'jma_amedas'

root = __dir__
station_id = ARGV[0] || JmaAmedas::KASAMA_STATION_ID

model, payload = HumidityData.load_model(File.join(root, 'models/humidity_mlp.json'))
_, rows = HumidityData.read(File.join(root, 'data/sky_compact_features.csv'), training: true)
latest_row = rows.reverse.find { |r| r[:split] == 'diagnostic' } || rows.last
x = HumidityData.transform([latest_row], payload['feature_mean'], payload['feature_std']).first[:x]
predicted_humidity = model.predict_percent(x)

jma_obs = JmaAmedas.latest(station_id: station_id)

puts JSON.pretty_generate(
  sky_prediction: {
    sample_id: latest_row[:id],
    predicted_future_humidity_pct: predicted_humidity.round(2),
    reference_jma_humidity_pct: latest_row[:y]
  },
  jma_live_observation: jma_obs
)
