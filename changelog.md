# Changelog

## 2026-12-01, v3.3 (GitHub release)
- The download is a disk image (Sit-Upright.dmg) with a window that shows where to drag the app. Made by dmg/make.py, signed, notarized and stapled like the app. A friend installing from the zip did not know what to do.
- Opened from the disk image or a temporary copy, the app asks to be moved to Applications first.
- Only one copy runs: opening a second one closes the first.
- build.sh and release.sh install in /Applications (was ~/Applications).

## 2026-12-01, v3.2 (GitHub release)
- Menu: "Check for updates (you have 3.2)" opens the latest GitHub release in the browser. No network code in the app.

## 2026-12-01, v3.1 (GitHub release)
- Signed with a Developer ID (team 493WVDS897, certificate valid until 2027-12-30), hardened runtime with the camera entitlement, notarized by Apple and stapled. release.sh does it all.
- Settings > Popup after: 3, 5, 10, 20 (default), 40 seconds or 1 minute. Shorter delays look at a shorter window and analyse more often, which uses more CPU.

## 2026-11-30, v3.0
- New look: dark frosted cards, red glass for the slouch popup, one green, orange and red everywhere, SF Pro with rounded headlines. UI code is now in UI.swift.
- Popup: 40% of the screen wide (was 65% by 65%), two big buttons of the same size, "I'm upright" and "Close". Fades in over 0.12 s, disappears with no animation.
- Closes faster once upright: looks at the last 0.6 s (was 1.5) and waits 0.3 s (was 1). Tried live: goes away quickly (not timed).
- Training and first start show the live outline, a countdown ring and one dot per round. The live view window closes meanwhile.
- Tiny popup is a red pill. Live view: thin border, status dot, finer dots, orange added.
- Menu: short, with a Settings submenu. "Ask me now" is "Correct it". The "I paused during that" question is gone.

## 2026-11-30, v2.6
- Sensitivity slider, 5 steps, on the first-start screen and in the menu. Sets how big a slouch opens the popup (amount 3, 2.5, 2, 1.5, 1; default 2, as before) and when the live view turns red.

## 2026-11-30, v2.5 (first GitHub release)
- Setting "Stay on during calls (tiny popup)", off by default: camera and live view stay, slouching shows the tiny popup. No questions or training. The live view asks macOS to stay out of recordings during a call.

## 2026-11-30, v2.4
- Reported: WhatsApp Web calls drop while the app runs (Chrome, AirPods Pro, tiny popup on). Not caused by the app: a call with the app quit dropped too, after 15 s. The changes below are kept, they make the app lighter around calls. Call detection checked on a real WhatsApp Web call: camera off within about 1 s.
- Calls: camera always off. Tiny popup is for videos only.
- Calls and videos are now read from the power assertion list only (audio-in, audio-out). No CoreAudio calls.
- The camera frame rate is set once, when the camera starts. Connecting headphones no longer restarts the camera.
- A muted call still counts while sound plays and an app keeps the screen on.

## 2026-11-30, v2.3
- "Buy me a coffee ☕" in the menu and README: Stripe payment link, amount chosen by the person (5 € suggested, no minimum set). Opens in the browser only on click; no network code added to the app.
- Measured again, macOS video effects off, M1 Pro, three 20 s samples each: live view off 6.6 to 7.0% of one core, 199 MB; live view on 24.4 to 26.6%, 214 MB. Effects on, earlier the same day: about 37% and 43%.

## 2026-11-30, v2.2
- Popup only for a big slouch (amount above 2, ends below 1.5), at least 5 minutes between popups, 10 after Close. Sitting up no longer cancels that gap. Small slouches: orange in the live view, no popup.
- On the 18 slouched poses with shoulders learned so far: 14 still open it, the 4 mildest do not. Simulated poses 30% of the way from upright to a slouch: 11% counted before, 0% now; halfway 62%, 5% now.

## 2026-11-30, v2.1
- No more scheduled questions (was every 5 or 30 minutes). It learns from the training, the popup's "I am upright, learn this" and "Ask me now" in the menu. The training is offered once per launch until a slouch is learned.

## 2026-11-30, v2.0
- Pauses by itself during calls and videos: camera off, popup, questions, training and live view hidden. Returns 5 s after. Call: another app uses the microphone (dictation apps and Siri ignored). Video: an app plays sound and one keeps the screen on. Read from CoreAudio's process list and the power assertion list. No new macOS permission. Checked with Chrome, Firefox and VLC.
- Optional tiny popup for calls and videos. Asked once, after the first one that lasts a minute, and in the menu. sharingType .none; whole-screen sharing may still show it. In that mode the camera frame rate is left alone for the call app.
- First start: intro screen, then 5 slow rounds (7 s to read and move, 4 s to hold). The menu keeps the 10 quick rounds.
- Popup after about 20 s of slouching without a break (was announced as 6 s, measured 8.8 s), so moving around doesn't open it.
- Fixed a crash when resuming with the live view open: the preview is attached once at launch.
- Launch option `-autoPause NO` for filming.
- Not tested: a real call, and what each call app shows when sharing the whole screen.

