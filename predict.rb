# frozen_string_literal: true
require_relative 'data'

raise ArgumentError, 'ruby predict.rb MODEL_JSON FEATURES_CSV' unless ARGV.length == 2

model, payload = HumidityData.load_model(ARGV[0])
expected = payload['feature_names']
headers = CSV.open(ARGV[1], 'r', encoding: 'bom|utf-8', &:readline) || []

sky_names = expected.select { |n| n.start_with?('sky_') }
plain_sky_names = sky_names.map { |n| n.sub(/\Asky_/, '') }

if (expected - headers).empty?
  _, rows = HumidityData.read(ARGV[1], feature_names: expected)
  mode = 'dual_view'
elsif !sky_names.empty? && (sky_names - headers).empty? && (headers & expected.reject { |n| n.start_with?('sky_') }).empty?
  _, rows = HumidityData.read(ARGV[1], feature_names: sky_names)
  rows = rows.map do |r|
    by_name = sky_names.zip(r[:x]).to_h
    full_x = expected.each_with_index.map { |name, idx| by_name.fetch(name, payload['feature_mean'][idx]) }
    r.merge(x: full_x)
  end
  mode = 'sky_only_dummy_plant'
elsif !plain_sky_names.empty? && (plain_sky_names - headers).empty? && (headers & expected).empty?
  _, rows = HumidityData.read(ARGV[1], feature_names: plain_sky_names)
  rows = rows.map do |r|
    by_name = plain_sky_names.zip(r[:x]).map { |k, v| ["sky_#{k}", v] }.to_h
    full_x = expected.each_with_index.map { |name, idx| by_name.fetch(name, payload['feature_mean'][idx]) }
    r.merge(x: full_x)
  end
  mode = 'sky_only_dummy_plant'
else
  _, rows = HumidityData.read(ARGV[1], feature_names: expected)
  mode = 'dual_view'
end

rows = HumidityData.transform(rows, payload['feature_mean'], payload['feature_std'])
rows.each do |r|
  puts JSON.generate(sample_id: r[:id], predicted_percent: model.predict_percent(r[:x]), mode: mode)
end
