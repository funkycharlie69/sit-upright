# Plan
- [x] Posture.swift: Vision face position and size, learner (nearest labelled example), popup timing. Pure logic, tested.
- [x] main.swift: menu bar app, camera, popup, periodic question (AppKit only)
- [x] build.sh: tests, icon, signed .app in ~/Applications
- [x] Verify: logic tests, Vision on a real photo, panel renders, live camera, CPU/RAM

# Live view (2026-11-30)
- [x] Tiny floating mirrored camera view, menu toggle, remembers position
- [x] Face points + box, green upright / red slouch / grey before the first answer
- [x] Verify: mapping tests, points on a real photo, CPU with view on and off

# Follow-ups (2026-11-30)
- [x] Shoulders from the person outline (body pose unreliable on this camera)
- [x] Live view: smaller, resizable, not always in front
- [x] Guided training: 10 upright + 10 slouched, hands free
- [x] Ignore NaN face boxes
- [x] Live view: resize arrows on the edges, translucent silhouette
- [x] Universal build, macOS 15+
- [x] Hands on the face no longer read as shoulders
