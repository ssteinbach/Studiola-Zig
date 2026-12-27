//! A Studiola composes plugins into an application. Use this Zig API to
//! build a Studiola (an app that composes plugins together) or write plugins
//! for an existing one.  This framework is built on top of the MeshulaLab
//! system.
//!
//! ## Activity and Provider Plugins
//!
//! - An `Activity` implements a tool or view. A viewer can draw a scene,
//!   respond to input and add menu commands.
//! - A `Provider` shares a named service. A viewer and a palette editor can
//!   use the same Provider to access a color palette.
//!
//! ## Start a simple app
//!
//! Call `app_wrapper.main` with `std.process.Init`, one Activity or a
//! tuple of Activities, and window options. Register Providers with the
//! host by passing their descriptors in the `providers` field of
//! `app_wrapper.Options`.
//!
//! The wrapper creates the window, initializes MeshulaLab and ImGui,
//! registers your plugins, requests Activity activation and runs the
//! frame loop.
//!
//! Keep app-owned Activity and Provider state at stable addresses until
//! the host shuts down or `app_wrapper.main` returns.
//!
//! ## Other APIs
//!
//! - `plugin.export_plugin` exports Activities from a shared library.
//! - `abi` exposes the low-level C interface for custom hosts.
//! - `color` wraps the nanocolor-backed LabColor C API.
//! - `commands` accesses the process-wide LabCmd2 registry.
//! - `zgui` and `zplot` use the host's Dear ImGui and ImPlot contexts.

const std = @import("std");
const provider = @import("provider.zig");
const activity = @import("activity.zig");
/// LabGL graphics bindings shared with the native host.
pub const zlgl = @import("zlgl");
/// Native orchestrator and callback tables for manually driven hosts.
pub const MeshulaLab = @import("MeshulaLab");
/// Shared theme, font and activity preferences.
pub const preferences = @import("preferences.zig");
/// Query color spaces and convert samples through LabCmd2 or LabColor.
pub const color_provider = @import("color_provider.zig");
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
    _ = preferences;
}

test "root: build hash is recorded"
{
    try std.testing.expect(build_hash.len > 0);
}
