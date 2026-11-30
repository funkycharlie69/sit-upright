# Sit Upright

A free Mac app that opens a big red popup when you slouch, and closes it when you sit up. It runs only on your Mac: no video is saved or sent.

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

## What it does

- **Popup:** opens after about 6 seconds of slouching, closes about 1 second after you sit up. Close it by hand and it stays quiet for 10 minutes, or until you sit up and slouch again.
- **Training:** you hold 10 upright poses and 10 slouched ones. The app captures them without a click.
- **Questions:** it asks if you are upright every 5 minutes until it has 10 upright examples, then every 30. "Now I am" saves the posture from before the question as slouched and the current one as upright.
- **Live view:** a small resizable window with your outline in green or red, and your hands in blue.

## Install

Needs macOS 15 or later, on Apple Silicon or Intel.

1. Download `Sit-Upright.zip` from the releases page, unzip it and move the app to Applications.
2. Open it. If macOS blocks it, go to System Settings > Privacy & Security and click Open Anyway.
3. Allow the camera, then follow the 20-pose training.

To build it yourself you need Apple's Command Line Tools (`xcode-select --install`):

```sh
./build.sh
```

This runs the tests, builds the universal app and installs it in `~/Applications`.

## How it decides

1. Vision finds your face, your outline and up to two hands.
2. The shoulder line comes from the top edge of the outline on each side of the face.
3. A raised hand means shoulders are ignored for that frame, because a forearm looks like a raised shoulder.
4. The posture is compared with your examples. It is a slouch if the nearest example is a slouched one, or if your head is clearly lower, closer or shorter-necked than every upright example.

The logic is in `Posture.swift`, the app in `main.swift`: 846 lines, no dependencies.

## Limits

- The camera light stays on while it runs. Pause in the menu turns the camera off.
- About 6% of one CPU core on an M1 Pro, about 20% with the live view open, and 180 to 220 MB of memory.
- Run the training again after moving your desk or tilting the screen. Turn off Center Stage.
- While a hand is raised, a hunch that leaves your head in place goes unnoticed.
- The Intel version starts through Rosetta, and has not been tested on an Intel Mac.
- It makes no medical claim.

## License

MIT. The person in the images is AI-generated. The overlays are the app's real output.
