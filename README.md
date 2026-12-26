# Studiola-Zig

Studiola-Zig is the Zig host and activity-plugin interface for MeshulaLab.
It provides typed activity and provider adapters, an application loop, and
bindings for LabColor, LabCmd2, ImGui and ImPlot.

## Zig API documentation

Import `studiola` for the application framework. Use `studiola.zlgl` for
LabGL, `studiola.color_provider` for color examples and `studiola.MeshulaLab`
for native callback tables. Keep callbacks and their state alive through host
destruction. Standalone hosts can import the `MeshulaLab` module directly
from the Studiola-Zig dependency. Run `zig build docs-MeshulaLab` for its
reference in `zig-out/docs/MeshulaLab/`.

Run `zig build docs` (or `zig build docs-studiola`) to generate the Studiola
module documentation in `zig-out/docs/studiola/`. Serve it locally with
`python3 -m http.server 8000 --directory zig-out/docs` and open
`http://localhost:8000/studiola/`.

## Choosing an API

| Module or declaration | Purpose |
| --- | --- |
| `Activity(T)` | Describe an activity using ordinary Zig callbacks and caller-owned state. |
| `Provider(T, name)` | Register a service state pointer and retrieve it by its shared name. |
| `app_wrapper` | Run a windowed host with typed activities, providers and optional startup/shutdown hooks. |
| `plugin` | Export a MeshulaLab activity plugin descriptor and factories. |
| `abi` | Low-level C-compatible callback tables and orchestrator functions for custom hosts. |
| `color` | Discover named LabColor spaces and convert batches of straight RGBA values. |
| `commands` | Register and invoke LabCmd2 commands through MeshulaLab's shared registry. |
| `zgui`, `zplot` | Use the host's Dear ImGui and ImPlot contexts from Zig callbacks. |

## Windowed application

`app_wrapper.main` owns the window and frame loop, the LabApp singleton and
registration contexts. The caller supplies state at stable addresses, and
keeps it alive until `main` returns. The host invokes callbacks on its UI
thread. To share a palette or other application service, pass the typed
provider's `descriptor(&state)` in `Options.providers` during startup.

See [examples/hello.zig](examples/hello.zig) for a small windowed application
and [examples/hello_plugin.zig](examples/hello_plugin.zig) for an activity
compiled as a shared library. Run `zig build run-hello -- --frames 120` in a
graphical session, or `zig build smoke-hello` to exercise the host and plugin
for 30 frames. The plugin helper creates activity instances and the host
caches them across activation and deactivation. Each created instance must
be released through its matching plugin destroy callback before the library
is unloaded. The current LabApp shutdown order unloads its plugin loader
before releasing cached plugin instances. Plugin cleanup at shutdown may
therefore be incomplete, pending the native teardown-order fix.

Optional `Activity(T)` callbacks use `maybe_` fields, such as
`.maybe_draw = Viewer.draw` and `.maybe_update = Viewer.update`. Plugin
activity types declare `LAB_NAME` and optionally `LAB_DOCUMENTATION`; their
hook methods retain names such as `draw` and `update`. The low-level `abi`
mirror uses descriptive snake_case field names and `maybe_` for nullable
fields. Its field order, binary layout and native C symbols are preserved and
checked against the native headers by the ABI conformance test.

### Default UI font

Set `Options.maybe_preferred_font` when calling `app_wrapper.main` to choose a
TrueType or OpenType UI font and its size in logical pixels.

```zig
.{
    .title = "My Studio",
    .maybe_preferred_font = .{ .path = "PixelCode.ttf", .size = 16 },
}
```

The Hello example prefers PixelCode at 16 pixels. The wrapper checks the
working directory and, on macOS, `~/Library/Fonts` for a preferred filename.
If the preferred font is missing, ImGui uses its standard default.

Override the font or size for any Studiola-Zig app from the shell.

```sh
export STUDIOLA_FONT_PATH="$HOME/Library/Fonts/PixelCode.ttf"
export STUDIOLA_FONT_SIZE=16
zig build run-hello
```

Use `STUDIOLA_FONT_PATH= zig build run-hello` to select the standard ImGui
font for one run. The environment path must name a valid font file.

## Headless orchestrator

A custom host can use the typed adapters with a standalone orchestrator.
This example registers one service and one activity, applies activation
with a service call, and releases the host before destroying the activity
registration. It does not create an ImGui context or window.

