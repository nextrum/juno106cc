/*
  Juno 106 SYSEX <-> CC Mappings

  Small sketch to translate Juno 106 System Exclusive (SYSEX) messages
  to/from MIDI Control Change (CC) messages, in order to allow sequencers
  that do not support SYSEX (looking at you Cirklon) to retain the 
  ability to record/playback all available automations on the 
  legendary Juno 106!

  CC  Control       Value
  -------------------------
  14  LFO Rate      0-127
  15  LFO Delay     0-127
  22  DCO LFO       0-127
  23  Pulse Width   0-127
  24  Sub           0-127
  25  Noise         0-127
  26  Frequency     0-127
  27  Resonance     0-127
  28  VCF Envelope  0-127
  29  VCF LFO       0-127
  30  VCF Keyboard  0-127
  31  VCA Level     0-127
  102 Attack        0-127
  103 Decay         0-127
  104 Sustain       0-127
  105 Release       0-127
  106 Range/Octave  0=16', 1=8', 2='4
  107 Pulse         0=off, 1=on
  108 Saw           0=off, 1=on
  109 Chorus        0=off, 1=Chorus I, 2=Chorus II
  110 PWM Control   0=LFO, 1=Manual
  111 VCF -Envelope 0=Normal, 1=Inverted
  112 VCA Type      0=Envelope, 1=Gate
  113 HPF Amount    0-3
  -------------------------

  First off, we stand on the shoulders of giants:
    https://github.com/kuwatay/mocolufa (optional)
    https://github.com/FortySevenEffects/arduino_midi_library (hard req)
    http://www.hinzen.de/midi/juno-106/howto-02.html (nice Juno SysEx ref)

  The idea here was to try to be as efficient as possible, while being careful
  not to overwhelm a 40+ year synthesizer with insanity (both of which I'm 100%
  certain I've failed at miserably). However, it guided some choices I made:
    - No MIDI thru
    - Ignore everything but the specific CCs defined and Roland Juno 106 SysEx spec
    - Store the Juno 106 state internally to avoid sending any unnecessary messages
    - Waste memory in favor of computational speed where possible (or skilled enough ':D)

  This guy uses "dualMocoLUFA" which is basically a dual-booted Arduino.  Since it
  uses the USB port both for MIDI _and_ for sketch uploads, there is a special
  firmware flashed onto the board.  To interact with the Arduino like normal, you need
  to short the following pins near the USB port on the Arduino Uno R3:

                                                                        __________
                                                                       | USB PORT |
                                                                        __________

                                                                 O 0 0 <- short these
                                                                 O O O 

                                                                          (reset btn)
*/

#include <MIDI.h>

// set the channel for the Juno 106
#define MIDI_CHANNEL 1

// use the LED for fun
#define MIDI_LED LED_BUILTIN

// create a data structure to track our Juno 106 controller state
struct juno106_controls {
  byte lfo_rate;
  byte lfo_delay_time;
  byte dco_lfo;
  byte dco_pwm;
  byte dco_noise;
  byte vcf_frequency;
  byte vcf_resonance;
  byte vcf_envelope;
  byte vcf_lfo;
  byte vcf_keyboard;
  byte vca_level;
  byte attack;
  byte decay;
  byte sustain;
  byte release;
  byte dco_sub;
  // switches, limited value ranges
  byte octave;
  byte chorus;
  byte filter;
  byte pulse;
  byte triangle;
  byte dco_pwm_manual;
  byte invert_vcf_envelope;
  byte vca_gate;
} juno_current;

