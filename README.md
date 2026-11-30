# Sit Upright

A free menu bar app for Mac that opens a big red popup when you slouch, and closes it when you sit up.

![The same person upright in green and slouching in red](docs/hero.jpg)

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

## Privacy

All detection runs on your Mac with Apple's Vision framework. The app has no network code and never writes an image to disk. For each example it saves up to five numbers (head height, head size, head tilt, neck length, shoulder tilt) in `~/Library/Application Support/SitUpright/learned.json`. "Forget everything learned" in the menu clears them.

![The contents of learned.json are numbers](docs/privacy.jpg)

## How it decides

1. Vision finds your face, your outline and up to two hands.
2. The shoulder line comes from the top edge of the outline on each side of the face.
3. A raised hand means shoulders are ignored for that frame, because a forearm looks like a raised shoulder.
4. The posture is compared with your examples. It is a slouch if the nearest example is a slouched one, or if your head is clearly lower, closer or shorter-necked than every upright example.

The logic is in `Posture.swift`, the app in `main.swift`: 844 lines, no dependencies.

## Limits

- The camera light stays on while it runs. Pause in the menu turns the camera off.
- About 6% of one CPU core on an M1 Pro, about 20% with the live view open, and 180 to 220 MB of memory.
- Run the training again after moving your desk or tilting the screen. Turn off Center Stage.
- While a hand is raised, a hunch that leaves your head in place goes unnoticed.
- The Intel version starts through Rosetta, and has not been tested on an Intel Mac.
- It makes no medical claim.

## License

MIT. The person in the images is AI-generated. The overlays are the app's real output.
