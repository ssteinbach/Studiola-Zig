//! Zig application and plugin API for the MeshulaLab Studio-Activity-Provider
//! framework. Build a typed `Activity` around app-owned state, register shared
//! services with `Provider`, and enter the window loop with `app_wrapper.main`.
//! Dynamic activity plugins use `plugin.export_plugin`.
//!
//! `abi` exposes the low-level C interface for advanced hosts. `color` wraps
//! the nanocolor-backed LabColor C API. `commands` exposes the process-wide
//! LabCmd2 registry. ImGui and ImPlot are available via `zgui` and `zplot`.
//! Keep Activity and Provider state alive until host teardown.

const std = @import("std");
const provider = @import("provider.zig");
const activity = @import("activity.zig");
const zlgl = @import("zlgl");
const build_options = @import("build_options");

/// The git revision studiola-zig was built from.
pub const build_hash: []const u8 = build_options.hash;

/// Low-level C ABI tables, orchestrator functions and framework bindings.
pub const abi = @import("abi.zig");
/// Typed LabColor space discovery and in-place color transforms.
pub const color = @import("color.zig");
/// Register host commands and query the shared LabCmd2 registry.
pub const commands = @import("commands.zig");
/// Typed, app-owned service registration and lookup by name.
pub const Provider = provider.Provider;
/// Typed Activity callback adapter backed by the MeshulaLab C++ shim.
pub const Activity = activity.Activity;
/// Windowed host lifecycle and activity registration helpers.
pub const app_wrapper = @import("app_wrapper.zig");
/// Generate the C descriptor and entry point for activity plugins.
pub const plugin = @import("plugin.zig");

/// Dear ImGui bindings for the host's shared ImGui context.
pub const zgui = zlgl.zgui;
/// ImPlot bindings using the host's shared plotting context.
pub const zplot = zlgl.zplot;
/// View geometry, frame time and input state supplied to Activity callbacks.
pub const ViewInteraction = abi.ViewInteraction;

test "root: import framework modules"
{
    _ = abi;
    _ = @import("activity.zig");
    _ = @import("app_wrapper.zig");
    _ = @import("plugin.zig");
}

test "root: build hash is recorded"
{
    try std.testing.expect(build_hash.len > 0);
}
