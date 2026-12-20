//! Compares the Zig ABI mirrors in `abi.zig` with the real C header
//! (translated by translate-c): total size, alignment, field count, field
//! names in order, and every field offset.

const std = @import("std");
const abi = @import("abi");
const c = @import("c_abi");

/// Structural type equality across the Zig mirror and the translate-c view:
/// integers by signedness and width, pointers by pointee (optional and C
/// pointers are treated alike), structs by size (each pair is checked by
/// `check_pair`), functions by return and parameter types.
fn same_type(
    comptime A: type,
    comptime B: type,
) bool
{
    return switch (@typeInfo(A)) {
        .optional => |opt| same_type(opt.child, B),
        else =>
            switch (@typeInfo(B)) {
                .optional => |opt| same_type(A, opt.child),
                else => same_type_unwrapped(A, B),
            },
    };
}

fn same_type_unwrapped(
    comptime A: type,
    comptime B: type,
) bool
{
    switch (@typeInfo(A)) {
        .int => |ia|
            switch (@typeInfo(B)) {
                .int => |ib|
                    return (
                        ia.signedness == ib.signedness
                        and ia.bits == ib.bits
                    ),
                else => return false,
            },
        .float => |fa|
            switch (@typeInfo(B)) {
                .float => |fb| return fa.bits == fb.bits,
                else => return false,
            },
        .bool => return @typeInfo(B) == .bool,
        .void => return @typeInfo(B) == .void,
        .pointer => |pa|
            switch (@typeInfo(B)) {
                .pointer => |pb|
                    return (
                        pa.attrs.@"const" == pb.attrs.@"const"
                        and same_type(pa.child, pb.child)
                    ),
                else => return false,
            },
        .@"opaque" => return @typeInfo(B) == .@"opaque",
        .@"struct" =>
            return (
                @typeInfo(B) == .@"struct"
                and @sizeOf(A) == @sizeOf(B)
            ),
        .@"fn" => |fa|
            switch (@typeInfo(B)) {
                .@"fn" => |fb| {
                    if (fa.param_types.len != fb.param_types.len)
                    {
                        return false;
                    }
                    if (!same_type(fa.return_type.?, fb.return_type.?))
                    {
                        return false;
                    }
                    inline for (fa.param_types, fb.param_types)
                        |pa, pb|
                    {
                        if (!same_type(pa.?, pb.?))
                        {
                            return false;
                        }
                    }
                    return true;
                },
                else => return false,
            },
        else => return A == B,
    }
}

fn check_pair(
    comptime ZigType: type,
    comptime CType: type,
) !void
{
    const zig_info = @typeInfo(ZigType).@"struct";
    const c_info = @typeInfo(CType).@"struct";

    try std.testing.expectEqual(@sizeOf(CType), @sizeOf(ZigType));
    try std.testing.expectEqual(@alignOf(CType), @alignOf(ZigType));
    try std.testing.expectEqual(
        c_info.field_names.len,
        zig_info.field_names.len,
    );

    inline for (c_info.field_names, zig_info.field_names)
        |c_name, zig_name|
    {
        try std.testing.expectEqualStrings(c_name, zig_name);
        try std.testing.expectEqual(
            @offsetOf(CType, c_name),
            @offsetOf(ZigType, zig_name),
        );
        if (
            comptime !same_type(
                @FieldType(CType, c_name),
                @FieldType(ZigType, zig_name),
            )
        )
        {
            @compileError("field type differs from the C header: " ++ c_name);
        }
    }
}

test "ABI: ViewDimensions matches StudioCore.hpp"
{
    try check_pair(abi.ViewDimensions, c.LabViewDimensions);
}

test "ABI: ViewInteraction matches StudioCore.hpp"
{
    try check_pair(abi.ViewInteraction, c.LabViewInteraction);
}

test "ABI: Activity matches StudioCore.hpp"
{
    try check_pair(abi.Activity, c.LabActivity);
}

test "ABI: Provider matches StudioCore.hpp"
{
    try check_pair(abi.Provider, c.LabProvider);
}

