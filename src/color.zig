//! Borrowed names and in-place straight RGBA transforms from MeshulaLab.

const std = @import("std");
const abi = @import("abi.zig");
pub const srgb = "srgb_rec709_scene";
pub const linear = "lin_rec709_scene";

/// Library-owned names, valid for the lifetime of the linked runtime.
pub fn spaceName(
    index: usize,
) ?[:0]const u8
{
    return std.mem.span(abi.lab_color_space_name(index) orelse return null);
}

pub fn convert(
    from: [:0]const u8,
    to: [:0]const u8,
    samples: [][4]f32,
) !void
{
    if (
        std.mem.indexOfScalar(u8, from, 0) != null
        or std.mem.indexOfScalar(u8, to, 0) != null
        or !abi.lab_color_convert_rgba(
            from.ptr,
            to.ptr,
            @ptrCast(samples.ptr),
            samples.len,
        )
    )
    {
        return error.UnsupportedColorSpace;
    }
}

/// Profile bytes are borrowed for this call. Discard samples on failure.
pub fn iccToSrgb(
    profile: []const u8,
    samples: [][4]f32,
) !void
{
    if (
        !abi.lab_color_icc_to_srgb(
            profile.ptr,
            profile.len,
            @ptrCast(samples.ptr),
            samples.len,
        )
    )
    {
        return error.UnsupportedProfile;
    }
}
