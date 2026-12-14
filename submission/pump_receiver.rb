# frozen_string_literal: true
require 'json'
require 'socket'
require 'time'

BIND_HOST = ENV.fetch('BIND_HOST', '0.0.0.0')
PORT = Integer(ENV.fetch('PORT', '18081'))
DEVICE_ID = ENV['DEVICE_ID']
TOKEN = ENV['IRRIGATION_TOKEN']
LEDGER_PATH = ENV.fetch('LEDGER_PATH', File.expand_path('pump_ledger.jsonl', __dir__))
DRY_RUN = ENV.fetch('DRY_RUN', 'true') != 'false'
COOLDOWN_SECONDS = Integer(ENV.fetch('COOLDOWN_SECONDS', '1800'))
PUMP_SECONDS_OVERRIDE = ENV['PUMP_SECONDS'] ? Integer(ENV['PUMP_SECONDS']) : nil
DEFAULT_PUMP_SECONDS = 25

def respond(client, status, body)
  json = JSON.generate(body)
  reason = status == 200 ? 'OK' : (status == 400 ? 'Bad Request' : (status == 401 ? 'Unauthorized' : 'Conflict'))
  client.write("HTTP/1.1 #{status} #{reason}\r\nContent-Type: application/json\r\nContent-Length: #{json.bytesize}\r\nConnection: close\r\n\r\n#{json}")
end

def read_ledger
  return [] unless File.file?(LEDGER_PATH)

  File.readlines(LEDGER_PATH, chomp: true).last(200).filter_map do |line|
    JSON.parse(line)
  rescue JSON::ParserError
    nil
  end
end

def append_ledger(entry)
  File.open(LEDGER_PATH, 'a', 0o600) { |f| f.puts(JSON.generate(entry)) }
end

def actuate_pump(seconds)
  if DRY_RUN
    puts "[DRY_RUN] PumpController (BCM 17 / Pin 11) スキップ: #{seconds}秒 (DRY_RUN=false で実機駆動)"
    return [false, 'ドライラン（未駆動）']
  end

  require_relative 'pump_controller'
  pump = PumpController.new
  status = '正常終了'
  begin
    pump.run_pump(seconds)
  rescue => e
    status = "エラー: #{e.message}"
  ensure
    pump.cleanup
  end
  [status == '正常終了', status]
end

server = TCPServer.new(BIND_HOST, PORT)
puts "Listening on #{BIND_HOST}:#{PORT} (DRY_RUN=#{DRY_RUN}, PIN=BCM17/Pin11, PUMP_SECONDS=#{PUMP_SECONDS_OVERRIDE || DEFAULT_PUMP_SECONDS}s, COOLDOWN=#{COOLDOWN_SECONDS}s)"

loop do
  client = server.accept
  begin
    request_line = client.gets
    next unless request_line

    method, path, = request_line.split(' ', 3)
    headers = {}
    while (line = client.gets)
      break if line == "\r\n" || line == "\n"

      k, v = line.split(':', 2)
      headers[k.downcase.strip] = v.to_s.strip if k && v
    end

    if method == 'GET' && path == '/health'
      respond(client, 200, status: 'ok', dry_run: DRY_RUN, pump_pin_bcm: 17)
      next
    end

    unless method == 'POST' && path == '/decision'
      respond(client, 400, error: 'unsupported_route')
      next
    end

    if TOKEN && !TOKEN.empty? && headers['x-irrigation-token'] != TOKEN
      respond(client, 401, error: 'unauthorized')
      next
    end

    length = headers['content-length'].to_i
    raw_body = length.positive? ? client.read(length) : ''
    data = JSON.parse(raw_body)

    raise ArgumentError, 'invalid_schema' unless data['schema_version'] == 1
    raise ArgumentError, 'missing_request_id' unless data['request_id'].is_a?(String) && !data['request_id'].empty?
    raise ArgumentError, 'device_mismatch' if DEVICE_ID && !DEVICE_ID.empty? && data['device_id'] != DEVICE_ID

    expires_at = Time.iso8601(data.fetch('expires_at'))
    raise ArgumentError, 'expired_decision' if Time.now.utc > expires_at

    history = read_ledger
    if history.any? { |e| e['request_id'] == data['request_id'] }
      respond(client, 409, status: 'duplicate_ignored', request_id: data['request_id'])
      next
    end

    action = 'no_actuation'
    pumped = false
    pump_status = '散水なし'
    seconds = PUMP_SECONDS_OVERRIDE || Integer(data['watering_seconds_candidate'] || DEFAULT_PUMP_SECONDS)

    if data['recommendation'] == 'watering_candidate'
      last_pump = history.reverse.find { |e| %w[pumped dry_run_watering_candidate].include?(e['action']) }
      if last_pump && (Time.now.utc - Time.iso8601(last_pump['received_at'])) < COOLDOWN_SECONDS
        action = 'cooldown_hold'
      else
        pumped, pump_status = actuate_pump(seconds)
        action = pumped ? 'pumped' : 'dry_run_watering_candidate'
      end
    elsif !DRY_RUN
      require_relative 'pump_controller'
      PumpController.new.tap { |p| p.run_pump(0); p.cleanup }
    end

    entry = {
      received_at: Time.now.utc.iso8601,
      request_id: data['request_id'],
      device_id: data['device_id'],
      recommendation: data['recommendation'],
      watering_seconds: data['recommendation'] == 'watering_candidate' ? seconds : 0,
      action: action,
      pumped: pumped,
      status: pump_status
    }
    append_ledger(entry)
    respond(client, 200, entry)
  rescue JSON::ParserError, KeyError, ArgumentError => e
    respond(client, 400, error: e.message)
  rescue StandardError, LoadError => e
    warn "[RECEIVER ERROR] #{e.class}: #{e.message}"
    respond(client, 500, error: e.message)
  ensure
    client.close
  end
end
