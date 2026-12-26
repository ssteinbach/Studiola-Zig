//! Typed wrapper for MeshulaLab's LabColor C API.
//!
//! See `convert` for sample layout and conversion rules, `convert_named`
//! for named spaces and `icc_to_srgb` for device profiles.
//!
//! ## Overview
//!
//! - Uses `nanocolor` for named color-space conversion and the platform ICC
//!   engine for device profiles on Apple systems.
//! - Samples are straight RGBA float tuples.
//! - All functions can be called standalone without creating a Studio or
//!   provider.

const std = @import("std");
const abi = @import("abi.zig");
/// Stable nonexhaustive LabColor space IDs. Runtime availability may vary.
pub const Space = abi.ColorSpace;
/// Encoded sRGB with Rec.709 primaries and D65 white point.
pub const srgb: Space = .srgb_rec709;
/// Linear Rec.709 with D65 white point, without the sRGB transfer curve.
pub const linear: Space = .linear_rec709;

/// Number of currently available catalog spaces in the linked library.
pub fn space_count(
) usize
{
    return abi.lab_color_space_count();
}

/// Stable ID at a zero-based enumeration index, or null out of range.
/// For persistent references, use the canonical name or ID, not the index.
pub fn space_at(
    index: usize,
) ?Space
{
    const id = abi.lab_color_space_at(index);
    return if (id == 0) null else @enumFromInt(id);
}

/// Resolve a case-sensitive canonical name or supported compatibility alias
/// or description. Null indicates empty, unknown or invalid input. Rejects
/// embedded NUL bytes. The name need only outlive the call.
pub fn from_name(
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

/// Borrow the canonical NUL-terminated name for a supported space. Returns
/// null for unknown or unavailable IDs. The name lives in the linked runtime.
pub fn name_of(
    space: Space,
) ?[:0]const u8
{
    return std.mem.span(
        abi.lab_color_space_to_name(@intFromEnum(space)) orelse return null,
    );
}

/// Borrow a canonical name by zero-based enumeration index. Returns null
/// out of range. The name remains valid for the linked runtime lifetime.
pub fn space_name(
    index: usize,
) ?[:0]const u8
{
    return std.mem.span(abi.lab_color_space_name(index) orelse return null);
}

/// Convert straight RGBA floats in place through LabColor. Applies the source
/// and destination transfer functions around the linear RGB transform. RGB
/// may be outside [0, 1] after conversion, and alpha is unchanged. Empty
/// batches are allowed. Unsupported space IDs fail before writing with
/// `error.UnsupportedColorSpace`. The caller owns the samples.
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

/// Resolve file or CLI names and convert the samples in place as in
/// `convert`.
/// Unknown names return `error.UnsupportedColorSpace` without modifying data.
/// For repeated transforms, resolve IDs once and use `convert` directly.
pub fn convert_named(
    from: [:0]const u8,
    to: [:0]const u8,
    samples: [][4]f32,
) !void
{
    try convert(
        from_name(from) orelse return error.UnsupportedColorSpace,
        from_name(to) orelse return error.UnsupportedColorSpace,
        samples,
    );
}

/// Convert straight RGBA samples from an original RGB ICC profile to encoded
/// extended sRGB using Apple's color engine. Alpha remains unchanged. The
/// profile is borrowed for the call (128 bytes to 4 MiB). Returns
/// `error.UnsupportedProfile` for invalid profiles, unsupported platforms or
/// failed conversion. Discard the scratch samples on error, because some
/// RGB components may already have been converted.
pub fn icc_to_srgb(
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
