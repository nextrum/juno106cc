#!/usr/bin/env ruby
# frozen_string_literal: true

STDOUT.sync = true

# juno106_device_test.rb
#
# Black-box device test for juno106cc.ino.
#
# Sources of truth (not the sketch implementation):
#   CC assignments : juno106cc.ino header comment block
#   SysEx format   : Edy Hinzen, "JUNO-106 CONNECTION"
#                    http://www.hinzen.de/midi/juno-106/howto-02.html
#                    (local copy: JUNO-106-SYSEX.html)
#
# Bank change tests run first and initialize the device (state_initialized flag).
# No manual Juno button press is needed. The Arduino LED turns off after the
# first bank dump is received.
#
# Usage:
#   gem install unimidi
#   ruby juno106_device_test.rb --list-ports
#   ruby juno106_device_test.rb [--input NAME] [--output NAME]

require 'unimidi'
require 'optparse'
require 'thread'

# ---------------------------------------------------------------------------
# CC -> SysEx mappings
# ---------------------------------------------------------------------------

# Slider CC -> [Juno parameter number, human label]
# CC numbers: juno106cc.ino header; parameter numbers 0x00-0x0F: Hinzen control table
SLIDERS = {
  14  => [0x00, 'LFO Rate'],
  15  => [0x01, 'LFO Delay Time'],
  22  => [0x02, 'DCO LFO'],
  23  => [0x03, 'DCO PWM'],
  24  => [0x0F, 'DCO Sub'],
  25  => [0x04, 'DCO Noise'],
  26  => [0x05, 'VCF Freq'],
  27  => [0x06, 'VCF Res'],
  28  => [0x07, 'VCF Env'],
  29  => [0x08, 'VCF LFO'],
  30  => [0x09, 'VCF Kybd'],
  31  => [0x0A, 'VCA Level'],
  102 => [0x0B, 'ENV Attack'],
  103 => [0x0C, 'ENV Decay'],
  104 => [0x0D, 'ENV Sustain'],
  105 => [0x0E, 'ENV Release'],
}.freeze

# Reverse: Hinzen parameter number -> CC (for decoding bank dumps, params 0x00-0x0F)
PARAM_TO_CC = SLIDERS.to_h { |cc, (param, _)| [param, cc] }.freeze

# Switch groups keyed by packed Juno parameter (0x10 / 0x11)
# CC numbers and value ranges: juno106cc.ino header; bit layout: Hinzen
SWITCH_GROUPS = {
  0x10 => [
    { cc: 106, key: :octave,  max: 2, label: 'Range/Octave' },
    { cc: 107, key: :pulse,   max: 1, label: 'Pulse' },
    { cc: 108, key: :tri,     max: 1, label: 'Saw/Tri' },
    { cc: 109, key: :chorus,  max: 2, label: 'Chorus' },
  ],
  0x11 => [
    { cc: 110, key: :pwm,     max: 1, label: 'PWM Control' },
    { cc: 111, key: :vcf_pol, max: 1, label: 'VCF Envelope Polarity' },
    { cc: 112, key: :vca,     max: 1, label: 'VCA Type' },
    { cc: 113, key: :hpf,     max: 3, label: 'HPF Amount' },
  ],
}.freeze

# Bank SysEx with all CC values at 0:
#   sw1: octave=0 -> bit0=1 (0x01), chorus=0/off -> bit5=1 (0x20)  => 0x21
#   sw2: hpf=0    -> bits3-4=11 (0x18)                              => 0x18
RESET_SW1 = 0x21
RESET_SW2 = 0x18

