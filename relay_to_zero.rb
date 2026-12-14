# frozen_string_literal: true
# Raspberry Pi 4 用：DGX Spark (Tailscale) -> Pi Zero (ローカルLAN) 中継サーバー
# 使い方: ruby relay_to_zero.rb [ZERO_IP] [PORT]
require 'json'
require 'socket'

ZERO_HOST = ARGV[0] || ENV.fetch('ZERO_HOST', '10.40.255.21')
PORT = Integer(ARGV[1] || ENV.fetch('PORT', '18081'))

server = TCPServer.new('0.0.0.0', PORT)
puts "Pi 4 Relay listening on 0.0.0.0:#{PORT} -> #{ZERO_HOST}:#{PORT}"

loop do
  client = server.accept
  Thread.new(client) do |c|
    upstream = nil
    begin
      upstream = Socket.tcp(ZERO_HOST, PORT, connect_timeout: 3)
      t1 = Thread.new { IO.copy_stream(c, upstream) rescue nil; upstream.close_write rescue nil }
      t2 = Thread.new { IO.copy_stream(upstream, c) rescue nil }
      t2.join
      t1.kill if t1.alive?
    rescue => e
      warn "[RELAY ERROR] #{e.class}: #{e.message}"
      body = JSON.generate(error: 'relay_upstream_failed', target: "#{ZERO_HOST}:#{PORT}", detail: e.message)
      c.write("HTTP/1.1 502 Bad Gateway\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}") rescue nil
    ensure
      c.close rescue nil
      upstream&.close rescue nil
    end
  end
end
