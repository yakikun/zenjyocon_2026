# frozen_string_literal: true
require 'json'
require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative '../data'
require_relative 'contract'

root = File.expand_path('..', __dir__)
if ARGV.length != 3
  abort 'usage: ruby submission/demo_from_images.rb NEW_OUTPUT_DIR SKY_IMAGE PLANT_IMAGE'
end

out, sky_image, plant_image = ARGV
abort 'output exists; choose a new directory' if File.exist?(out)
abort "sky image not found: #{sky_image}" unless File.file?(sky_image)
abort "plant image not found: #{plant_image}" unless File.file?(plant_image)

python_bin = ENV.fetch(
  'PYTHON_BIN',
  File.executable?('/home/smartlib/kishoucon/.venv/bin/python') ? '/home/smartlib/kishoucon/.venv/bin/python' : 'python3'
)
extractor = File.join(root, 'extract_dual_features.py')
sample_id = File.basename(sky_image, '.*')

hum_model, hum_payload = HumidityData.load_model(File.join(root, 'models/humidity_mlp.json'))
rain_model, rain_payload = HumidityData.load_model(File.join(root, 'models/rain_mlp.json'))

row = nil
Dir.mktmpdir('sky_demo_img') do |dir|
  csv_path = File.join(dir, 'features.csv')
  _, err, status = Open3.capture3(python_bin, extractor, sample_id, sky_image, plant_image, csv_path)
  abort "feature extraction failed: #{err}" unless status.success?
  _, rows = HumidityData.read(csv_path, feature_names: hum_payload['feature_names'])
  row = rows.first
end

x_hum = HumidityData.transform([row], hum_payload['feature_mean'], hum_payload['feature_std']).first[:x]
x_rain = HumidityData.transform([row], rain_payload['feature_mean'], rain_payload['feature_std']).first[:x]

pred_humidity = hum_model.predict_percent(x_hum)
pred_rain_prob = rain_model.predict_percent(x_rain)

prediction = {
  sample_id: sample_id,
  sky_image: sky_image,
  plant_image: plant_image,
  predicted_future_humidity_pct: pred_humidity.round(2),
  predicted_rain_probability_pct: pred_rain_prob.round(2),
  will_rain_1h: pred_rain_prob >= 50.0,
  input: 'live ResNet18 features extracted from sky + plant photos'
}

now = Time.now.utc
observation = {
  'device_id' => 'kiku-pot-01',
  'observed_at' => now.iso8601
}
# Slide 6 demo rule: hold watering when predicted 1h rain probability >= 50%
decision = IrrigationContract.evaluate(
  observation,
  predicted_humidity_pct: pred_humidity,
  predicted_rain_probability_pct: pred_rain_prob,
  humidity_threshold_pct: 101.0,
  rain_threshold_pct: 50.0,
  now: now
)

FileUtils.mkdir_p(out)
{ 'prediction' => prediction, 'observation_meta' => observation, 'device_dry_run' => decision }.each do |name, value|
  File.write(File.join(out, "#{name}.json"), JSON.pretty_generate(value))
end

puts JSON.pretty_generate(
  prediction: prediction,
  device_dry_run: decision,
  note: 'Live photo feature extraction -> Pure-Ruby AI humidity + rain prediction -> Irrigation decision.'
)
