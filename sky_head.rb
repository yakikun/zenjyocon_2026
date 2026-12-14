# frozen_string_literal: true
require 'json'

# Pure-Ruby Stage-A MLP (current humidity) + Stage-B GRU (future +1h humidity).
# Mirrors the native C++ head math using only Ruby standard library.
class SkyHead
  HIDDEN_SIZE = 32
  FEAT_SIZE = 512
  STEPS = 4

  def initialize(payload)
    @am = payload.fetch('stage_a_mean').map(&:to_f)
    @as = payload.fetch('stage_a_std').map(&:to_f)
    @bm = payload.fetch('stage_b_mean').map(&:to_f)
    @bs = payload.fetch('stage_b_std').map(&:to_f)

    sa = payload.fetch('stage_a')
    @aw = sa.fetch('encoder.0.weight').flatten.map(&:to_f)
    @ab = sa.fetch('encoder.0.bias').flatten.map(&:to_f)
    @ao = sa.fetch('output.weight').flatten.map(&:to_f)
    @aob = sa.fetch('output.bias').flatten.map(&:to_f)[0]

    sb = payload.fetch('stage_b')
    @wi = sb.fetch('encoder.weight_ih_l0').flatten.map(&:to_f)
    @wh = sb.fetch('encoder.weight_hh_l0').flatten.map(&:to_f)
    @bi = sb.fetch('encoder.bias_ih_l0').flatten.map(&:to_f)
    @bh = sb.fetch('encoder.bias_hh_l0').flatten.map(&:to_f)
    @ow = sb.fetch('output.weight').flatten.map(&:to_f)
    @ob = sb.fetch('output.bias').flatten.map(&:to_f)[0]
  end

  def self.load_file(path)
    new(JSON.parse(File.read(path)))
  end

  def sigmoid(x)
    x >= 0.0 ? 1.0 / (1.0 + Math.exp(-x)) : (e = Math.exp(x); e / (1.0 + e))
  end

  def dot(weights, offset, vec)
    sum = 0.0
    i = 0
    n = vec.length
    while i < n
      sum += weights[offset + i] * vec[i]
      i += 1
    end
    sum
  end

  # Accepts 2048 floats (4 timesteps x 512 ResNet18 features).
  def predict(raw_features)
    raise ArgumentError, "expected #{STEPS * FEAT_SIZE} features" unless raw_features.length == STEPS * FEAT_SIZE

    cur = Array.new(STEPS)
    seq = Array.new(STEPS)

    STEPS.times do |t|
      base = t * FEAT_SIZE
      xa = Array.new(FEAT_SIZE) { |j| (raw_features[base + j] - @am[j]) / @as[j] }
      z = Array.new(HIDDEN_SIZE) do |j|
        v = dot(@aw, j * FEAT_SIZE, xa) + @ab[j]
        v > 0.0 ? v : 0.0
      end
      cur_val = sigmoid(dot(@ao, 0, z) + @aob) * 100.0
      cur[t] = cur_val

      xb = Array.new(FEAT_SIZE + 1)
      FEAT_SIZE.times { |j| xb[j] = (raw_features[base + j] - @bm[j]) / @bs[j] }
      xb[FEAT_SIZE] = cur_val / 100.0
      seq[t] = xb
    end

    h = Array.new(HIDDEN_SIZE, 0.0)
    seq_dim = FEAT_SIZE + 1
    gate_dim = HIDDEN_SIZE * 3

    STEPS.times do |t|
      x = seq[t]
      gi = Array.new(gate_dim) { |k| dot(@wi, k * seq_dim, x) + @bi[k] }
      gh = Array.new(gate_dim) { |k| dot(@wh, k * HIDDEN_SIZE, h) + @bh[k] }

      next_h = Array.new(HIDDEN_SIZE)
      HIDDEN_SIZE.times do |k|
        r = sigmoid(gi[k] + gh[k])
        z = sigmoid(gi[HIDDEN_SIZE + k] + gh[HIDDEN_SIZE + k])
        n = Math.tanh(gi[2 * HIDDEN_SIZE + k] + r * gh[2 * HIDDEN_SIZE + k])
        next_h[k] = (1.0 - z) * n + z * h[k]
      end
      h = next_h
    end

    future = sigmoid(dot(@ow, 0, h) + @ob) * 100.0
    {
      current_humidity_estimates: cur,
      future_humidity: future
    }
  end
end
