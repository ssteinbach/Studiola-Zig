//! Drive MeshulaLab's ColorProvider from Zig via the LabCmd2 C ABI.
//! Links liblabcmd2_c (lc2_*) + libmeshcolor (meshcolor_register), one registry.
//!
//! Build LabCmd2 with -DLABCMD2_BUILD_FFI=ON and build MeshulaLab's meshcolor target.
//! Set LABCMD2_INCLUDE to the directory containing LabCmd2/labcmd2_c.h and
//! LABCMD2_LIB to the directory containing liblabcmd2_c. From this directory:
//!   zig translate-c -lc -I "$LABCMD2_INCLUDE" ../../MeshulaLab/src/Providers/Color/meshcolor_c.h > meshcolor.zig
//!   zig build-exe -L ../../MeshulaLab/build/lib -lmeshcolor -L "$LABCMD2_LIB" -llabcmd2_c -lc --dep meshcolor -Mroot=color_demo.zig -Mmeshcolor=meshcolor.zig -femit-bin=color_demo
//!   DYLD_LIBRARY_PATH=../../MeshulaLab/build/lib:"$LABCMD2_LIB" ./color_demo

const std = @import("std");
const c_api = @import("meshcolor");

var maybe_registry: ?*c_api.lc2_registry_t = null;

fn show(
    label: []const u8,
    method: [*c]const u8,
    params: [*c]const u8,
) !void
{
    var out: [*c]u8 = null;
    const status = c_api.lc2_call(maybe_registry, method, params, &out);
    defer if (out != null)
    {
        c_api.lc2_string_free(out);
    };
    if (
        status != 0
        or out == null
    )
    {
        return error.CommandFailed;
    }
    std.debug.print("{s}{s}\n", .{ label, std.mem.span(out) });
}

pub fn main(
) !void
{
    maybe_registry = (
        c_api.lc2_default_registry()
        orelse return error.NoRegistry
    );
    c_api.meshcolor_register(maybe_registry);

    try show("spaces:                 ", "color:spaces", "[]");
    try show(
        "sRGB(.5,.5,.5)->acescg:  ",
        "color:convert-rgb",
        "[0.5,0.5,0.5,\"srgb_texture\",\"acescg\"]",
    );
    try show(
        "rgb(1,1,1) lin_rec709:   ",
        "color:rgb-to-xyz",
        "[1,1,1,\"lin_rec709\"]",
    );
    try show("illuminant D65:          ", "color:illuminant", "[\"D65\"]");
    try show("589nm (sodium) -> RGB:   ", "color:wavelength-to-rgb", "[589]");
    try show(
        "viridis@0.5:             ",
        "color:colormap",
        "[\"viridis\",0.5]",
    );

    std.debug.print("PASS: Zig drove color:* via the LabCmd2 C ABI\n", .{});
}