// set our list of control codes for the Juno SysEx messages
struct juno106_controls juno_control_numbers = { 
  lfo_rate: 0x00,
  lfo_delay_time: 0x01,
  dco_lfo: 0x02,
  dco_pwm: 0x03,
  dco_noise: 0x04,
  vcf_frequency: 0x05,
  vcf_resonance: 0x06,
  vcf_envelope: 0x07,
  vcf_lfo: 0x08,
  vcf_keyboard: 0x09,
  vca_level: 0x0A,
  attack: 0x0B,
  decay: 0x0C,
  sustain: 0x0D,
  release: 0x0E,
  dco_sub: 0x0F,
  octave: 0x10,
  chorus: 0x10,
  filter: 0x11,
  pulse: 0x10,
  triangle: 0x10,
  dco_pwm_manual: 0x11,
  invert_vcf_envelope: 0x11,
  vca_gate: 0x11
};

// map of (non-switch) sysex control numbers to their associated juno controller states
// FYI row order MATTERS!
byte* juno_current_by_control_number[] = {
  &(juno_current.lfo_rate),
  &(juno_current.lfo_delay_time),
  &(juno_current.dco_lfo),
  &(juno_current.dco_pwm),
  &(juno_current.dco_noise),
  &(juno_current.vcf_frequency),
  &(juno_current.vcf_resonance),
  &(juno_current.vcf_envelope),
  &(juno_current.vcf_lfo),
  &(juno_current.vcf_keyboard),
  &(juno_current.vca_level),
  &(juno_current.attack),
  &(juno_current.decay),
  &(juno_current.sustain),
  &(juno_current.release),
  &(juno_current.dco_sub)
};

#define SWITCH_OFFSET 106 // the magic number :D

// quick lookup of current values indexed by an offset of their corresponding switch CC
// just subtract the magic number before lookup :D (i.e. juno_current_by_offset_switch_cc[cc_num - SWITCH_OFFSET])
// FYI row order MATTERS!
byte* juno_current_by_offset_switch_cc[] = {
  &(juno_current.octave),
  &(juno_current.pulse),
  &(juno_current.triangle),
  &(juno_current.chorus),
  &(juno_current.dco_pwm_manual),
  &(juno_current.invert_vcf_envelope),
  &(juno_current.vca_gate),
  &(juno_current.filter)
};

// the maximum values allowed for the switch controls above, indexed in the same way (CC offset by 106)
byte max_cc_vals_by_offset_switch_cc[] = { 2, 1, 1, 2, 1, 1, 1, 3 };

// map of (non-switch) sysex control numbers to their associated CC numbers
// FYI row order MATTERS!
byte juno_cc_by_control_number[] = {
  14,  // lfo rate
  15,  // lfo delay time
  22,  // dco_lfo
  23,  // dco_pwm
  25,  // dco_noise
  26,  // vcf_frequency
  27,  // vcf_resonance
  28,  // vcf_envelope
  29,  // vcf_lfo
  30,  // vcf_keyboard
  31,  // vca_level
  102, // attack
  103, // decay
  104, // sustain
  105, // release
  24 // dco sub
};

// set a global template for Juno 106 control change SYSEX
// [1] = roland ID, [2] = type ID (control change), [3] midi channel, [4] = control, [5] = value
byte juno_sysex_bytes[] = { 0xF0, 0x41, 0x32, (MIDI_CHANNEL-1), 0x00, 0x00, 0xF7 };

// Packed switch bytes depend on ALL bits in the byte, not just the one CC that changed.
// We must not send them until we know the full Juno state from a bank/patch/manual dump.
bool state_initialized = false;

// CC -> control numbers map to sacrifice unneeded memory for faster execution time
// FYI row order MATTERS!
byte juno_control_number_by_cc[] = {
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x01, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0x02, 0x03, 0x0F, 0x04, 0x05, 0x06, 0x07, 0x08,
  0x09, 0x0A, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0x0B, 0x0C, 0x0D, 0x0E, 0x10, 0x10, 0x10, 0x10,
  0x11, 0x11, 0x11, 0x11, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
  0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF  
};

// MIDI setup uses the built-in serial port.
MIDI_CREATE_DEFAULT_INSTANCE();

