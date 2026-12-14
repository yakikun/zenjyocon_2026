require 'rpi_gpio'

class PumpController
  PUMP_PIN = 17 # BCM番号 17 (Pin 11)
  ACT_LED_DIR = '/sys/class/leds/ACT'

  def initialize
    RPi::GPIO.set_warnings(false)
    RPi::GPIO.set_numbering :bcm
    RPi::GPIO.setup PUMP_PIN, as: :output
    init_onboard_led
    turn_off # 初期状態はOFF（モーター・外付けLED・本体緑LED消灯）
  end

  def run_pump(seconds)
    seconds = seconds.to_i
    if seconds <= 0
      puts "[PUMP] 散水不要（0秒）のためスキップします。"
      return
    end

    puts "[PUMP] BCM17(LED/モーター)＆本体LED作動開始: #{seconds} 秒間"
    turn_on
    sleep(seconds)
    turn_off
    puts "[PUMP] BCM17(LED/モーター)＆本体LED停止"
  rescue => e
    puts "[ERROR] ポンプ駆動中にエラーが発生しました: #{e.message}"
  ensure
    turn_off # 例外が発生した場合でも確実に止める
  end

  def cleanup
    turn_off
    RPi::GPIO.clean_up
  end

  private

  def write_led_file(name, value)
    path = File.join(ACT_LED_DIR, name)
    return unless File.exist?(path)

    if File.writable?(path)
      File.write(path, value)
    else
      system('sudo', '-n', 'sh', '-c', "echo #{value} > #{path}", err: File::NULL, out: File::NULL)
    end
  rescue StandardError
    nil
  end

  def init_onboard_led
    return unless File.directory?(ACT_LED_DIR)

    write_led_file('trigger', 'none')
  end

  def set_onboard_led(on)
    return unless File.directory?(ACT_LED_DIR)

    write_led_file('brightness', on ? '255' : '0')
  end

  def turn_on
    RPi::GPIO.set_high PUMP_PIN
    set_onboard_led(true)
  end

  def turn_off
    RPi::GPIO.set_low PUMP_PIN
    set_onboard_led(false)
  end
end
