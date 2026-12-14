# frozen_string_literal: true
require 'minitest/autorun'
require_relative 'contract'

class ContractTest < Minitest::Test
  def setup
    @now = Time.iso8601('2026-10-22T08:00:00+09:00')
    @r = { 'device_id' => 'kiku-pot-01', 'observed_at' => @now.iso8601 }
  end

  def check(reading, humidity: 70.0, rain: 10.0)
    result = IrrigationContract.evaluate(
      reading,
      predicted_humidity_pct: humidity,
      predicted_rain_probability_pct: rain,
      now: @now
    )
    assert_equal false, result[:executable]
    assert_equal 'NO_ACTUATION', result[:command]
    result
  end

  def test_watering_candidate
    res = check(@r, humidity: 70.0, rain: 10.0)
    assert_equal 'watering_candidate', res[:recommendation]
    assert_equal 25, res[:watering_seconds_candidate]
  end

  def test_hold_on_predicted_rain
    res = check(@r, humidity: 70.0, rain: 65.0)
    assert_equal 'hold', res[:recommendation]
    assert_equal 0, res[:watering_seconds_candidate]
    assert_includes res[:reasons], 'predicted_rain_1h'
  end

  def test_hold_on_high_humidity
    res = check(@r, humidity: 88.0, rain: 10.0)
    assert_equal 'hold', res[:recommendation]
    assert_equal 0, res[:watering_seconds_candidate]
    assert_includes res[:reasons], 'predicted_high_humidity_1h'
  end

  def test_invalid_inputs
    [
      { 'device_id' => '' },
      { 'observed_at' => (@now - 301).iso8601 },
      { 'observed_at' => (@now + 1).iso8601 },
      { 'observed_at' => '2026-10-22T08:00:00' }
    ].each do |bad|
      res = check(@r.merge(bad))
      assert_equal 'review_required', res[:recommendation]
      assert_equal 0, res[:watering_seconds_candidate]
    end
    assert_equal 'review_required', check(@r, humidity: Float::NAN)[:recommendation]
    assert_equal 'review_required', check(@r, rain: 120.0)[:recommendation]
  end
end
