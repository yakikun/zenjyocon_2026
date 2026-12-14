# frozen_string_literal: true
require 'json'
require 'net/http'
require 'time'
require 'uri'

module JmaAmedas
  BASE_URL = 'https://www.jma.go.jp/bosai/amedas/data'
  KASAMA_STATION_ID = '40191'

  module_function

  def fetch_json(url, timeout: 10)
    uri = URI(url)
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: timeout, read_timeout: timeout) do |http|
      res = http.get(uri.request_uri)
      raise "JMA API error: HTTP #{res.code}" unless res.is_a?(Net::HTTPSuccess)

      JSON.parse(res.body)
    end
  end

  def fetch_latest_time(timeout: 10)
    uri = URI("#{BASE_URL}/latest_time.txt")
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https', open_timeout: timeout, read_timeout: timeout) do |http|
      res = http.get(uri.request_uri)
      raise "JMA API error: HTTP #{res.code}" unless res.is_a?(Net::HTTPSuccess)

      Time.iso8601(res.body.strip)
    end
  end

  # Fetch the latest observation for a JMA AMeDAS station (default: Kasama 40191).
  def latest(station_id: KASAMA_STATION_ID, timeout: 10)
    latest_time = fetch_latest_time(timeout: timeout)
    block_hour = (latest_time.hour / 3) * 3
    stamp = format('%04d%02d%02d_%02d', latest_time.year, latest_time.month, latest_time.day, block_hour)
    data = fetch_json("#{BASE_URL}/point/#{station_id}/#{stamp}.json", timeout: timeout)
    key = data.keys.select { |k| data[k].is_a?(Hash) && data[k]['temp'] }.max
    raise "no valid observation for station #{station_id}" unless key

    obs = data.fetch(key)
    obs_time = Time.new(
      key[0, 4].to_i, key[4, 2].to_i, key[6, 2].to_i,
      key[8, 2].to_i, key[10, 2].to_i, key[12, 2].to_i, '+09:00'
    )

    {
      station_id: station_id,
      station_name: station_id == KASAMA_STATION_ID ? 'Kasama' : station_id,
      observed_at: obs_time.iso8601,
      temperature_c: obs.dig('temp', 0),
      humidity_pct: obs.dig('humidity', 0),
      precipitation_1h_mm: obs.dig('precipitation1h', 0),
      sunshine_10m: obs.dig('sun10m', 0),
      wind_m_s: obs.dig('wind', 0),
      source: 'JMA AMeDAS API'
    }
  end
end