# Three bank change test cases with varied parameters.
# sliders: 16 values in Hinzen dump order (params 0x00-0x0F).
# sw1/sw2: packed bytes per Hinzen bit definitions.
#
# sw1 bit layout: bit0=16' bit1=8' bit2=4' bit3=Pulse bit4=Tri
#                 bit5: 0=>Chorus on  bit6: 0=>ChorusII, 1=>ChorusI
# sw2 bit layout: bit0=PWM-Man bit1=VCF-inv bit2=VCA-Gate
#                 bits3-4: 00=>HPF=3, 01=>HPF=2, 10=>HPF=1, 11=>HPF=0
BANK_TESTS = [
  {
    name:    'Bank A patch 17',
    type:    0x30,
    patch:   17,
    sliders: [90, 30, 55, 80, 10, 100, 45, 70, 20, 115, 35, 95, 60, 25, 75, 50],
    sw1:     0x4A,  # 0b01001010: 8'(bit1), Pulse on(bit3), Chorus I(bit6)
    sw2:     0x12,  # 0b00010010: VCF inv(bit1), HPF=1(bits3-4=10)
  },
  {
    name:    'Manual mode',
    type:    0x31,
    patch:   0,
    sliders: [15, 120, 40, 65, 85, 30, 110, 25, 75, 50, 95, 10, 45, 80, 20, 100],
    sw1:     0x14,  # 0b00010100: 4'(bit2), Tri on(bit4), Chorus II(bits5,6=00)
    sw2:     0x05,  # 0b00000101: PWM Manual(bit0), VCA Gate(bit2), HPF=3(bits3-4=00)
  },
  {
    name:    'Bank B patch 70',
    type:    0x30,
    patch:   70,
    sliders: [60, 80, 20, 100, 45, 15, 90, 55, 110, 35, 70, 25, 115, 50, 30, 85],
    sw1:     0x39,  # 0b00111001: 16'(bit0), Pulse on(bit3), Tri on(bit4), Chorus off(bit5)
    sw2:     0x0F,  # 0b00001111: PWM Manual(bit0), VCF inv(bit1), VCA Gate(bit2), HPF=2(bits3-4=01)
  },
].freeze

# ---------------------------------------------------------------------------
# Packed byte computation — Hinzen bit definitions
# ---------------------------------------------------------------------------

# Hinzen Switches 1 (0x10)
def pack_0x10(s)
  b = [0x01, 0x02, 0x04].fetch(s[:octave])
  b |= 0x08 if s[:pulse]  == 1
  b |= 0x10 if s[:tri]    == 1
  case s[:chorus]
  when 0 then b |= 0x20
  when 1 then b |= 0x40
  end
  b
end

# Hinzen Switches 2 (0x11)
def pack_0x11(s)
  b  = s[:pwm]     == 1 ? 0x01 : 0
  b |= s[:vcf_pol] == 1 ? 0x02 : 0
  b |= s[:vca]     == 1 ? 0x04 : 0
  b |= (s[:hpf] ^ 3) << 3
  b
end

def pack(param, state)
  param == 0x10 ? pack_0x10(state) : pack_0x11(state)
end

# Unpack Switches 1 byte -> { cc => value } — mirrors Arduino handleJunoSwitchByte
def unpack_0x10(byte)
  chorus_raw = byte & 0x60
  chorus = ((chorus_raw & 0x20) == 0x20) ? 0 : (((chorus_raw & 0x40) == 0x40) ? 1 : 2)
  tri    = (byte & 0x10) >> 4
  pulse  = (byte & 0x08) >> 3
  oct    = byte & 0x07
  octave = ((oct & 0x04) == 0x04) ? 2 : (((oct & 0x02) == 0x02) ? 1 : 0)
  { 106 => octave, 107 => pulse, 108 => tri, 109 => chorus }
end

# Unpack Switches 2 byte -> { cc => value } — mirrors Arduino handleJunoSwitchByte
def unpack_0x11(byte)
  hpf     = ((byte & 0x18) >> 3) ^ 3
  vca     = (byte & 0x04) >> 2
  vcf_pol = (byte & 0x02) >> 1
  pwm     = byte & 0x01
  { 110 => pwm, 111 => vcf_pol, 112 => vca, 113 => hpf }
end

# Build the expected { cc => value } map from a bank dump, assuming prior state is all zeros.
# Only includes CCs the device will actually emit (i.e. value != prior state = 0).
def expected_ccs_from_bank(sliders_16, sw1, sw2)
  ccs = {}
  sliders_16.each_with_index { |v, param| ccs[PARAM_TO_CC[param]] = v if v != 0 }
  unpack_0x10(sw1).each { |cc, v| ccs[cc] = v if v != 0 }
  unpack_0x11(sw2).each { |cc, v| ccs[cc] = v if v != 0 }
  ccs
end

def juno_sysex(channel, param, value)
  [0xF0, 0x41, 0x32, channel - 1, param, value, 0xF7]
end

def fmt(bytes)
  bytes.map { |b| format('%02X', b) }.join(' ')
end

# ---------------------------------------------------------------------------
# MIDI harness
# ---------------------------------------------------------------------------

