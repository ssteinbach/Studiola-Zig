//! studiola-zig: a Zig host for Studiola, built on MeshulaLab's orchestrator.
//!
//! Phase 3 exposes the ABI layer only. The Activity adapter, the host loop
//! and plugin helpers arrive in later phases (see STUDIOLA_ZIG_DESIGN.md).

const build_options = @import("build_options");

/// The git revision studiola-zig was built from.
pub const build_hash: []const u8 = build_options.hash;

pub const abi = @import("abi.zig");
pub const Activity = @import("activity.zig").Activity;
pub const ViewInteraction = abi.ViewInteraction;

test
{
    _ = abi;
    _ = @import("activity.zig");
}

test "root: build hash is recorded"
{
    try @import("std").testing.expect(build_hash.len > 0);
}
