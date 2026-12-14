# frozen_string_literal: true
require 'json'
require 'fileutils'
require_relative '../data'
require_relative 'contract'

root = File.expand_path('..', __dir__)
out = ARGV.fetch(0) { abort 'usage: ruby submission/demo.rb NEW_OUTPUT_DIR [SAMPLE_ID]' }
abort 'output exists; choose a new directory' if File.exist?(out)
target_id = ARGV[1]

hum_model, hum_payload = HumidityData.load_model(File.join(root, 'models/humidity_mlp.json'))
rain_model, rain_payload = HumidityData.load_model(File.join(root, 'models/rain_mlp.json'))

_, hum_rows = HumidityData.read(File.join(root, 'data/sky_compact_features.csv'), training: true)
_, rain_rows = HumidityData.read(File.join(root, 'data/sky_rain_features.csv'), training: true, target_col: 'rain_pct')

row = target_id ? hum_rows.find { |r| r[:id] == target_id } : hum_rows.find { |r| r[:id] == 'dual_20261022_0800' } || hum_rows.find { |r| r[:split] == 'diagnostic' }
abort "sample not found: #{target_id}" unless row
rain_row = rain_rows.find { |r| r[:id] == row[:id] }

x_hum = HumidityData.transform([row], hum_payload['feature_mean'], hum_payload['feature_std']).first[:x]
x_rain = HumidityData.transform([rain_row], rain_payload['feature_mean'], rain_payload['feature_std']).first[:x]

pred_humidity = hum_model.predict_percent(x_hum)
pred_rain_prob = rain_model.predict_percent(x_rain)
will_rain = pred_rain_prob >= 50.0

prediction = {
  sample_id: row[:id],
  predicted_future_humidity_pct: pred_humidity.round(2),
  reference_jma_humidity_pct: row[:y],
  predicted_rain_probability_pct: pred_rain_prob.round(2),
  will_rain_1h: will_rain,
  reference_jma_rain_1h: rain_row[:y] >= 50.0,
  input: '32 precomputed dual-view (sky + plant) image-summary features'
}

now = Time.now.utc
observation = {
  'device_id' => 'kiku-pot-01',
  'observed_at' => now.iso8601
}
decision = IrrigationContract.evaluate(
  observation,
  predicted_humidity_pct: pred_humidity,
  predicted_rain_probability_pct: pred_rain_prob,
  now: now
)

FileUtils.mkdir_p(out)
{ 'prediction' => prediction, 'observation_meta' => observation, 'device_dry_run' => decision }.each do |name, value|
  File.write(File.join(out, "#{name}.json"), JSON.pretty_generate(value))
end

puts JSON.pretty_generate(
  prediction: prediction,
  device_dry_run: decision,
  note: 'Camera-only AI humidity + rain prediction integrated with dry-run irrigation decision (no soil sensor required).'
)