class Harness
  attr_reader :passed, :failed

  def initialize(input, output, channel:, timeout:, delay:)
    @out     = output
    @channel = channel
    @timeout = timeout
    @delay   = delay
    @passed  = 0
    @failed  = 0
    @partial = nil
    @queue   = Queue.new
    @reader  = Thread.new { loop { e = input.gets; @queue << e if e } }
  end

  def close
    @reader.kill
    @reader.join(0.1)
  rescue StandardError
    nil
  end

  def send_cc(cc, value)
    @out.puts(0xB0 + @channel - 1, cc, value)
    sleep @delay
  end

  def send_sysex_bytes(bytes)
    @out.puts(*bytes)
    sleep(@delay * 8)  # full dumps trigger many CCs; give the device time to process
  end

  def drain(secs = 0.04)
    deadline = ts + secs
    loop { discard_queue; break if ts >= deadline; sleep 0.002 }
    @partial = nil
  end

  # Send a bank/patch/manual SysEx, collect all CC responses, assert against expected map.
  def assert_bank_change(sysex:, expected:, label:)
    drain(0.01)
    send_sysex_bytes(sysex)
    received = collect_ccs_for([@timeout * 4, 0.75].max)

    missing  = expected.reject { |cc, v| received[cc] == v }
    surprise = received.reject { |cc, _| expected.key?(cc) }

    if missing.empty? && surprise.empty?
      @passed += 1
      puts "  PASS #{label}"
    else
      @failed += 1
      warn "FAIL  #{label}"
      missing.each  { |cc, v| warn "      missing:    CC #{cc} expected #{v}, got #{received[cc].inspect}" }
      surprise.each { |cc, v| warn "      unexpected: CC #{cc} value #{v}" }
    end
  end

  # Send a CC and assert the resulting Juno SysEx.
  def assert_sysex(cc:, value:, expected:, label:)
    drain(0.005)
    send_cc(cc, value)
    got = wait_for_sysex
    if got == expected
      @passed += 1
    else
      @failed += 1
      warn "FAIL  #{label}"
      warn "      CC #{cc} value #{value}"
      warn "      expected: #{fmt(expected)}"
      warn "      got:      #{got ? fmt(got) : '(no response)'}"
    end
  end

  private

  def ts
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def discard_queue
    loop { @queue.pop(true) }
  rescue ThreadError
    nil
  end

  def collect_ccs_for(secs)
    received = {}
    deadline = ts + secs
    until ts >= deadline
      loop do
        raw    = @queue.pop(true)
        events = raw.is_a?(Hash) ? [raw] : Array(raw)
        events.each do |e|
          data = e[:data] || e['data'] || []
          next if data.length < 3
          next unless (data[0] & 0xF0) == 0xB0 && (data[0] & 0x0F) == (@channel - 1)
          received[data[1]] = data[2]
        end
      rescue ThreadError
        break
      end
      sleep 0.005
    end
    received
  end

  def wait_for_sysex
    deadline = ts + @timeout
    until ts >= deadline
      read_sysex.each { |m| return m if juno_sysex?(m) }
      sleep 0.001
    end
    nil
  end

  def read_sysex
    msgs = []
    loop do
      raw    = @queue.pop(true)
      events = raw.is_a?(Hash) ? [raw] : Array(raw)
      events.each do |e|
        (e[:data] || e['data'] || []).each do |b|
          if b == 0xF0
            @partial = [b]
          elsif @partial
            @partial << b
            if b == 0xF7
              msgs << @partial.dup
              @partial = nil
            end
          end
        end
      end
    rescue ThreadError
      break
    end
    msgs
  end

  def juno_sysex?(m)
    m.length == 7 &&
      m[0] == 0xF0 && m[1] == 0x41 && m[2] == 0x32 &&
      m[3] == @channel - 1 && m[6] == 0xF7
  end
end

# ---------------------------------------------------------------------------
# Test logic
# ---------------------------------------------------------------------------

def prime(harness, cc, value)
  harness.send_cc(cc, value)
  harness.drain(0.02)
end

def reset_group(harness, group_defs, state)
  group_defs.each do |d|
    prime(harness, d[:cc], d[:max])
    prime(harness, d[:cc], 0)
    state[d[:key]] = 0
  end
end

# Send a zero-state bank SysEx to reset device and initialize state_initialized.
# Drains all resulting CCs so the queue is clean for the next assertion.
def prime_for_bank(harness, channel)
  reset = [0xF0, 0x41, 0x30, channel - 1, 0, *Array.new(16, 0), RESET_SW1, RESET_SW2, 0xF7]
  harness.send_sysex_bytes(reset)
  harness.drain(0.4)
end

def test_bank_changes(harness, channel)
  puts 'Testing bank/patch/manual SysEx -> CC output...'
  BANK_TESTS.each do |t|
    prime_for_bank(harness, channel)
    sysex    = [0xF0, 0x41, t[:type], channel - 1, t[:patch], *t[:sliders], t[:sw1], t[:sw2], 0xF7]
    expected = expected_ccs_from_bank(t[:sliders], t[:sw1], t[:sw2])
    harness.assert_bank_change(sysex: sysex, expected: expected, label: t[:name])
  end
