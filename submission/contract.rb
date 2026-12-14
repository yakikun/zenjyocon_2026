# frozen_string_literal: true
require 'time'
require 'digest'
require 'json'

# Camera-only AI irrigation decision contract (no soil moisture sensor required).
# Review-only interface: executable stays false and command stays NO_ACTUATION.
module IrrigationContract
  module_function

  def evaluate(reading, predicted_humidity_pct:, predicted_rain_probability_pct:,
               humidity_threshold_pct: 85.0, rain_threshold_pct: 50.0,
               watering_seconds: 25, now: Time.now.utc)
    result = {
      schema_version: 1,
      mode: 'dry_run',
      executable: false,
      device_id: reading['device_id'],
      command: 'NO_ACTUATION',
      generated_at: now.iso8601,
      expires_at: (now + 60).iso8601,
      watering_seconds_candidate: 0,
      recommendation: 'review_required',
      reasons: []
    }
    begin
      raise ArgumentError, 'missing_device_id' unless reading['device_id'].is_a?(String) && !reading['device_id'].strip.empty?

      stamp = reading.fetch('observed_at')
      raise ArgumentError, 'timezone_required' unless stamp.is_a?(String) && stamp.match?(/(Z|[+-]\d\d:\d\d)\z/)

      age = now - Time.iso8601(stamp)
      raise ArgumentError, 'stale_or_future_observation' unless age.between?(0, 300)

      unless predicted_humidity_pct.is_a?(Numeric) && predicted_humidity_pct.finite? && predicted_humidity_pct.between?(0, 100)
        raise ArgumentError, 'invalid_humidity_prediction'
      end
      unless predicted_rain_probability_pct.is_a?(Numeric) && predicted_rain_probability_pct.finite? && predicted_rain_probability_pct.between?(0, 100)
        raise ArgumentError, 'invalid_rain_prediction'
      end

      if predicted_rain_probability_pct >= rain_threshold_pct
        result[:recommendation] = 'hold'
        result[:watering_seconds_candidate] = 0
        result[:reasons] << 'predicted_rain_1h'
      elsif predicted_humidity_pct >= humidity_threshold_pct
        result[:recommendation] = 'hold'
        result[:watering_seconds_candidate] = 0
        result[:reasons] << 'predicted_high_humidity_1h'
      else
        result[:recommendation] = 'watering_candidate'
        result[:watering_seconds_candidate] = Integer(watering_seconds)
        result[:reasons] << 'clear_and_low_humidity_forecast'
      end
    rescue KeyError, ArgumentError => e
      result[:reasons] << e.message
    end
    result[:request_id] = Digest::SHA256.hexdigest(JSON.generate(result))[0, 24]
    result
  end
end
