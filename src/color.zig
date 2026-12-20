//! Borrowed names and in-place straight RGBA transforms from MeshulaLab.

const std = @import("std");
const abi = @import("abi.zig");
pub const Space = abi.ColorSpace;
pub const srgb: Space = .srgb_rec709;
pub const linear: Space = .linear_rec709;

pub fn spaceCount(
) usize
{
    return abi.lab_color_space_count();
}

pub fn spaceAt(
    index: usize,
) ?Space
{
    const id = abi.lab_color_space_at(index);
    return if (id == 0) null else @enumFromInt(id);
}

pub fn fromName(
    name: [:0]const u8,
) ?Space
{
    if (std.mem.indexOfScalar(u8, name, 0) != null)
    {
        return null;
    }
    const id = abi.lab_color_space_from_name(name.ptr);
    return if (id == 0) null else @enumFromInt(id);
}

/// Library-owned canonical name. Unknown IDs have no name.
pub fn nameOf(
    space: Space,
) ?[:0]const u8
{
    return std.mem.span(
        abi.lab_color_space_to_name(@intFromEnum(space)) orelse return null,
    );
}

/// Library-owned names, valid for the lifetime of the linked runtime.
pub fn spaceName(
    index: usize,
) ?[:0]const u8
{
    return std.mem.span(abi.lab_color_space_name(index) orelse return null);
}

/// Convert a batch in place without any string lookup.
pub fn convert(
    from: Space,
    to: Space,
    samples: [][4]f32,
) !void
{
    if (
        !abi.lab_color_convert_rgba_id(
            @intFromEnum(from),
            @intFromEnum(to),
            @ptrCast(samples.ptr),
            samples.len,
        )
    )
    {
        return error.UnsupportedColorSpace;
    }
}

/// Resolve file or CLI names once, then use the same typed operation.
pub fn convertNamed(
    from: [:0]const u8,
    to: [:0]const u8,
    samples: [][4]f32,
) !void
{
    try convert(
        fromName(from) orelse return error.UnsupportedColorSpace,
        fromName(to) orelse return error.UnsupportedColorSpace,
        samples,
    );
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