## 2026-11-30, v1.9
- Live view: removed the square around the face. Silhouette, face points, shoulder line and hands stay. Detection is unchanged.

## 2026-11-30, v1.8
- New icon: a bust with an arrow going up. The detection corners looked like surveillance.

## 2026-11-30, v1.7
- Launch option for demos: `open -a "Sit Upright" --args -liveOnTop YES` keeps the live view above full-screen apps. Off by default.

## 2026-11-30, v1.6
- Plain-language privacy: README, camera permission prompt, launch images and video.
- Checked: face, outline and hand detection give the same verdicts with all network access blocked (sandbox-exec, deny network).

## 2026-11-30, v1.5
- New original app icon (icon.swift). The old one used an SF Symbol, which Apple's license does not allow for icons.
- Open-source preparation: MIT license, README, docs images. launch/ and tasks/ stay out of git.
- Cost with the live view off: about 6% of one core (M1 Pro), 183 MB.

## 2026-11-30, v1.4
- Fixed: hands on the face turned the verdict red. A forearm in the outline was read as a raised shoulder. Vision hand detection (up to 2 hands) now runs on each frame; with a hand above shoulder level, shoulders are ignored and only head height, size and tilt count.
- Live view: hand joints in blue.
- Measured on 29 public photos with a detected face, reframed like a webcam, mostly hand on face: shoulders measured in 12 before, 1 after (that one has no detected hand).
- Cost with the view visible: about 20% of one core, 217 MB. View off: not measured again.

## 2026-11-30, v1.3
- Universal build (Apple Silicon and Intel), macOS 15 and later. Before, the binary required macOS 27.2 on Apple Silicon while Info.plist said 14.0.
- build.sh also makes build/Sit-Upright.zip for sharing (no learned data inside).

## 2026-11-30, v1.2
- Live view: translucent red or green silhouette (grey when unknown). The coloured border is gone.
- Live view is now a titled window with a hidden title bar, so resize arrows show. The old non-activating panel never became active, which hid them. Edge cursors are also set by the view (6 px).
- Cost with the view visible: about 21% of one core, 175 MB.

## 2026-11-30, v1.1
- Live view: mirrored, 144x108, resizable, draggable, ordinary window level, menu toggle. Green upright, red slouch, grey unknown. Analysis slows to every 2 s when it is covered or hidden.
- Shoulders: taken from the person outline (Vision segmentation). Body pose was missing in most live frames. Adds neck length and shoulder tilt. Old answers are kept, and used when shoulders are hidden or none were learned with shoulders yet.
- Guided training: 10 upright and 10 slouched poses, captured without clicks. Starts by itself once per launch while no slouched example with shoulders exists; also in the menu.
- Cost: about 6% of one core with the live view off, 19% with it visible; 150-170 MB.
- Fixed: Vision can return NaN on the first frame; those frames are now ignored.
- Question frequency now counts upright examples that include shoulders.

## 2026-11-30, v1.0
- Menu bar posture app in Swift (AppKit, AVFoundation, Vision), no dependencies.
- Reads face height, face size and head tilt. Saves numbers only, never images.
- Learning: nearest labelled example; newest answer deletes older contradicting ones.
- Popup after about 6 s of slouching, hides after 1 s upright. Close = quiet 10 min or until you sit up and slouch again.
- Question: at first launch, every 5 min for the first 10 upright examples, then every 30 min. Retries after 5 min if ignored.
- Dropped body-pose shoulder detection: absent in both first live samples, cost extra CPU. (Shoulders came back in v1.1, another way.)
- Starting "head lower" threshold 0.20 face heights (0.25 missed a drop of about 4 cm).

### macOS entries
| What | Value |
|---|---|
| App | /Applications/Sit Upright.app |
| Bundle ID | com.charlesmurillon.situpright-monitor |
| Permission | Camera (listed as "Sit Upright") |
| Signature | Developer ID, notarized (release.sh). build.sh without the certificate: ad-hoc |
| Login item | none unless "Open at login" is ticked in the menu (SMAppService, no plist) |
| Data | ~/Library/Application Support/SitUpright/learned.json |
| Remove | quit, delete app and data, `tccutil reset Camera com.charlesmurillon.situpright-monitor` |
