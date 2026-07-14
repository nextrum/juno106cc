# Juno-106 CC ↔ SysEx Converter

An Arduino UNO R3 sketch that translates MIDI CC messages into Roland Juno-106 parameter SysEx, and translates incoming Juno-106 SysEx back into MIDI CC. Designed for sequencers and controllers that handle CC automation more easily than SysEx — such as the Cirklon.

> **This device is a sidecar translator, not an inline device.** The Juno-106 and your sequencer plug into your MIDI router as they normally would. The Arduino also plugs into the router as its own independent device. The router is configured to send Juno SysEx to the Arduino and send Arduino CC output to the sequencer — and vice versa. The Arduino never sits between any two devices; it just taps into the message flow alongside them. A router capable of per-port message filtering and routing is required — such as an iConnectivity MioXL, Conductive Labs MRCC, or a computer running MIDI patchbay software.

---

## Table of Contents

1. [CC Reference](#cc-reference)
2. [Juno-106 SysEx Reference](#juno-106-sysex-reference)
3. [Hardware Options](#hardware-options)
4. [Arduino IDE Setup](#arduino-ide-setup)
5. [Installing the MIDI Library](#installing-the-midi-library)
6. [Configuring and Uploading the Sketch](#configuring-and-uploading-the-sketch)
7. [DualMocoLUFA Setup (USB MIDI)](#dualmocoLUFA-setup-usb-midi)
8. [Connecting to the Juno-106](#connecting-to-the-juno-106)
9. [Operation Notes](#operation-notes)
10. [Testing](#testing)

---

## CC Reference

These are the MIDI CC numbers used by the converter. The Juno-106 does not natively use these CCs — they are this project's mapping choices. Send any of these from your sequencer or controller to control the corresponding Juno-106 parameter via SysEx.

### Sliders / Faders

| CC | Juno-106 Control | Value Range | Notes |
|---:|---|---:|---|
| 14 | LFO Rate | 0 – 127 | |
| 15 | LFO Delay Time | 0 – 127 | |
| 22 | DCO LFO | 0 – 127 | |
| 23 | DCO PWM (Pulse Width) | 0 – 127 | |
| 24 | DCO Sub | 0 – 127 | |
| 25 | DCO Noise | 0 – 127 | |
| 26 | VCF Frequency | 0 – 127 | |
| 27 | VCF Resonance | 0 – 127 | |
| 28 | VCF Envelope | 0 – 127 | |
| 29 | VCF LFO | 0 – 127 | |
| 30 | VCF Keyboard | 0 – 127 | |
| 31 | VCA Level | 0 – 127 | |
| 102 | ENV Attack | 0 – 127 | |
| 103 | ENV Decay | 0 – 127 | |
| 104 | ENV Sustain | 0 – 127 | |
| 105 | ENV Release | 0 – 127 | |

### Switches

Switch CCs map to specific positions on the Juno-106 panel. Values outside the listed range are clamped to the maximum.

| CC | Juno-106 Control | Values | Notes |
|---:|---|---|---|
| 106 | DCO Range / Octave | `0` = 16′ &nbsp; `1` = 8′ &nbsp; `2` = 4′ | Mutually exclusive; values above 2 clamp to 2 |
| 107 | DCO Pulse waveform | `0` = off &nbsp; `1` = on | |
| 108 | DCO Saw / Tri waveform | `0` = off &nbsp; `1` = on | Controls the Tri bit in SysEx; panel label says Saw |
| 109 | Chorus | `0` = off &nbsp; `1` = Chorus I &nbsp; `2` = Chorus II | Values above 2 clamp to 2 |
| 110 | DCO PWM Source | `0` = LFO &nbsp; `1` = Manual | |
| 111 | VCF Envelope Polarity | `0` = Normal (+) &nbsp; `1` = Inverted (−) | |
| 112 | VCA Mode | `0` = ENV &nbsp; `1` = Gate | |
| 113 | HPF Amount | `0` = off &nbsp; `1` = 1 &nbsp; `2` = 2 &nbsp; `3` = 3 | Values above 3 clamp to 3 |

> **Important — switch state sync:** After the Arduino boots, it does not know the Juno's current switch positions. Sending any CC from the 106–113 range before the Juno has sent a state dump will force all switches in that group to the Arduino's assumed state (all zeros). To avoid this, **select any patch or press Manual on the Juno-106 after the Arduino powers up.** The Arduino will receive the full state dump and the built-in LED will turn off to signal it is ready.

---

## Juno-106 SysEx Reference

The data below is reproduced from **Edy Hinzen's "JUNO-106 CONNECTION"**, the authoritative SysEx reference for this synthesizer.

> Original URL: http://www.hinzen.de/midi/juno-106/howto-02.html

### Individual Parameter Change Format

When a fader or switch changes, the Juno-106 sends:

```
F0  41  32  0n  cc  vv  F7
```

| Byte | Meaning |
|---|---|
| `F0` | Begin SysEx |
| `41` | Roland manufacturer ID |
| `32` | Message type: parameter change |
| `0n` | MIDI channel, zero-based (channel 1 = `00`) |
| `cc` | Parameter number (see table below) |
| `vv` | Value |
| `F7` | End of SysEx |

### Parameter Numbers

| Parameter | Control |
|---|---|
| `0x00` | LFO rate |
| `0x01` | LFO delay time |
| `0x02` | DCO LFO |
| `0x03` | DCO PWM |
| `0x04` | DCO Noise |
| `0x05` | VCF Freq |
| `0x06` | VCF Res |
| `0x07` | VCF Env |
| `0x08` | VCF LFO |
| `0x09` | VCF Kybd |
| `0x0A` | VCA Level |
| `0x0B` | ENV A |
| `0x0C` | ENV D |
| `0x0D` | ENV S |
| `0x0E` | ENV R |
| `0x0F` | DCO SUB |
| `0x10` | Switches 1 (bit-packed) |
| `0x11` | Switches 2 (bit-packed) |

### Switches 1 — Parameter `0x10` (Hinzen bit definitions)

| Bit(s) | Meaning |
|---|---|
| bit 0 | 16′ on/off |
| bit 1 | 8′ on/off |
| bit 2 | 4′ on/off *(bits 0–2 mutually exclusive)* |
| bit 3 | Pulse on/off (1 = on) |
| bit 4 | Tri on/off (1 = on) |
| bit 5 | 0 = Chorus on |
| bit 6 | 0 = Chorus level 2 (if on); 1 = level 1 |

Project encoding summary:

| State | Packed contribution |
|---|---:|
| 16′ | `0x01` |
| 8′ | `0x02` |
| 4′ | `0x04` |
| Pulse on | `0x08` |
| Saw/Tri on | `0x10` |
| Chorus off | `0x20` |
| Chorus I | `0x40` |
| Chorus II | `0x00` |

### Switches 2 — Parameter `0x11` (Hinzen bit definitions)

| Bit(s) | Meaning |
|---|---|
| bit 0 | 0 = DCO PWM = LFO; 1 = Manual |
| bit 1 | 0 = VCF polarity +; 1 = polarity − |
| bit 2 | 0 = VCA ENV; 1 = VCA Gate |
| bits 3–4 | `00` = HPF 3; `01` = HPF 2; `10` = HPF 1; `11` = HPF 0 (off) |

Project encoding summary:

| State | Packed contribution |
|---|---:|
| PWM LFO | `0x00` |
| PWM Manual | `0x01` |
| VCF Env normal | `0x00` |
| VCF Env inverted | `0x02` |
| VCA ENV | `0x00` |
| VCA Gate | `0x04` |
| HPF off / 0 | `0x18` |
| HPF 1 | `0x10` |
| HPF 2 | `0x08` |
| HPF 3 | `0x00` |

### Bank / Patch Dump Format

When you select a patch or press Manual on the Juno-106, it sends a full 24-byte state dump:

```
F0  41  30/31  0n  pp  [16 slider bytes]  sw1  sw2  F7
```

| Field | Bytes | Meaning |
|---|---|---|
| `F0 41` | 2 | SysEx start + Roland ID |
| `30` or `31` | 1 | `30` = bank/patch change; `31` = user selected Manual mode |
| `0n` | 1 | MIDI channel (zero-based) |
| `pp` | 1 | Patch number (0–63 = Bank A; 64–127 = Bank B) |
| slider data | 16 | LFO rate through DCO Sub, in parameter order `0x00`–`0x0F` |
| `sw1` | 1 | Switches 1 packed byte (parameter `0x10`) |
| `sw2` | 1 | Switches 2 packed byte (parameter `0x11`) |
| `F7` | 1 | End of SysEx |

The Arduino processes this dump and emits CC messages for every value that differs from its current internal state.

---

## Hardware Options

The Arduino plugs into your MIDI router as one device among several — alongside the Juno-106 and your sequencer, not between them. The router handles all the routing decisions: which SysEx gets forwarded to the Arduino, which CCs get forwarded to the sequencer, and so on. The Arduino itself has no routing logic.

**Your router needs to support:**
- Routing MIDI between specific ports (so the Arduino only sees what it's meant to see)
- Per-port message type filtering (pass SysEx to Arduino, block it from sequencer; pass CC from Arduino to sequencer, block its SysEx from sequencer)
- MIDI channel filtering is also helpful

**Common options:**
- **Hardware routers:** iConnectivity MioXL, Conductive Labs MRCC, iConnectivity mio4
- **Computer-based:** DAW or MIDI patchbay software (MIDI-OX on Windows, MIDIPipe on macOS, etc.) with the Arduino appearing as a USB MIDI device

---

### Option A — Standard DIN MIDI (no firmware changes required)

The sketch uses `MIDI_CREATE_DEFAULT_INSTANCE()`, which creates a MIDI interface on the Arduino's hardware serial port (TX = pin 1, RX = pin 0). This works out of the box on any Arduino UNO R3 with a standard 5-pin DIN MIDI circuit.

**What you need:**
- Arduino UNO R3
- Two 5-pin DIN MIDI connectors (one IN, one OUT)
- Standard MIDI interface circuit components (see below)
- A MIDI router or computer to sit between the Arduino, the Juno-106, and your sequencer
- MIDI cables

**MIDI OUT circuit** (Arduino → MIDI router or Juno-106 MIDI IN):

```
Arduino pin 1 (TX) ──── 220Ω ──── DIN pin 5
+5V                 ──── 220Ω ──── DIN pin 4
GND                 ────────────── DIN pin 2 (shield)
```

**MIDI IN circuit** (MIDI router or Juno-106 MIDI OUT → Arduino):

A signal isolator (optocoupler) is required on the input to protect the Arduino. The most common component is the **6N138** or **H11L1**:

```
DIN pin 4  ──── 220Ω ──── optocoupler anode
DIN pin 5  ────────────── optocoupler cathode
optocoupler output ──── Arduino pin 0 (RX)
```

Full resistor values and decoupling capacitor placement vary by optocoupler. Refer to the MIDI.org electrical specification or an established Arduino MIDI shield schematic for the exact values.

> **Tip:** Pre-made MIDI shields for Arduino (available from SparkFun, Adafruit, and others) include the correct DIN connectors and circuit already assembled and are the easiest route for Option A.

> **Upload caveat:** Pins 0 and 1 are shared between hardware serial and the USB-serial bridge. Disconnect MIDI cables from these pins before uploading a new sketch, or the upload will fail.

---

### Option B — USB MIDI with DualMocoLUFA (recommended)

The Arduino UNO R3 has a second microcontroller — the **ATmega16U2** — that acts as the USB interface. By default it runs firmware that makes the UNO appear as a USB serial port. **DualMocoLUFA** replaces that firmware so the UNO can act as a **class-compliant USB MIDI device**, eliminating the need for DIN connectors or drivers.

**What you need:**
- Arduino UNO R3 (must have the 16U2 USB chip — Nano and Mega are not compatible with this procedure)
- A computer with `dfu-programmer` (macOS/Linux) or Atmel Flip (Windows)
- A short jumper wire or header pin

**The device appears as:** `kuwatay@nifty.com MocoLUFA`

DualMocoLUFA supports two modes, switchable via a jumper on the 16U2's ICSP header (the 6-pin header near the USB port):

| Jumper on MOSI–GND (pins 4–6 of 16U2 ICSP) | Mode |
|---|---|
| **Open** (no jumper) | USB MIDI — Juno converter is active |
| **Shorted** | USB Serial — Arduino IDE can upload sketches |

Setup instructions are in the [DualMocoLUFA Setup](#dualmocoLUFA-setup-usb-midi) section below.

---

## Arduino IDE Setup

1. **Download Arduino IDE** from [arduino.cc/en/software](https://www.arduino.cc/en/software). Version 1.8.x and 2.x are both supported.

2. **Open Arduino IDE** and go to **Tools → Board → Arduino AVR Boards → Arduino Uno**.

3. **Select your port:**
   - Option A (DIN MIDI): **Tools → Port →** the `/dev/cu.usbmodem...` (macOS/Linux) or `COM#` (Windows) entry that appears when the UNO is plugged in.
   - Option B (DualMocoLUFA): With the MOSI–GND jumper installed (serial mode), the UNO appears as a serial port. Select it here. Remove the jumper after uploading.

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

Change `1` to whatever MIDI channel your Juno-106 is set to receive and transmit on. The Juno-106's MIDI channel is set via the panel's MIDI section. Both the Arduino and your sequencer must use the same channel.

### Upload

1. With the MIDI Library installed and the correct board/port selected, click **Upload** (the right-arrow button) in Arduino IDE.
2. Wait for `Done uploading` to appear in the status bar.
3. If using Option B (DualMocoLUFA): remove the MOSI–GND jumper, then power-cycle the Arduino. It will return to USB MIDI mode.

---

## DualMocoLUFA Setup (USB MIDI)

This section covers flashing the DualMocoLUFA firmware onto the 16U2 chip of your Arduino UNO R3. This is a one-time operation.

**Source repository:** [github.com/kuwatay/mocolufa](https://github.com/kuwatay/mocolufa)

---

### Step 1 — Install the flashing tool

**macOS / Linux — install `dfu-programmer`:**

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
>                       O 0 0  <-- short the top-left two pins
>                       O O O
> ```

---

## Connecting Everything via a Router

The Arduino, the Juno-106, and your sequencer all plug into the router as independent devices. The router's routing and filter rules determine what each device sends and receives. The Arduino never handles traffic it isn't meant to see.

**Typical router configuration:**

```
Juno-106 MIDI OUT  ──►  Router  ──SysEx only──►  Arduino IN
Arduino OUT        ──►  Router  ──SysEx only──►  Juno-106 MIDI IN
Arduino OUT        ──►  Router  ──CC only────►  Sequencer IN
Sequencer OUT      ──►  Router  ──CC only────►  Arduino IN
```

The Juno-106 and sequencer also communicate with each other through the router for notes, clock, and anything else — the Arduino is simply an additional device on the router that intercepts and injects SysEx/CC on the side.

> **Filter carefully.** Without message-type filtering, the router may echo the Arduino's SysEx output back to the Arduino's input (or the sequencer's CC output back to itself). Most routers handle this with per-route message type filters or port isolation rules.

### Option A (DIN MIDI)

Wire the Arduino's DIN ports to two DIN ports on your router. The router handles all routing from there.

```
Router DIN port ──MIDI cable──► Arduino DIN IN  (RX, pin 0)
Arduino DIN OUT ──MIDI cable──► Router DIN port (TX, pin 1)
```

### Option B (USB MIDI via DualMocoLUFA)

The Arduino plugs into a USB host port on your router (e.g. MioXL USB host port) or into a computer running patchbay software. It appears as `kuwatay@nifty.com MocoLUFA`. No DIN connectors or drivers needed.

```
Router USB host port ──USB cable──► Arduino
```

Configure the router exactly as above — just substitute the Arduino's USB MIDI port for a DIN port in the routing rules.

---

## Operation Notes

### LED indicator

The built-in LED (pin 13) signals converter state:

| LED | Meaning |
|---|---|
| **ON** | Booted but not yet synchronized — switch CCs (106–113) are blocked |
| **OFF** | Juno-106 state dump received — all CCs active |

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

Both the converter and the Juno-106 must be set to the same MIDI channel. Change `#define MIDI_CHANNEL 1` in the sketch to match.

---

## Testing

Two Ruby test scripts are included. Both use the **unimidi** gem to communicate with the Arduino over USB MIDI.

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

### Before running any test

1. **Flash and connect the Arduino** — sketch uploaded, DualMocoLUFA active, USB cable plugged in, Juno-106 connected via MIDI.
2. **Power up the Juno-106** — the Arduino LED will be **ON** at this point.
3. **Select any patch (or press Manual) on the Juno-106** — this sends a state dump to the Arduino. The LED goes **OFF** to confirm the Arduino is synchronized and ready.

> Do not send switch CCs (106–113) while the LED is on. The Arduino blocks them until it has received a state dump.

---

### `juno106cc_spec.rb` — Black-box device test

This is the primary end-user validation script. It tests the converter purely from the outside — no knowledge of the Arduino sketch internals. It starts with bank change tests to initialize the device, then exercises slider and switch CCs.

**Default ports:** both `--input` and `--output` default to `kuwatay@nifty.com MocoLUFA`, which is the device name for a DualMocoLUFA-flashed UNO. If that is your setup, no port flags are needed.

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

| Flag | Default | Description |
|---|---|---|
| `--input NAME` | `kuwatay@nifty.com MocoLUFA` | MIDI port to read SysEx/CC from (Arduino output) |
| `--output NAME` | `kuwatay@nifty.com MocoLUFA` | MIDI port to send CCs to (Arduino input) |
| `--channel N` | `1` | MIDI channel |
| `--timeout SECONDS` | `0.25` | How long to wait for a response per test |
| `--verbose` | off | Print each assertion result |
| `--keep-going` | off | Continue after failures instead of aborting |
| `--list-ports` | — | List available MIDI ports and exit |
| `--dry-run` | — | Count tests without opening ports |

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

---

### `juno106cc_spec.rb` — Full implementation-level test

This script covers every CC value in the mapping spec (`juno106cc_spec.yml`) and also tests that unmapped CCs do not trigger any SysEx output. It runs a larger number of assertions and is intended for verifying the sketch after code changes.

**Run (specify ports explicitly — no default port names):**

```bash
ruby juno106cc_spec.rb --input "MocoLUFA" --output "MocoLUFA"
```

**Dry-run to preview test count:**

```bash
ruby juno106cc_spec.rb --dry-run
```

**Available flags:**

| Flag | Default | Description |
|---|---|---|
| `--input NAME` | *(required)* | MIDI port for Arduino output |
| `--output NAME` | *(required)* | MIDI port for Arduino input |
| `--spec PATH` | `juno106cc_spec.yml` | Path to spec YAML |
| `--channel N` | `1` | MIDI channel |
| `--timeout SECONDS` | `0.25` | Per-test response timeout |
| `--verbose` | off | Print each assertion |
| `--keep-going` | off | Continue after failures |
| `--list-ports` | — | List ports and exit |
| `--dry-run` | — | Count tests without opening ports |

**Default test coverage:**

| Category | Assertions |
|---|---|
| 16 slider controls × sampled values | ~2048 (exact count varies — 3 fixed + 3 random per slider) |
| Individual switch CC values | 20 |
| All packed `0x10` combinations | 36 |
| All packed `0x11` combinations | 32 |
| Unmapped CC negative tests | 416 |

> The spec primes each control before testing to avoid false failures from the duplicate-suppression behavior. The Juno-106 **must have already sent a state dump** (LED off) before running this test, or switch CC tests will fail silently because the Arduino blocks them.

---

| File | Purpose |
|---|---|
| `juno106cc.ino` | Arduino sketch |
| `juno106_spec.yml` | Canonical SysEx fixture used by the Ruby test runner |
| `juno106cc_spec.rb` | Hardware integration test runner (CC → SysEx) |
| `README.md` | Original developer-focused README |
| `README.md` | This file |
