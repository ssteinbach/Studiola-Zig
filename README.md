# Studiola-Zig

Zig wrapper for Studiola.  Also provides an "app_wrapper" to make it simple to
make apps and that fit in the studiola framework.

## Zig API documentation

Run `zig build docs` (or `zig build docs-studiola`) to generate the Studiola
module documentation in `zig-out/docs/studiola/`. Serve it locally with
`python3 -m http.server 8000 --directory zig-out/docs` and open
`http://localhost:8000/studiola/`.

## LabColor

Use the typed API for known spaces.

```zig
const color = @import("studiola").color;
var samples = [_][4]f32{.{ 0.5, 0, 1, 0.25 }};
try color.convert(.srgb_rec709, .linear_rec709, &samples);
```

Migrate string calls to `color.convertNamed(from, to, &samples)`. The convenience values `color.srgb` and `color.linear` are now typed. Use `color.nameOf` to recover canonical names. For repeated conversions resolve an input with `color.fromName` once and keep the returned Space. Unsupported spaces produce null on lookup and error.UnsupportedColorSpace on conversion.

Enumerate `color.spaceCount()` indices with `color.spaceAt(index)`. IDs are non-exhaustive. Include an else branch in switches to handle future additions. The C registry owns names and aliases. See [the smoke tests](test/orchestrator_smoke.zig) and [the library](../MeshulaLab/src/LabColor/README.md).
