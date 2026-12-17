# tributaries-swift-base

Swift versions of the four windowed components in
[tributaries-base-components](https://github.com/nklein/tributaries-base-components),
for macOS and iPadOS. They match the Python ones' ports, settings, and behavior.

| Factory | Also as | Kind | Input | Output |
|---|---|---|---|---|
| `dots` | `swift/dots` | source | | single/2 |
| `plot` | `swift/plot` | sink | single/2 | |
| `timeseries/single/1` | `swift/timeseries/single/1` | sink | single/1 | |
| `pie/single/1` | `swift/pie/single/1` | sink | single/1 | |

Each is registered under both names. Ask the control plane for `dots` to get any
`dots`, Python or Swift, or for `swift/dots` to get this one.

- **`dots`**: click or tap to add a dot, drag one to move it, and right-click,
  Control-click, or long-press one to delete it. It emits every dot's position in the
  unit square. In tributaries-app it lies over whatever tab is showing. Its view pans
  (a two-finger scroll or drag, or Option-drag), zooms (pinch, or a mouse wheel), and
  rotates (twist), for
  lining it up with what's beneath; this doesn't change the positions it emits. Its
  settings are `rate_hz` and `radius_px`. Reset deletes every dot.
- **`plot`**: draws each ID's position as a dot in the ID's color. Its settings are
  `radius_px`, `labels`, and `trail_s` (3 by default; 0 for none). A trail fades as it
  goes back, to a tenth of its dot's brightness at `trail_s` ago.
- **`timeseries/single/1`**: graphs each ID's number over the last `window_s` seconds,
  with Swift Charts. Its other settings are `y_min`, `y_max`, `line_px`, and `labels`.
- **`pie/single/1`**: shows each ID's latest number as a slice in the ID's color, with
  Swift Charts. Its settings are `smooth_s`, `labels`, and `total`.

## Running it

You need macOS 15 or later and Xcode or its command-line tools.

```sh
swift run swift-base --registry localhost:5700
```

| Flag | Environment variable | Default |
|---|---|---|
| `--registry` | `TRIBUTARIES_REGISTRY` | `localhost:5700` |
| `--listen` | `TRIBUTARIES_LISTEN` | `[::]:0` (any free port) |
| `--advertise-host` | `TRIBUTARIES_ADVERTISE_HOST` | `localhost` |
| `--log-level` | `TRIBUTARIES_LOG_LEVEL` | `info` |

Each instance opens its own window, `dots` included. It is also a library,
`SwiftBaseComponents`, which [tributaries-app](https://github.com/nklein/tributaries-app)
shows as tabs, with `dots` as an overlay: `makeSwiftBaseSpecs(surfaces:)` gives every
factory.

## Layout

```
Sources/
  SwiftBaseCore/         dots, trails, history, axes, and slices: no UI, no gRPC
  SwiftBaseComponents/   the components and their views (macOS and iOS)
  SwiftBase/             the standalone app: the command line, and a window per instance
Tests/                   one directory per target
```

`swift test` runs the tests.