test "ABI: ActivityConfig matches StudioCore.hpp"
{
    try check_pair(abi.ActivityConfig, c.LabActivityConfig);
}

test "ABI: Studio matches StudioCore.hpp"
{
    try check_pair(abi.Studio, c.LabStudio);
}

test "ABI: PluginDescriptor matches StudioCore.hpp"
{
    try check_pair(abi.PluginDescriptor, c.LabPluginDescriptor);
}

test "ABI: App matches App.h"
{
    try check_pair(abi.App, c.App);
}

test "ABI: window mode constants match StudioCore.hpp"
{
    try std.testing.expectEqual(
        @as(u32, c.LAB_WINDOW_MODE_FREE),
        abi.WINDOW_MODE_FREE,
    );
    try std.testing.expectEqual(
        @as(u32, c.LAB_WINDOW_MODE_DOCKED),
        abi.WINDOW_MODE_DOCKED,
    );
    try std.testing.expectEqual(
        @as(u32, c.LAB_WINDOW_MODE_FLOATING),
        abi.WINDOW_MODE_FLOATING,
    );
}

test "ABI: orchestrator externs match OrchestratorC.h signatures"
{
    inline for (
        .{
            "lab_orchestrator_create",
            "lab_orchestrator_destroy",
            "lab_orchestrator_register_provider",
            "lab_orchestrator_find_provider",
            "lab_orchestrator_register_activity",
            "lab_orchestrator_register_studio",
            "lab_orchestrator_activate_studio",
            "lab_orchestrator_activate_activity",
            "lab_orchestrator_deactivate_activity",
            "lab_orchestrator_service",
            "lab_orchestrator_run_activity_uis",
            "lab_orchestrator_run_main_menu",
            "lab_orchestrator_current_studio_name",
            "lab_orchestrator_get_activity_count",
            "lab_orchestrator_get_activity_name",
            "lab_orchestrator_is_activity_active",
            "lab_orchestrator_is_activity_ui_visible",
            "lab_orchestrator_get_studio_count",
            "lab_orchestrator_get_studio_name",
            "gApp",
            "lab_app_orchestrator",
            "lab_app_orchestrator_with_providers",
            "lab_app_destroy",
            "lab_color_space_count",
            "lab_color_space_at",
            "lab_color_space_from_name",
            "lab_color_space_to_name",
            "lab_color_convert_rgba_id",
            "lab_color_space_name",
            "lab_color_convert_rgba",
            "lab_color_icc_to_srgb",
        },
    ) |name|
    {
        if (
            comptime !same_type(
                @TypeOf(@field(c, name)),
                @TypeOf(@field(abi, name)),
            )
        )
        {
            @compileError("signature differs from OrchestratorC.h: " ++ name);
        }
    }
}

const Wrong = extern struct { a: u8 };
const Right = extern struct { a: u32 };

test "ABI: same_type rejects a changed signature"
{
    comptime {
        std.debug.assert(
            !same_type(
                fn (
                    c_int,
                ) void,
                fn (
                    c_uint,
                ) void,
            ),
        );
        std.debug.assert(
            !same_type(
                fn (
                    f32,
                ) void,
                fn (
                    c_int,
                ) void,
            ),
        );
        std.debug.assert(!same_type(*const Wrong, *const Right));
        std.debug.assert(
            same_type(
                ?*const fn (
                    ?*anyopaque,
                ) void,
                *const fn (
                    ?*anyopaque,
                ) void,
            ),
        );
    }
}

test "ABI: all Zig color IDs match the LabColor header"
{
    const info = @typeInfo(abi.ColorSpace).@"enum";
    try std.testing.expectEqual(
        @as(usize, c.LAB_COLOR_CATALOG_SIZE),
        info.field_names.len,
    );
    try std.testing.expectEqual(
        @sizeOf(c.LabColorSpace),
        @sizeOf(abi.ColorSpace),
    );
    inline for (info.field_names, info.field_values)
        |name, id|
    {
        try std.testing.expectEqual(
            @as(u32, id),
            @as(u32, @field(c, "LAB_COLOR_" ++ name)),
        );
    }
}
