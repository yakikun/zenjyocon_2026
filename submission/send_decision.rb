# frozen_string_literal: true
require 'json'
require 'net/http'
require 'uri'

if ARGV.length != 2
  abort "usage: ruby submission/send_decision.rb DECISION_JSON_OR_DIR http://PI_TAILSCALE_IP:18081/decision"
end

source_path, target_url = ARGV
json_path = File.directory?(source_path) ? File.join(source_path, 'device_dry_run.json') : source_path
abort "file not found: #{json_path}" unless File.file?(json_path)

payload = JSON.parse(File.read(json_path))
uri = URI(target_url)

http = Net::HTTP.new(uri.host, uri.port)
http.use_ssl = uri.scheme == 'https'
http.open_timeout = 5
http.read_timeout = 60

req = Net::HTTP::Post.new(uri.request_uri, 'Content-Type' => 'application/json')
token = ENV['IRRIGATION_TOKEN']
req['X-Irrigation-Token'] = token if token && !token.empty?
req.body = JSON.generate(payload)

res = http.request(req)
puts "HTTP #{res.code}"
puts res.body
exit(res.is_a?(Net::HTTPSuccess) ? 0 : 1)
