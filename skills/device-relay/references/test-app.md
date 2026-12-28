# The app for trying things out

RelayRunnerHost is installed with the runner. Its bundle ID differs per user (`<prefix>.RelayRunnerHost`), so in relay commands write `host` in place of the bundle ID (`relay launch host`, `--bundle-id host`). The actual ID appears as `host app` in `relay status`. You can try operations on it in place of a target app. Identifiers: `relay.input` / `relay.input2` (text fields; `relay.input2` doesn't take select all, Cmd-A, to try the second way of `relay type --clear`), `relay.password` (password field; `secureTextField`), `relay.notes` (multi-line field; return adds a line), `relay.text`, `relay.passwordLength`, `relay.submitted`, `relay.events`, `relay.showToast` (shows the label `relay.toast` and removes it after 1.5 seconds, to try `relay find --gone`), `relay.gestures` (opens the screen below), `relay.scroll` and `relay.stability` (the screens at the end) ("検証用のホストアプリ" in docs/development.md of device-relay).

```sh
relay launch host
relay tap --id relay.input --timeout 3
relay type "hello" --key return
relay find --id relay.submitted       # its label is "submitted #1: hello"
```

```sh
relay tap --id relay.input --timeout 3
relay type --clear "replaced"         # relay.text becomes "text: replaced"
relay tap --id relay.showToast
relay find --id relay.toast --gone --timeout 5 --require
```

`relay.gestures` opens a screen for double taps, sliders, and pickers ([gestures-and-controls](gestures-and-controls.md)). Identifiers: `relay.drag` ([dragging](#dragging): `drag.row.0` … `drag.row.99`, `drag.bin`, `drag.result`, `drag.reset`), `relay.gestures.close` (back to the first screen), `relay.tapTarget` (a view that tells a double tap from two taps), `relay.tapCounts` (how often each fired: `single: 2, double: 1`), `relay.tapReset` (counts back to 0), `relay.animate` (starts or stops an animation that keeps the app from going idle, to try XCUI's idle waits; label `Animate: on` / `Animate: off`), `relay.slider` (continuous, 0.3 at first) and `relay.steppedSlider` (0.25 steps, 0.5 at first), `relay.sliderValue` (`slider: 0.30, stepped: 0.50`), `relay.datePicker` (wheels for month, day, and year, without identifiers; en_US, UTC, 2026-06-15 at first), `relay.dateValue` (`date: 2026-06-15`), `relay.picker` (two wheels: 8 fruits and 1–20; `Banana`, `3` at first), `relay.pickerValue` (`picker: Banana, 3`), `relay.pinch` (opens a pinch screen: `relay.pinch.canvas` takes the pinch, `relay.pinch.status` shows `count:… state:… scale:… touches:…`, `relay.pinch.close` goes back).

```sh
relay tap --id relay.gestures --timeout 3
relay tap --id relay.tapTarget --count 2       # adds 1 to double in relay.tapCounts
relay adjust --id relay.steppedSlider --position 0.75
relay adjust --type pickerWheel --value June --picker-value March   # the date picker's month
relay find --id relay.dateValue                # its label is "date: 2026-03-15"
```

`relay.scroll` opens a screen for `--scroll` ([scrolling](scrolling.md)): `relay.scroll.vertical` (a table of 100 rows, `relay.scroll.row1` … `row100`), `relay.scroll.horizontal` (a horizontal list of 40 tiles, `relay.scroll.tile1` … `tile40`), `relay.scroll.status` (the row or tile last tapped), `relay.scroll.close` (back).

`relay.stability` opens a screen for `relay wait --stable` ([waiting-for-the-screen](waiting-for-the-screen.md)): `relay.stable.animate` (1.8 seconds of motion that only the screen shows), `relay.stable.load` (content after 1.5 seconds; `relay.stable.status` shows `Loaded` when it is there), `relay.stable.spin` / `relay.stable.stop` (a spinner that never settles), `relay.stable.push` / `relay.stable.modal` (transitions).

```sh
relay tap --id relay.scroll --timeout 3
relay tap --id relay.scroll.row42 --scroll down --in relay.scroll.vertical
relay tap --id relay.scroll.tile15 --scroll right --in relay.scroll.horizontal --timeout 40 --max-swipes 20
```

## Dragging

From the gestures screen tap `relay.drag`. Try `relay drag --from-id drag.row.6 --to-id drag.row.2` for table reordering or `relay drag --from-id drag.row.2 --to-id drag.bin` for a drop on a separate view. Read `drag.result` and check the row order. For a short hold the table scrolls and shows the offset and whether it will decelerate. Tap `drag.reset` between runs.
