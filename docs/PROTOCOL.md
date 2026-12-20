# How BudsBar talks to the earbuds

This page is for people who want to change BudsBar, add another FreeBuds model, or just see how it works.
You don't need any of it to use the app.

## The short version

When the earbuds are connected to a Mac they offer a second Bluetooth channel next to the audio one, a
plain serial line (RFCOMM channel 1, listed as "Serial Port"). Over it, the Mac and the earbuds exchange
small request and reply messages: "what's your battery level?", "set noise control to awareness", and so on.
BudsBar opens that channel, asks for every setting once, and then listens for changes.

Only one program on the Mac can hold the channel at a time. That's why the testing commands below ask
you to quit the menu bar app first.

## Where things are in the code

| File | What's in it |
| --- | --- |
| `Sources/Protocol.swift` | The message format and the list of command numbers |
| `Sources/Link.swift` | Opening the channel, sending, waiting for replies |
| `Sources/Buds.swift` | Every setting: how it's read, how it's changed |
| `Sources/MenuView.swift`, `SettingsView.swift`, `Components.swift` | The popover and the settings window |
| `Sources/HotKeys.swift`, `Services.swift` | Keyboard shortcuts, the on-screen indicator, the low-battery alert |
| `Sources/Intents.swift` | Actions for the Shortcuts app and Siri |
| `Sources/SelfTest.swift` | The built-in tests described below |

## The message format

Each message is one frame:

    5A | length (2 bytes) | 00 | service | command | parameters… | checksum (2 bytes)

Parameters are a list of `type, length, value` entries. The checksum is CRC-16/XMODEM over everything
before it. In the notes below, `2B04 [1]=02 04` means service `2B`, command `04`, with parameter 1 set to
the bytes `02 04`.

## Notes on particular settings

These took some finding, so they're written down here.

- **Noise control.** Read with `2B2A`, written with `2B04 [1]=mode level`. A level of `FF` keeps whatever
  level the earbuds remember for that mode. Parameter 2 of the `2B2A` reply is the strength of Adaptive
  awareness (0 to 10); it's written as `2B04 [1]=02 04 [3]=01 [4]=n`.
- **Feature switches.** One command, `2BB4 [1]=id [2]=value`, covers many on/off settings: adaptive volume
  (2), smart charge (4), cancelling with one earbud (5), tip type (8: 1 silicone, 2 memory foam), head
  control (11, with the nod and shake actions in parameters 3 and 4), the charging case tone (16, a 12-byte
  record), spatial audio (24) and conversation awareness (27).
- **Per-side gestures.** Pinch and hold, triple tap and press and hold are set per earbud. Writing only one
  side didn't always take effect on the Pro 5, so BudsBar always sends both sides in one message.
- **Tip fit test.** `2B26 [1]` starts it. The earbuds answer with `2B27 [1]`: 0 or 1 for a good or poor fit
  on the left, 2 or 3 for the right, 4 or 5 when it's too noisy to tell. `2B26 [3]` ends the test.
- **Find earbuds.** `2B5D [1]=side 0` starts the ring and `side 1` stops it (side 0 is left, 1 is right).
  `2B5E` reports whether an earbud is ringing.
- **Equalizer.** The "Classical" preset has no ordinary preset number; it's sent as a custom curve with the
  id 201.
- **Paired devices.** The earbuds list Bluetooth addresses byte-reversed compared with how macOS shows them.

Things the Pro 5 turns down: asking which voice prompt language is set (`2B51`), syncing the volume with a
phone (`2B7F`) and hearing-health alerts (`2BAD`).

## What has been tested

All of this was checked on a real pair of FreeBuds Pro 5 running firmware 7.0.0.350, and the commands were
compared with what the official Android app (HUAWEI Audio Connect 2.0.2.370) sends for the same model.

- Every setting is stored by the earbuds and reads back correctly.
- Confirmed by ear or by hand: noise control modes and levels, equalizer, spatial audio, pause on removal,
  pinch, swipe, pinch and hold on each side, ringing each earbud, the tip fit test, the charging case tone,
  keyboard shortcuts, the low-battery notification and the Shortcuts actions.
- Stored correctly but not confirmed by behaviour: adaptive volume, cancelling with one earbud, low latency,
  connection priority, the in-call and tap gestures, voice prompt language, and connecting, disconnecting or
  unpairing other devices.
- Conversation awareness is stored but never had an audible effect in testing.

## Testing tools

The app has a few commands for testing from Terminal. Quit the menu bar app before using them.

    BudsBar.app/Contents/MacOS/BudsBar --dump

Connects, prints every message and every setting it read, and exits. The best first step when adding a model.

    BudsBar.app/Contents/MacOS/BudsBar --selftest

Changes every setting through the app's own code, reads it back, prints PASS or FAIL for each, and puts
everything back. It takes about eight minutes, and you'll hear the modes change. Wear both earbuds: out of
your ears they ignore fixed noise control levels, and those steps fail.

    BudsBar.app/Contents/MacOS/BudsBar --intents

Runs every Shortcuts action against the earbuds and restores what was there.

    BudsBar.app/Contents/MacOS/BudsBar --snapshot <folder>

Saves a picture of every screen, which is how the images in the README were made.

The running app also keeps a log of its Bluetooth traffic in `~/Library/Logs/BudsBar.log`, started fresh
each time it opens.

## Adding another model

Other FreeBuds use the same message format with a different set of commands and option numbers. A good
way in: run `--dump` with your earbuds, see which requests go unanswered or come back odd, and compare
with the model's driver in [OpenFreebuds](https://github.com/melianmiko/OpenFreebuds), which covers many
more models than BudsBar does.