```zig
const std = @import("std");
const studiola = @import("studiola");
const abi = studiola.abi;

const Counter = struct {
    updates: u32 = 0,

    fn update(
        self: *Counter,
        _: f32,
    ) void
    {
        self.updates += 1;
    }
};
const CounterProvider = studiola.Provider(Counter, "example.Counter");

pub fn main(
    init: std.process.Init,
) !void
{
    var counter: Counter = .{};
    const registration = try (
        studiola.Activity(Counter){
            .name = "Counter",
            .state = &counter,
            .maybe_update = Counter.update,
        }
    ).register(init.gpa);
    defer registration.destroy();

    const orch = abi.lab_orchestrator_create() orelse return error.NoHost;
    defer abi.lab_orchestrator_destroy(orch);
    try CounterProvider.register_with(orch, &counter);
    if (!registration.register_with(orch))
    {
        return error.RegistrationFailed;
    }

    abi.lab_orchestrator_activate_activity(orch, "Counter");
    abi.lab_orchestrator_service(orch, 1.0 / 60.0);
    std.debug.assert(CounterProvider.find(orch).?.updates == 1);
}
```

`Registration.register_with` is the typed C++ shim path. The raw
`lab_orchestrator_register_activity` function is for native Activity tables,
whose non-null instance pointer must identify a C++ Activity. `Activity(T)`
state stays owned by its caller. The host copies the callback table, while
the registration and state must remain at their original addresses through
teardown. Provider registrations similarly copy their table and name and
borrow their original state pointer.

## Shared command registry

`commands.register_domain` registers a domain in MeshulaLab's process-wide
LabCmd2 registry. It copies metadata and borrows handler code and context for
the registry lifetime. Register before starting transports or serving calls.
Each host command accepts one `argv` string array. The handler checks inputs
and returns a JSON object through its synchronous reply callback.

This complete example defines and calls a headless command using the same
registry that an application exposes through its command transports.

```zig
const std = @import("std");
const commands = @import("studiola").commands;

fn ping(
    argv: [*:0]const u8,
    _: ?*anyopaque,
    reply: commands.Reply,
    reply_context: ?*anyopaque,
) callconv(.c) void
{
    const args = std.mem.span(argv);
    if (
        std.mem.eql(u8, args, "[]")
        or std.mem.eql(u8, args, "{\"argv\":[]}")
    )
    {
        reply(reply_context, "{\"ok\":true,\"result\":\"pong\"}", true);
    }
    else
    {
        reply(
            reply_context,
            "{\"ok\":false,\"error\":\"InvalidArguments\"}",
            false,
        );
    }
}

pub fn main(
) !void
{
    try commands.register_domain(
        "example",
        "Example commands",
        &.{
            .{
                .name = "ping",
                .description = "Return pong",
                .usage = "",
                .handler = ping,
            },
        },
    );
    const response = try commands.execute_json(
        (
            "{\"jsonrpc\":\"2.0\",\"id\":1,"
            ++ "\"method\":\"example:ping\",\"params\":[[]]}"
        ),
    );
    defer commands.string_free(response);
    std.debug.print("{s}\n", .{response});
}
```

A JSON-RPC result contains the LabCmd2 Ack payload. Inspect the payload for
application-level success or failure. Requests run inline on the calling
thread, so use the host thread for operations accessing Studio state. Tool
schemas and registry help can also be obtained through the raw C functions
in `commands`. The caller releases all returned C strings with the provided
runtime string free function.

## LabColor

The [headless ColorProvider demo](examples/color_demo.zig) calls the LabCmd2
C API to list color spaces, convert RGB samples and query illuminants and
colormaps. Its build instructions use the `meshcolor` and `labcmd2_c` libraries.

LabColor is MeshulaLab's wrapper around nanocolor. The `color` module exposes
its stable color-space IDs and C conversion API to Zig. Use typed IDs for
known spaces.

```zig
const color = @import("studiola").color;
var samples = [_][4]f32{.{ 0.5, 0, 1, 0.25 }};
try color.convert(.srgb_rec709, .linear_rec709, &samples);
```

Use `color.convert_named(from, to, &samples)` for names from file or CLI input. The convenience values `color.srgb` and `color.linear` are typed. Use `color.name_of` to recover canonical names. For repeated conversions resolve an input with `color.from_name` once and keep the returned Space. Unsupported spaces produce null on lookup and error.UnsupportedColorSpace on conversion.

Enumerate `color.space_count()` indices with `color.space_at(index)`. IDs are non-exhaustive. Include an else branch in switches to handle future additions. The C registry owns names and aliases. See [the smoke tests](test/orchestrator_smoke.zig) and [the library](../MeshulaLab/src/LabColor/README.md).
