//! studiola-zig: a Zig host for Studiola, built on MeshulaLab's orchestrator.
//!
//! Phase 3 exposes the ABI layer only. The Activity adapter, the host loop
//! and plugin helpers arrive in later phases (see STUDIOLA_ZIG_DESIGN.md).

const build_options = @import("build_options");

/// The git revision studiola-zig was built from.
pub const build_hash: []const u8 = build_options.hash;

pub const abi = @import("abi.zig");
pub const color = @import("color.zig");
pub const commands = @import("commands.zig");
pub const Provider = @import("provider.zig").Provider;
pub const Activity = @import("activity.zig").Activity;
pub const app_wrapper = @import("app_wrapper.zig");
pub const plugin = @import("plugin.zig");

/// Dear ImGui and ImPlot bindings (the shared imgui dylib's zig side).
pub const zgui = @import("zlgl").zgui;
pub const zplot = @import("zlgl").zplot;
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
    try @import("std").testing.expect(build_hash.len > 0);
}
