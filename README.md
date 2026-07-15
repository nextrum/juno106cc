# Juno-106 CC ↔ SysEx Converter

An extremely niche Arduino UNO R3 sketch that translates MIDI CC messages into Roland Juno-106 parameter SysEx, and translates incoming Juno-106 SysEx back into MIDI CC.

Primarily designed as a kind of sidecar translator for sequencers and controllers that handle CC automation more easily than SysEx (like my beloved [Sequentix Cirklon](https://www.sequentix.com/pages/cirklon2-sequencer)).  The Arduino never sits between any two devices, it simply taps into the message flow alongside them (how this is done depends greatly on your own hardware setup). A router capable of per-port message filtering and routing is required, such as an [iConnectivity MioXL](https://www.iconnectivity.com/mioxl) (what I use), [Conductive Labs MRCC](https://conductivelabs.com/product/mrcc-midi-router-control-center/), a computer running MIDI patchbay-style software, etc.

---



## Table of Contents

1. [CC Reference](#cc-reference)
2. [Juno-106 SysEx Reference](#juno-106-sysex-reference)
3. [Arduino IDE Setup](#arduino-ide-setup)
4. [Installing the MIDI Library](#installing-the-midi-library)
5. [Configuring and Uploading the Sketch](#configuring-and-uploading-the-sketch)
6. [DualMocoLUFA Setup (USB MIDI)](#dualmocoLUFA-setup-usb-midi)
7. [Connecting Everything via a Router](#connecting-everything-via-a-router)
8. [Operation Notes](#operation-notes)
9. [Testing](#testing)

---



## CC Reference

These are the MIDI CC numbers used by the converter, along with their corresponding ranges.

### Sliders / Faders


| CC  | Juno-106 Control      | Value Range |
| --- | --------------------- | ----------- |
| 14  | LFO Rate              | 0 – 127     |
| 15  | LFO Delay Time        | 0 – 127     |
| 22  | DCO LFO               | 0 – 127     |
| 23  | DCO PWM (Pulse Width) | 0 – 127     |
| 24  | DCO Sub               | 0 – 127     |
| 25  | DCO Noise             | 0 – 127     |
| 26  | VCF Frequency         | 0 – 127     |
| 27  | VCF Resonance         | 0 – 127     |
| 28  | VCF Envelope          | 0 – 127     |
| 29  | VCF LFO               | 0 – 127     |
| 30  | VCF Keyboard          | 0 – 127     |
| 31  | VCA Level             | 0 – 127     |
| 102 | ENV Attack            | 0 – 127     |
| 103 | ENV Decay             | 0 – 127     |
| 104 | ENV Sustain           | 0 – 127     |
| 105 | ENV Release           | 0 – 127     |




### Switches


| CC  | Juno-106 Control       | Values                                   | Notes                                               |
| --- | ---------------------- | ---------------------------------------- | --------------------------------------------------- |
| 106 | DCO Range / Octave     | `0` = 16′ `1` = 8′ `2` = 4′              | Mutually exclusive; values above 2 clamp to 2       |
| 107 | DCO Pulse waveform     | `0` = off `1` = on                       |                                                     |
| 108 | DCO Saw / Tri waveform | `0` = off `1` = on                       | Controls the Tri bit in SysEx; panel label says Saw |
| 109 | Chorus                 | `0` = off `1` = Chorus I `2` = Chorus II | Values above 2 clamp to 2                           |
| 110 | DCO PWM Source         | `0` = LFO `1` = Manual                   |                                                     |
| 111 | VCF Envelope Polarity  | `0` = Normal (+) `1` = Inverted (−)      |                                                     |
| 112 | VCA Mode               | `0` = ENV `1` = Gate                     |                                                     |
| 113 | HPF Amount             | `0` = off `1` = 1 `2` = 2 `3` = 3        | Values above 3 clamp to 3                           |


> **Note:** After the Arduino boots, it does not know the Juno's current switch positions. Sending any CC from the 106–113 range before the Juno has sent a state dump will force all switches in that group to the Arduino's default state (all zeros). 
>
> To avoid this, **select any patch or press Manual on the Juno-106 after the Arduino powers up.** The Arduino will receive the full state dump and the built-in LED will turn off to signal it is ready.

---



## Juno-106 SysEx Reference

The data below is reproduced from **[Edy Hinzen's "JUNO-106 CONNECTION"](http://www.hinzen.de/midi/juno-106/howto-02.html)**, an excellent SysEx reference for this legendary synthesizer.

### Individual Parameter Change Format

When a fader or switch changes, the Juno-106 sends:

```
F0  41  32  0n  cc  vv  F7
```


| Byte | Meaning                                     |
| ---- | ------------------------------------------- |
| `F0` | Begin SysEx                                 |
| `41` | Roland manufacturer ID                      |
| `32` | Message type: parameter change              |
| `0n` | MIDI channel, zero-based (channel 1 = `00`) |
| `cc` | Parameter number (see table below)          |
| `vv` | Value                                       |
| `F7` | End of SysEx                                |




### Parameter Numbers


| Parameter | Control                 |
| --------- | ----------------------- |
| `0x00`    | LFO rate                |
| `0x01`    | LFO delay time          |
| `0x02`    | DCO LFO                 |
| `0x03`    | DCO PWM                 |
| `0x04`    | DCO Noise               |
| `0x05`    | VCF Freq                |
| `0x06`    | VCF Res                 |
| `0x07`    | VCF Env                 |
| `0x08`    | VCF LFO                 |
| `0x09`    | VCF Kybd                |
| `0x0A`    | VCA Level               |
| `0x0B`    | ENV A                   |
| `0x0C`    | ENV D                   |
| `0x0D`    | ENV S                   |
| `0x0E`    | ENV R                   |
| `0x0F`    | DCO SUB                 |
| `0x10`    | Switches 1 (bit-packed) |
| `0x11`    | Switches 2 (bit-packed) |




### Switches 1 — Parameter `0x10`


| Bit(s) | Meaning                                   |
| ------ | ----------------------------------------- |
| bit 0  | 16′ on/off                                |
| bit 1  | 8′ on/off                                 |
| bit 2  | 4′ on/off *(bits 0–2 mutually exclusive)* |
| bit 3  | Pulse on/off (1 = on)                     |
| bit 4  | Tri on/off (1 = on)                       |
| bit 5  | 0 = Chorus on                             |
| bit 6  | 0 = Chorus level 2 (if on); 1 = level 1   |


Project encoding summary:


| State      | Packed contribution |
| ---------- | ------------------- |
| 16′        | `0x01`              |
| 8′         | `0x02`              |
| 4′         | `0x04`              |
| Pulse on   | `0x08`              |
| Saw/Tri on | `0x10`              |
| Chorus off | `0x20`              |
| Chorus I   | `0x40`              |
| Chorus II  | `0x00`              |




### Switches 2 — Parameter `0x11` 


| Bit(s)   | Meaning                                                      |
| -------- | ------------------------------------------------------------ |
| bit 0    | 0 = DCO PWM = LFO; 1 = Manual                                |
| bit 1    | 0 = VCF polarity +; 1 = polarity −                           |
| bit 2    | 0 = VCA ENV; 1 = VCA Gate                                    |
| bits 3–4 | `00` = HPF 3; `01` = HPF 2; `10` = HPF 1; `11` = HPF 0 (off) |


Project encoding summary:


| State            | Packed contribution |
| ---------------- | ------------------- |
| PWM LFO          | `0x00`              |
| PWM Manual       | `0x01`              |
| VCF Env normal   | `0x00`              |
| VCF Env inverted | `0x02`              |
| VCA ENV          | `0x00`              |
| VCA Gate         | `0x04`              |
| HPF off / 0      | `0x18`              |
| HPF 1            | `0x10`              |
| HPF 2            | `0x08`              |
| HPF 3            | `0x00`              |




### Bank / Patch Dump Format

When you select a patch or press Manual on the Juno-106, it sends a full 24-byte state dump:

```
F0  41  30/31  0n  pp  [16 slider bytes]  sw1  sw2  F7
```


| Field        | Bytes | Meaning                                                    |
| ------------ | ----- | ---------------------------------------------------------- |
| `F0 41`      | 2     | SysEx start + Roland ID                                    |
| `30` or `31` | 1     | `30` = bank/patch change; `31` = user selected Manual mode |
| `0n`         | 1     | MIDI channel (zero-based)                                  |
| `pp`         | 1     | Patch number (0–63 = Bank A; 64–127 = Bank B)              |
| slider data  | 16    | LFO rate through DCO Sub, in parameter order `0x00`–`0x0F` |
| `sw1`        | 1     | Switches 1 packed byte (parameter `0x10`)                  |
| `sw2`        | 1     | Switches 2 packed byte (parameter `0x11`)                  |
| `F7`         | 1     | End of SysEx                                               |


The Arduino processes this dump and emits CC messages for every value that differs from its current internal state.

---



## Arduino IDE Setup

1. **Download Arduino IDE** from [arduino.cc/en/software](https://www.arduino.cc/en/software). Version 1.8.x and 2.x are both supported.
2. **Open Arduino IDE** and go to **Tools → Board → Arduino AVR Boards → Arduino Uno**.
3. **Select your port:** With the MOSI–GND jumper installed (serial mode), the UNO appears as a serial port.  Select **Tools → Port →** the `/dev/cu.usbmodem...` (macOS/Linux) or `COM#` (Windows) entry.  Remove the jumper after uploading.

---



## Installing the MIDI Library

The sketch requires the **Arduino MIDI Library** by FortySevenEffects (version 5.x recommended).

### Via Library Manager (easiest)

1. In Arduino IDE, go to **Sketch → Include Library → Manage Libraries** (IDE 1.x) or click the **library icon** in the left sidebar (IDE 2.x).
2. In the search box, type: `MIDI I/Os for Arduino`
3. Find the entry published by **FortySevenEffects**.
4. Click **Install**. Accept any dependency prompts.



### Manual installation

1. Download the latest release from [github.com/FortySevenEffects/arduino_midi_library](https://github.com/FortySevenEffects/arduino_midi_library).
2. In Arduino IDE, go to **Sketch → Include Library → Add .ZIP Library** and select the downloaded file.



### Verify installation

After installing, confirm you can find **File → Examples → MIDI Library** in the Arduino IDE. If the examples menu appears, the library is correctly installed.

The sketch uses the following API surface from this library:

```cpp
#include <MIDI.h>
MIDI_CREATE_DEFAULT_INSTANCE();   // creates MIDI on hardware Serial (pins 0/1)

MIDI.begin(MIDI_CHANNEL);         // listen on a specific channel
MIDI.turnThruOff();               // disable automatic MIDI pass-through
MIDI.setHandleControlChange(fn);  // register CC handler
MIDI.setHandleSystemExclusive(fn);// register SysEx handler
MIDI.read();                      // call in loop() — fires handlers as messages arrive
```

No additional configuration of the library is required.

---



## Configuring and Uploading the Sketch



### Set the MIDI channel

Open `juno106cc.ino`. Near the top, find:

```cpp
#define MIDI_CHANNEL 1
```

The Juno-106's MIDI channel is set to `1` by default every time it powers on, so that is our default as well.  If you prefer to set your MIDI channel on the Juno-106 manually each time you power it on, set the value above to the desired channel.

### Upload

1. With the MIDI Library installed and the correct board/port selected, click **Upload** (the right-arrow button) in Arduino IDE.
2. Wait for `Done uploading` to appear in the status bar.
3. Remove the MOSI–GND jumper and power-cycle the Arduino. It will return to USB MIDI mode.

---



## DualMocoLUFA Setup (USB MIDI)

This section covers flashing the DualMocoLUFA firmware onto the 16U2 chip of your Arduino UNO R3. This is a one-time operation.

**Source repository:** [github.com/kuwatay/mocolufa](https://github.com/kuwatay/mocolufa)

> **Note:** You may also do this with a MIDI DIN hat, but that is out of scope of this document.  It is actually a far easier setup, but requires both an extra piece of hardware, as well as taking up at least two more DINs on your MIDI interface/router, as well as needing to be powered, so is far less than ideal.  The method outlined below allows for a single USB cable to do all the work (power and MIDI i/o).

### Step 1 — Install the flashing tool

**macOS / Linux — install** `dfu-programmer`**:**

```bash
# macOS (Homebrew)
brew install dfu-programmer

# Ubuntu / Debian
sudo apt install dfu-programmer
```

**Windows — install Atmel Flip:**

Download from Microchip: [microchip.com/developmenttools/ProductDetails/FLIP](https://www.microchip.com/developmenttools/ProductDetails/FLIP)

---



### Step 2 — Download the firmware

Clone or download the repository:

```bash
git clone https://github.com/kuwatay/mocolufa.git
```

The compiled hex file is in the repository. Check the repo's README for the exact filename — it will be named something like `dualMoco.hex` or `mocoLUFA.hex`.

---



### Step 3 — Enter DFU mode on the 16U2

The ATmega16U2 must be placed into its USB DFU bootloader mode before it will accept new firmware. This requires holding the HWB line low while the chip resets.

**On the Arduino UNO R3, the 16U2 has a 6-pin ICSP header located near the USB connector** (separate from the larger ICSP header near the digital pins, which is for the main ATmega328P).

```
16U2 ICSP header pinout (near USB port):

  [ MISO ] [ VCC ]
  [ SCK  ] [ MOSI ]  <-- pin 4 (MOSI / HWB)
  [ RST  ] [ GND ]   <-- pin 5 (RST), pin 6 (GND)
```

To enter DFU mode:

1. **Disconnect the Arduino from USB.**
2. Using a jumper wire, **bridge RST (pin 5) to GND (pin 6)** on the 16U2 ICSP header — do not release yet.
3. Also **bridge MOSI (pin 4) to GND (pin 6)** — hold both.
4. **Reconnect USB** while holding both connections.
5. **Release RST** (pin 5 to GND bridge) first.
6. **Release MOSI** (pin 4 to GND bridge) second.

The board should now enumerate as `Arduino Uno DFU` in your system's device list. If it does not appear this way, repeat the sequence — timing can take a few tries.

> **Note:** Some UNO R3 boards have a solder jumper or test pad labeled **J2** or **HWB** that simplifies this. Consult your board's silkscreen or schematic.

---



### Step 4 — Flash the firmware

**macOS / Linux:**

```bash
cd mocolufa

# Erase existing firmware
dfu-programmer atmega16u2 erase

# Flash DualMocoLUFA
dfu-programmer atmega16u2 flash dualMoco.hex

# Reset the chip
dfu-programmer atmega16u2 reset
```

Replace `dualMoco.hex` with the actual filename from the repository.

**Windows (Atmel Flip):**

1. Open Atmel Flip.
2. Go to **Device → Select** and choose `ATmega16U2`.
3. Go to **Settings → Communication → USB** and click **Open**.
4. Click the **Load HEX File** button and select the `.hex` file.
5. Click **Run** to flash.
6. Click **Start Application** when complete.

---



### Step 5 — Verify and use

1. **Disconnect and reconnect USB** (no jumper on the ICSP header).
2. The device should appear in your system as `kuwatay@nifty.com MocoLUFA` and be recognized as a USB MIDI device without any driver installation.
3. Open your DAW, sequencer, or system MIDI settings to confirm the device is visible.

---



### Switching between MIDI mode and upload mode

After DualMocoLUFA is installed, a **jumper on pins 4–6 of the 16U2 ICSP header** (MOSI to GND) controls which mode the Arduino uses at boot:

```
No jumper  →  USB MIDI mode  (Juno converter active)
Jumper     →  USB Serial mode (Arduino IDE can upload sketches)
```

**To upload a new sketch:**

1. Short MOSI (pin 4) to GND (pin 6) on the 16U2 ICSP header.
2. Power-cycle the Arduino (unplug and replug USB).
3. It now appears as a standard serial port — upload the sketch from Arduino IDE normally.
4. After uploading, remove the jumper and power-cycle again.
5. The Arduino returns to USB MIDI mode.

> The sketch comment shows the physical pin location on the UNO R3:
>
> ```
>                              __________
>                             | USB PORT |
>                              __________
>
>                       O X X  <-- short the top-left two pins
>                       O O O
> ```

---



## Connecting Everything via a Router

The Arduino, the Juno-106, and your sequencer all plug into the router as independent devices. The router's routing and filter rules determine what each device sends and receives. The Arduino never handles traffic it isn't meant to see.

> **Note: The Juno-106 has a MIDI "Function"** switch on the back, this ***needs*** to be set to position "III" (All) for SysEx i/o

**Typical router configuration:**

```
Juno-106 MIDI OUT  ──►  MIDI Router  ~SysEx only──►  Arduino IN
Arduino OUT        ──►  MIDI Router  ~SysEx only──►  Juno-106 MIDI IN
Arduino OUT        ──►  MIDI Router  ~CC only─────►  Sequencer IN
Sequencer OUT      ──►  MIDI Router  ~CC only─────►  Arduino IN

Juno-106 MIDI OUT  ──►  MIDI Router  (all other MIDI)──►  Cirklon IN
Cirklon OUT        ──►  MIDI Router  (all other MIDI)──►  Juno-106 MIDI IN
```

The Juno-106 and sequencer should be set up to communicate directly with each other through the router for notes, clock, and anything else as normal, the Arduino is simply an additional device on the router designed to intercept and inject SysEx/CC on the side.

> **Filter carefully.** Without message-type filtering, the router may echo the Arduino's SysEx output back to the Arduino's input (or the sequencer's CC output back to itself). Most routers handle this with per-route message type filters or port isolation rules.

The Arduino plugs into a USB host port on your router (e.g. MioXL USB host port) or into a computer running patchbay software. It appears as `kuwatay@nifty.com MocoLUFA`. No drivers needed.

```
Router USB host port ────► Arduino
```

---



## Operation Notes



### LED indicator

The built-in LED (pin 13) signals converter state:


| LED     | Meaning                                                            |
| ------- | ------------------------------------------------------------------ |
| **ON**  | Booted but not yet synchronized — switch CCs (106–113) are blocked |
| **OFF** | Juno-106 state dump received — all CCs active                      |


After powering up, **select any patch or press Manual on the Juno-106** to send a state dump. The LED will go off and the converter is fully operational.

### Why the LED guard exists

Juno-106 switch controls (octave, chorus, etc.) are packed into shared SysEx bytes. Setting one switch requires the converter to send the complete byte, including values for all other switches in the same group. If the Arduino does not know the Juno's current state, it will overwrite those other switches with incorrect values the moment any switch CC arrives. The LED guard prevents this.

### Slider CCs

Slider CCs (14–31, 102–105) are fully independent — each maps to its own SysEx parameter byte and work immediately on boot without any state synchronization.

### Duplicate suppression

The converter tracks current Juno state internally and only sends a converted message when a value actually changes. This reduces MIDI traffic and prevents feedback loops. Side effect: the very first CC with value `0` after boot may be ignored if the stored state also starts at zero.

### No MIDI thru

MIDI thru is explicitly disabled. Notes, clock, pitch bend, and unmapped CCs are not forwarded in either direction.

### MIDI channel

As mentioned above, both the converter and the Juno-106 must be set to the same MIDI channel. Change `#define MIDI_CHANNEL 1` in the sketch to match.

---



## Testing

The test script uses the **unimidi** gem to communicate with the Arduino over USB MIDI.

### Prerequisites

You need Ruby 2.7 or later. Check with:

```bash
ruby --version
```

Install the MIDI gem (one-time):

```bash
gem install unimidi
```

---



### `juno106cc_spec.rb` — Black-box device test

This is the primary end-user validation script. It tests the converter purely from the outside.  It starts with bank change tests to initialize the device, then exercises slider and switch CCs.  I built this primarily for my own peace of mind, but you could just as easily YOLO that shit and test on your actual MIDI hardware (at your own risk)! :D

**Default ports:** both `--input` and `--output` default to `kuwatay@nifty.com MocoLUFA`, which is the device name for a DualMocoLUFA-flashed UNO.

**Discover available ports:**

```bash
ruby juno106cc_spec.rb --list-ports
```

**Run with defaults (DualMocoLUFA device):**

```bash
ruby juno106cc_spec.rb
```

**Run with explicit port names:**

```bash
ruby juno106cc_spec.rb --input "MocoLUFA" --output "MocoLUFA"
```

**Dry-run (count tests without opening MIDI ports):**

```bash
ruby juno106cc_spec.rb --dry-run
```

**Available flags:**


| Flag                | Default                      | Description                                      |
| ------------------- | ---------------------------- | ------------------------------------------------ |
| `--input NAME`      | `kuwatay@nifty.com MocoLUFA` | MIDI port to read SysEx/CC from (Arduino output) |
| `--output NAME`     | `kuwatay@nifty.com MocoLUFA` | MIDI port to send CCs to (Arduino input)         |
| `--channel N`       | `1`                          | MIDI channel                                     |
| `--timeout SECONDS` | `0.25`                       | How long to wait for a response per test         |
| `--verbose`         | off                          | Print each assertion result                      |
| `--keep-going`      | off                          | Continue after failures instead of aborting      |
| `--list-ports`      | —                            | List available MIDI ports and exit               |
| `--dry-run`         | —                            | Count tests without opening ports                |


**What the test does:**

1. **Bank change tests (3 tests):** Sends full Juno-106 bank dump SysEx messages with known parameter values and verifies the Arduino emits the correct CC messages. These run first and serve as the state initialization step — after them the Arduino is fully synchronized.
2. **Slider tests:** Sends sampled CC values (0, 64, 127, plus a few random mid-range values) for each of the 16 slider controls and verifies the expected SysEx response.
3. **Switch tests:** Sends every valid value and at least one out-of-bounds value for each switch CC and verifies the expected packed SysEx byte.

**Expected output (passing):**

```
=== Bank change tests ===
  PASS  Bank A patch 17
  PASS  Manual mode
  PASS  Bank B patch 70

=== Slider tests ===
  PASS  CC 14 (LFO Rate) value 0
  ...

=== Switch tests ===
  PASS  CC 106 (Octave) value 0
  ...

42 / 42 passed | 0 failed
ALL PASS
```

**On failure:**

```
  FAIL  CC 109 (Chorus) value 1
        expected: F0 41 32 00 10 61 F7
        got:      F0 41 32 00 10 41 F7
```