void setup(){
  pinMode(MIDI_LED, OUTPUT);
  digitalWrite(MIDI_LED, HIGH); // lit until Juno sends a state dump (bank/patch/manual)
  // try limiting by channel first before resorting to OMNI
  MIDI.begin(MIDI_CHANNEL);
  // kill auto-thru functionality
  MIDI.turnThruOff();  
  // set our SysEx and CC handlers
  MIDI.setHandleControlChange(handleCC);
  MIDI.setHandleSystemExclusive(handleSysEx);
}

void loop(){
  // grab the MIDI data (runs handlers when necessary)
  MIDI.read();
}

void handleSysEx(byte * data, unsigned length){
  // make sure it's even a relevant sysex message for us
  if(data[1] == 0x41 && data[3] == (MIDI_CHANNEL-1)){
    // control change (single parameter or switch byte)
    if(length == 7 && data[2] == 0x32){
      // if this is a non-switch control...
      if(data[4] < 16){
        // and our value has changed...
        if(*juno_current_by_control_number[data[4]] != data[5]){
          // update the stored value, and send out the proper CC
          *juno_current_by_control_number[data[4]] = data[5];
          MIDI.sendControlChange(juno_cc_by_control_number[data[4]], data[5], MIDI_CHANNEL);
        }
      // otherwise it's a packed byte of switch data, so handle it accordingly
      }else if(data[4] < 18){
        handleJunoSwitchByte(data[4], data[5]);
      }
    // bank select / manual select (full dump)
    }else if(length == 24 && (data[2] == 0x30 || data[2] == 0x31)){
      unsigned short i,k;
      // slider data is from [5] -> [20] (15 total)
      for(i = 0; i < 16; i++){
        // set data index (i is for the control number)
        k = i + 5;
        // check for value change...
        if(*juno_current_by_control_number[i] != data[k]){
          // update the stored value, and send out the proper CC (regardless of if it was only an update)
          *juno_current_by_control_number[i] = data[k];
          MIDI.sendControlChange(juno_cc_by_control_number[i], data[k], MIDI_CHANNEL);
        }
      }
      // switch bank bytes are at [21] and [22] (control numbers 0x10 and 0x11 respectively)
      handleJunoSwitchByte(0x10, data[21]);
      handleJunoSwitchByte(0x11, data[22]);
      if(!state_initialized){
        state_initialized = true;
        digitalWrite(MIDI_LED, LOW);
      }
    }
  }
}

void handleCC(byte channel, byte cc_num, byte cc_val){
  if(channel == MIDI_CHANNEL && cc_val > -1 && cc_val < 128){
    // make sure there is a control mapped to the cc_num sent
    byte ctl_num = juno_control_number_by_cc[cc_num];
    // if this is a slider control
    if(ctl_num < 0x10){
      // we only want to update things that change
      if(*juno_current_by_control_number[ctl_num] != cc_val){
        *juno_current_by_control_number[ctl_num] = cc_val;
        sendJunoSysEx(ctl_num, *juno_current_by_control_number[ctl_num]);
      }
    // if this is a switch control
    }else if(ctl_num < 0x12){
      if(!state_initialized) return;
      // constrain to max allowed value for our switch
      byte cc_max = max_cc_vals_by_offset_switch_cc[cc_num - SWITCH_OFFSET];
      cc_val = (cc_val < cc_max) ? cc_val : cc_max; // has to be > 0 already
      // we only care to update when needed
      if(*juno_current_by_offset_switch_cc[cc_num - SWITCH_OFFSET] != cc_val){
          *juno_current_by_offset_switch_cc[cc_num - SWITCH_OFFSET] = cc_val;
          sendJunoSysEx(ctl_num, packJunoSwitchByte(ctl_num));
      }
    } // else get bent
  }
}

void sendJunoSysEx(byte control, byte value){
  // kinda dicey but meh
  juno_sysex_bytes[4] = control;
  juno_sysex_bytes[5] = value;
  MIDI.sendSysEx(7, juno_sysex_bytes, true);
}

