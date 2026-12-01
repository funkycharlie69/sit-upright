# Sit Upright

A free Mac app that opens a big red popup when you slouch, and closes it when you sit up. It runs only on your Mac: no video is saved or sent.

**[Download for Mac](https://github.com/funkycharlie69/sit-upright/releases/latest/download/Sit-Upright.dmg)** (macOS 15 or later). Open the file, drag Sit Upright into Applications, then open it from there.

I used it for half a day and my back muscles are already feeling the work. I was a professional sloucher 🫠

![The same person upright in green and slouching in red](docs/hero.jpg)

## Nobody else sees you

![The camera picture stays on your Mac](docs/nobody.jpg)

Everything happens on your Mac. The app looks at the camera live, checks if you are upright, then forgets the picture, like a mirror.

- No photo or video is ever saved.
- Nothing is sent anywhere. There is no server, no account, and no code in the app that goes on the internet.
- The only things it keeps are on your Mac: up to five numbers for each pose you teach it (head height, head size, head tilt, neck length, shoulder tilt), plus settings like the size of the preview window.
- The numbers are in `~/Library/Application Support/SitUpright/learned.json`. "Forget everything learned" in the menu erases them.
- It works with your wifi off.
- "Buy me a coffee" in the menu opens Stripe's payment page in your browser, only when you click it. The app tells Stripe nothing about you.
- "Check for updates" opens the latest release on GitHub in your browser, only when you click it. The menu shows the version you have. The app never checks by itself.

## What it does

- **Popup:** only for a big slouch, held for about 20 seconds without a break (3 seconds to 1 minute in Settings). It closes by itself as soon as you sit up. There are at least 5 minutes between two popups, or 10 if you click Close. Small slouches don't open it, unless you move the 5-step slider on the first screen or in Settings.
- **Calls and videos:** it turns its camera off and hides everything during a call or a video, and comes back about 5 seconds after. A call means another app is using the microphone; a video means an app plays sound and keeps the screen on. It reads that from the list of what keeps your Mac awake, without any permission. It never listens and never touches the microphone or the speakers. Settings in the menu has two options to keep it on: "Tiny popup during videos", and "Stay on during calls", which also keeps the live view. Both are off at first. The tiny popup and the live view are left out when you share one window or one app, but others could see them if you share your whole screen.
- **Training:** on first start, 5 slow rounds of one upright and one slouched pose: 7 seconds to read and move, then 4 to hold. "Train again" in the menu is a quicker version with 10 rounds. You see your outline while you do it. The app captures the poses without a click.
- **Teaching it more:** it never asks you anything by itself after the training. If the popup is wrong, click "I'm upright". "Correct it" in the menu teaches it a slouch it missed.
- **Live view:** a small resizable window with your outline in green, orange (slouching a little, no popup) or red, and your hands in blue.

## Install

Needs macOS 15 or later, on Apple Silicon or Intel.

1. [Download Sit-Upright.dmg](https://github.com/funkycharlie69/sit-upright/releases/latest/download/Sit-Upright.dmg), open it and drag Sit Upright into Applications.
2. Open it from Applications. It's signed and notarized by Apple, so macOS only asks you to confirm. Its icon appears in the menu bar, at the top of your screen.
3. Allow the camera, then follow the 5-round training.

To build it yourself you need Apple's Command Line Tools (`xcode-select --install`):

```sh
./build.sh
```

This runs the tests, builds the universal app and installs it in `/Applications`.

## How it decides

1. Vision finds your face, your outline and up to two hands.
2. The shoulder line comes from the top edge of the outline on each side of the face.
3. A raised hand means shoulders are ignored for that frame, because a forearm looks like a raised shoulder.
4. The posture is compared with your examples. It is a slouch if the nearest example is a slouched one, or if your head is clearly lower, closer or shorter-necked than every upright example. The popup needs your head to be about twice that far from every upright example; the slider goes from once to three times.

The logic is in `Posture.swift`, call and video detection in `Activity.swift`, the screens in `UI.swift`, the app in `main.swift`: 1353 lines, no dependencies.

## Limits

- The camera light stays on while it runs. Pause in the menu turns the camera off.
- About 6% of one CPU core on an M1 Pro, about 20% with the live view open, and 180 to 220 MB of memory.
- A muted video, a listen-only call with no sound or a presentation outside a call doesn't pause it. Dictation apps it doesn't know pause it while they listen. A music app plus an unknown keep-awake tool looks like a video; the menu shows which app it thinks is playing.
- Run the training again after moving your desk or tilting the screen. Turn off Center Stage.
- While a hand is raised, a hunch that leaves your head in place goes unnoticed.
- The Intel version starts through Rosetta, and has not been tested on an Intel Mac.
- It makes no medical claim.

## Buy me a coffee

Sit Upright is free. If it helps you, you can [buy me a coffee ☕](https://buy.stripe.com/4gM28s1cVb3D8hfdBgasg0e): you choose the amount.

## License

MIT. The person in the images is AI-generated. The overlays are the app's real output.
