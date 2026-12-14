//! studiola-zig: a Zig host for Studiola, built on MeshulaLab's orchestrator.
//!
//! Phase 3 exposes the ABI layer only. The Activity adapter, the host loop
//! and plugin helpers arrive in later phases (see STUDIOLA_ZIG_DESIGN.md).

pub const abi = @import("abi.zig");
pub const Activity = @import("activity.zig").Activity;
pub const ViewInteraction = abi.ViewInteraction;

test {
    _ = abi;
    _ = @import("activity.zig");
}
