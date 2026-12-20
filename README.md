# BudsBar

**Control your HUAWEI FreeBuds Pro 5 from the Mac menu bar.**

<p align="center">
  <img src="docs/images/bar-opened.png" width="360" alt="BudsBar open from the Mac menu bar: battery rings for both earbuds and the case, noise control buttons, and tiles for equalizer, spatial audio, low latency and adaptive volume">
</p>

Huawei makes a phone app for its earbuds but nothing for the Mac. On a Mac they work as plain Bluetooth
headphones: you can't see the battery, switch noise cancelling, or change what a pinch does without
reaching for your phone.

BudsBar fixes that. It sits in the menu bar, talks to the earbuds directly, and gives you the settings
you'd otherwise open the phone app for.

## What it does

**From the menu bar**

- Battery level of each earbud and the case, and whether they're in your ears
- Noise cancelling, awareness or off, with the level for each
- Equalizer preset, spatial audio, low latency and adaptive volume, one click each

**From the keyboard, without opening anything**

- Shortcuts that work in any app, for example one key to flip between noise cancelling and awareness
- A small on-screen indicator confirms the change

<p align="center">
  <img src="docs/images/hud.png" width="150" alt="The on-screen indicator that appears after a keyboard shortcut">
</p>

**In the settings window**

- **Sound:** every built-in equalizer preset, plus up to three of your own with a 10-band editor
- **Gestures:** what pinch, pinch and hold, swipe and tap do, and nodding or shaking your head to answer or decline a call
- **Fit & Find:** a tip fit test, your tip type, and ringing a misplaced earbud
- **Devices:** the phones and computers your earbuds know, and which one they prefer
- **Extras:** pause when you take an earbud out, smart charging, the charging case tone, the voice prompt language

**Mac extras the phone app doesn't have**

- A notification when an earbud or the case is running low
- Actions for the Shortcuts app and Siri: switch noise control, pick an equalizer preset, set spatial audio, check the battery

<p align="center">
  <img src="docs/images/overview.png" width="400" alt="The Overview pane of the settings window">
  <img src="docs/images/general.png" width="400" alt="The General pane: menu bar display, low battery notification and keyboard shortcuts">
</p>

## Before you install

- You need a Mac running **macOS 15 or later**.
- Your earbuds must already be paired with the Mac in **System Settings › Bluetooth**.
- BudsBar has been built for and tested on the **FreeBuds Pro 5**. Other FreeBuds models speak a similar
  language, but have different settings, so expect gaps or things that don't work. Reports are welcome.

## Install

1. Download **BudsBar-1.0.zip** from the [latest release](https://github.com/CyperDem0n/BudsBar/releases/latest).
2. Unzip it and drag **BudsBar** into your **Applications** folder.
3. Open it. Look for the earbuds icon in the menu bar.

**The first time you open it, macOS will stop you.** BudsBar is a small independent app and isn't registered
with Apple, so you'll see a message that it can't be verified. To let it through, once:

1. Click **Done** on that message.
2. Open **System Settings › Privacy & Security** and scroll down.
3. Next to "BudsBar was blocked", click **Open Anyway**, then confirm.

After that it opens like any other app. macOS then asks whether BudsBar may use Bluetooth (it has to, to
reach the earbuds) and send notifications (only for the low-battery alert). To have it start with your Mac,
turn on **Settings › General › Open at login**.

### Or build it yourself

If you'd rather not run a download, you can build BudsBar from this source in about a minute:

1. Install [Xcode](https://apps.apple.com/app/xcode/id497799835) from the App Store (free) and open it once.
2. Download this project (the green **Code** button, then **Download ZIP**) and unzip it.
3. Open **Terminal**, go to the project folder, and run:

   ```sh
   ./build.sh install
   ```

A copy you build yourself opens without the warning above.

> Without Xcode, the smaller Command Line Tools (`xcode-select --install`) are enough to build the app.
> Everything works except the Shortcuts and Siri actions.

## Good to know

- **Noise control levels only stick while you're wearing the earbuds.** Out of your ears, they fall back to
  their automatic level on their own.
- **Conversation awareness** is there because the earbuds accept the setting, but in my testing it never
  seemed to do anything. Treat it as experimental.
- **Firmware updates aren't included,** on purpose. An update that fails halfway can leave earbuds unusable,
  so that job stays with Huawei's own app.
- A few phone-only features (voice assistant, recording, syncing the volume with a phone) don't apply to a Mac.

## If something isn't working

- **"Not connected":** check that the earbuds are connected to the Mac under System Settings › Bluetooth,
  then press **Connect** or **Try Again** in BudsBar.
- **"Bluetooth access is off":** allow BudsBar under System Settings › Privacy & Security › Bluetooth.
- **No low-battery notification:** allow notifications for BudsBar under System Settings › Notifications.
- **Still stuck?** Open **Settings › About › Show Bluetooth Log…** and include what you see there when you
  report the problem.

## Credits

BudsBar exists thanks to [OpenFreebuds](https://github.com/melianmiko/OpenFreebuds), the open-source
project that first worked out how these earbuds are controlled. BudsBar is a from-scratch Mac app built
on that knowledge.

If you're curious how it talks to the earbuds, or want to help with another model, see
[docs/PROTOCOL.md](docs/PROTOCOL.md).

## Licence

BudsBar is free software under the [GNU General Public License v3.0](LICENSE).

BudsBar is an independent project. It is not made, endorsed or supported by Huawei. HUAWEI and FreeBuds
are trademarks of Huawei Technologies Co., Ltd.