byte packJunoSwitchByte(byte which){
  byte packed = 0x0;
  if(which == 0x10){
    // chorus is bit 6+5 (type+toggle)
    if(juno_current.chorus == 1){ // type 1, chorus on
       packed |= 64; // 10bbbbb
    }else if (juno_current.chorus == 0){ // type 2, chorus off
      packed |= 32; // 01bbbbb
    } // otherwise 00bbbbb is type 2, chorus on
    // triangle toggle is bit 4
    if(juno_current.triangle == 1) packed |= 16;
    // pulse toggle is bit 3
    if(juno_current.pulse == 1) packed |= 8;
    // bits 2, 1, and 0 are for octave (but are mutually exclusive)
    if(juno_current.octave > 0){
      packed |= (juno_current.octave * 2);
    }else{
      packed |= 1;
    }
  }else if(which == 0x11){
    // hpf is bits 4 and 3
    packed |= (juno_current.filter ^ 3) << 3;
    // vca gate is bit 2
    if(juno_current.vca_gate > 0) packed |= 4;
    // invert vcf env is bit 1
    if(juno_current.invert_vcf_envelope > 0) packed |= 2;
    // finally dco pwm man switch is bit 0
    if(juno_current.dco_pwm_manual > 0) packed |= 1;
  }
  return packed;
}

void handleJunoSwitchByte(byte which, byte data){
  if(which == 0x10){
    // chorus: bits 5-6, CC 109
    byte chorus = data & 96;
    chorus = ((chorus & 32) == 32) ? 0 : (((chorus & 64) == 64) ? 1 : 2);
    if(chorus != juno_current.chorus){
      juno_current.chorus = chorus;
      MIDI.sendControlChange(109, chorus, MIDI_CHANNEL);
    }
    // triangle: bit 4, CC 108
    byte triangle = (data & 16) >> 4;
    if(triangle != juno_current.triangle){
      juno_current.triangle = triangle;
      MIDI.sendControlChange(108, triangle, MIDI_CHANNEL);
    }
    // pulse: bit 3, CC 107
    byte pulse = (data & 8) >> 3;
    if(pulse != juno_current.pulse){
      juno_current.pulse = pulse;
      MIDI.sendControlChange(107, pulse, MIDI_CHANNEL);
    }
    // octave: bits 0-2, CC 106
    byte octave = data & 7;
    octave = ((octave & 4) == 4) ? 2 : (((octave & 2) == 2) ? 1 : 0);
    if(octave != juno_current.octave){
      juno_current.octave = octave;
      MIDI.sendControlChange(106, octave, MIDI_CHANNEL);
    }
  }else if(which == 0x11){
    // filter: bits 3-4, CC 113
    byte filter = ((data & 24) >> 3) ^ 3;
    if(filter != juno_current.filter){
      juno_current.filter = filter;
      MIDI.sendControlChange(113, filter, MIDI_CHANNEL);
    }
    // vca gate: bit 2, CC 112
    byte vca_gate = (data & 4) >> 2;
    if(vca_gate != juno_current.vca_gate){
      juno_current.vca_gate = vca_gate;
      MIDI.sendControlChange(112, vca_gate, MIDI_CHANNEL);
    }
    // - vcf env: bit 1, CC 111
    byte invert_vcf_envelope = (data & 2) >> 1;
    if(invert_vcf_envelope != juno_current.invert_vcf_envelope){
      juno_current.invert_vcf_envelope = invert_vcf_envelope;
      MIDI.sendControlChange(111, invert_vcf_envelope, MIDI_CHANNEL);
    }
    // dco pwm man: bit 0, CC 110
    byte dco_pwm_manual = (data & 1);
    if(dco_pwm_manual != juno_current.dco_pwm_manual){
      juno_current.dco_pwm_manual = dco_pwm_manual;
      MIDI.sendControlChange(110, dco_pwm_manual, MIDI_CHANNEL);
    }
  }
}