end

def test_sliders(harness, channel)
  puts 'Testing slider CC -> SysEx (values 0, 64, 127)...'
  SLIDERS.each do |cc, (param, name)|
    [0, 64, 127].each do |v|
      prime(harness, cc, v.zero? ? 1 : 0)
      harness.assert_sysex(
        cc: cc, value: v,
        expected: juno_sysex(channel, param, v),
        label: "CC #{cc} #{name} #{v} -> param 0x#{format('%02X', param)} value #{v}"
      )
    end
  end
end

def test_switches(harness, channel)
  SWITCH_GROUPS.each do |param, group_defs|
    puts "Testing Switches 0x#{format('%02X', param)} CC -> packed SysEx..."
    state = group_defs.to_h { |d| [d[:key], 0] }
    reset_group(harness, group_defs, state)

    group_defs.each do |d|
      cc  = d[:cc]
      max = d[:max]
      key = d[:key]

      (0..max).each do |v|
        reset_group(harness, group_defs, state)
        prime(harness, cc, v.zero? ? max : 0)
        state[key] = v
        harness.assert_sysex(
          cc: cc, value: v,
          expected: juno_sysex(channel, param, pack(param, state)),
          label: "CC #{cc} #{d[:label]} = #{v}"
        )
      end

      [max + 1, 127].uniq.select { |v| v > max }.each do |v|
        reset_group(harness, group_defs, state)
        state[key] = max
        harness.assert_sysex(
          cc: cc, value: v,
          expected: juno_sysex(channel, param, pack(param, state)),
          label: "CC #{cc} #{d[:label]} OOB #{v} -> clamps to #{max}"
        )
      end
    end
  end
end

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

MOCO = 'kuwatay@nifty.com MocoLUFA'
cfg  = { channel: 1, timeout: 0.25, delay: 0.003, input: MOCO, output: MOCO }

OptionParser.new do |o|
  o.banner = "Usage: ruby juno106_device_test.rb [options]\n  Default device: #{MOCO}"
  o.on('--list-ports')         { puts 'Inputs:';  UniMIDI::Input.list
                                 puts 'Outputs:'; UniMIDI::Output.list; exit }
  o.on('--input NAME')         { |v| cfg[:input]   = v }
  o.on('--output NAME')        { |v| cfg[:output]  = v }
  o.on('--channel N', Integer) { |v| cfg[:channel] = v }
  o.on('--timeout S', Float)   { |v| cfg[:timeout] = v }
  o.on('--delay S',   Float)   { |v| cfg[:delay]   = v }
  o.on('-h', '--help')         { puts o; exit }
end.parse!(ARGV)

abort 'Specify --input and --output (or --list-ports).' unless cfg[:input] && cfg[:output]

def open_port(klass, selector)
  devs = klass.all
  d = selector.match?(/\A\d+\z/) ?
    (devs.find { |x| x.id == selector.to_i } || devs[selector.to_i]) :
    devs.find { |x| x.name.downcase.include?(selector.downcase) }
  abort "#{klass.name.split('::').last} not found: #{selector.inspect}" unless d
  d.open
end

input   = open_port(UniMIDI::Input,  cfg[:input])
output  = open_port(UniMIDI::Output, cfg[:output])
harness = Harness.new(input, output, channel: cfg[:channel], timeout: cfg[:timeout], delay: cfg[:delay])

puts 'juno106 device test'
puts "Input:   #{input.name}"
puts "Output:  #{output.name}"
puts "Channel: #{cfg[:channel]}"
puts

# Bank change tests run first: they initialize state_initialized on the device
# so that subsequent switch CC tests are accepted.
test_bank_changes(harness, cfg[:channel])

puts 'Stabilizing all controls for CC tests...'
SLIDERS.each_key { |cc| prime(harness, cc, 1); prime(harness, cc, 0) }
SWITCH_GROUPS.each_value { |g| g.each { |d| prime(harness, d[:cc], d[:max]); prime(harness, d[:cc], 0) } }
puts

test_sliders(harness, cfg[:channel])
puts
test_switches(harness, cfg[:channel])

total = harness.passed + harness.failed
puts
puts '=' * 44
puts "  #{harness.passed} / #{total} passed    #{harness.failed} failed"
puts(harness.failed.zero? ? '  ALL PASS' : '  FAILURES LISTED ABOVE')
puts '=' * 44

harness.close
input.close
output.close
exit(harness.failed.zero? ? 0 : 1)
