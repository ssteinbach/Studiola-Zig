//! Resolve an optional user font before starting the ImGui host.
//!
//! ## Resolution & Overrides
//!
//! - `Preference` accepts a path (absolute or relative to the working
//!   directory; on macOS, basenames are also searched in `~/Library/Fonts`).
//! - `STUDIOLA_FONT_PATH` overrides the preferred font path (an empty value
//!   disables loading and keeps ImGui's default font).
//! - `STUDIOLA_FONT_SIZE` overrides the logical pixel size.

const std = @import("std");
const builtin = @import("builtin");
const zlgl = @import("zlgl");

const gui = zlgl.zgui;

/// Preferred ImGui font. The path can be absolute or relative to the working
/// directory. On macOS a basename is also searched in ~/Library/Fonts.
/// A missing preferred font leaves ImGui's usual default in place.
pub const Preference = struct {
    /// Path to a TrueType or OpenType font.
    path: []const u8,
    /// Logical font size in pixels, before framebuffer scaling.
    size: f32 = 16,
};

/// Font bytes borrowed by ImGui until its context is destroyed.
pub const Loaded = struct {
    /// Caller-owned font data, borrowed by the atlas.
    bytes: []u8,
    /// Logical font size in pixels.
    size: f32,

    /// Select the loaded font before the first ImGui frame.
    /// The owner must keep the bytes alive until ImGui is destroyed.
    pub fn install(
        self: Loaded,
    ) gui.Font
    {
        const selected_font = gui.Io.add_font_from_memory(
            self.bytes,
            self.size,
        );
        gui.Io.set_default_font(selected_font);
        return selected_font;
    }

    /// Release the bytes after the ImGui context is destroyed.
    pub fn deinit(
        self: Loaded,
        allocator: std.mem.Allocator,
    ) void
    {
        allocator.free(self.bytes);
    }
};

/// Resolve the app preference and per-process font override. Returns null for
/// an absent preferred file or an explicitly empty override. Explicit paths
/// and sizes that cannot be read or parsed return errors to the caller.
pub fn load(
    allocator: std.mem.Allocator,
    io: std.Io,
    environ: *const std.process.Environ.Map,
    maybe_preference: ?Preference,
) !?Loaded
{
    const maybe_path = environ.get("STUDIOLA_FONT_PATH");
    const preference = if (maybe_path)
        |path|
        Preference{
            .path = path,
            .size = if (maybe_preference) |value| value.size else 16,
        }
    else
        maybe_preference orelse return null;
    if (preference.path.len == 0)
    {
        return null;
    }
    const size = if (environ.get("STUDIOLA_FONT_SIZE"))
        |value|
        try std.fmt.parseFloat(f32, value)
    else
        preference.size;
    if (
        !std.math.isFinite(size)
        or size <= 0
    )
    {
        return error.InvalidFontSize;
    }
    const bytes = if (maybe_path != null) try read_font(
        allocator,
        io,
        preference.path,
    )
    else (
        (try read_preferred(allocator, io, environ, preference.path))
        orelse return null
    );
    errdefer allocator.free(bytes);
    // ImGui's memory-font API expects an SFNT font of more than 100 bytes.
    if (
        bytes.len <= 100
        or !(
            std.mem.eql(u8, bytes[0..4], "\x00\x01\x00\x00")
            or std.mem.eql(u8, bytes[0..4], "OTTO")
            or std.mem.eql(u8, bytes[0..4], "ttcf")
            or std.mem.eql(u8, bytes[0..4], "true")
        )
    )
    {
        return error.InvalidFontFile;
    }
    return .{ .bytes = bytes, .size = size };
}

fn read_font(
    allocator: std.mem.Allocator,
    io: std.Io,
    path: []const u8,
) ![]u8
{
    return std.Io.Dir.cwd().readFileAlloc(
        io,
        path,
        allocator,
        .limited(64 * 1024 * 1024),
    );
}

fn read_preferred(
    allocator: std.mem.Allocator,
    io: std.Io,
    environ: *const std.process.Environ.Map,
    path: []const u8,
) !?[]u8
{
    if (read_font(allocator, io, path))
        |bytes|
    {
        return bytes;
    }
    else |err|
    {
        if (err != error.FileNotFound)
        {
            return err;
        }
    }
    if (
        builtin.os.tag != .macos
        or !std.mem.eql(u8, std.fs.path.basename(path), path)
    )
    {
        return null;
    }
    const home = environ.get("HOME") orelse return null;
    const installed_path = try std.fs.path.join(
        allocator,
        &.{ home, "Library", "Fonts", path },
    );
    defer allocator.free(installed_path);
    return read_font(allocator, io, installed_path)
    catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
}

// Access the C-backed font atlas from the pinned ImGui 1.91 wrapper in tests.
// zfw: allow snake-case -- existing C symbol
extern fn zguiIoGetFontsTexDataAsRgba32(
    width: *c_int,
    height: *c_int,
) [*]u8;

test "Font: preference fallback and environment override"
{
    const testing = std.testing;
    var environ = std.process.Environ.Map.init(testing.allocator);
    defer environ.deinit();
    const preference: Preference = .{ .path = "missing-example-font.ttf" };
    try testing.expect(
        (try load(testing.allocator, testing.io, &environ, null)) == null,
    );
    try testing.expect(
        (try load(testing.allocator, testing.io, &environ, preference))
        == null,
    );
    try environ.put("STUDIOLA_FONT_PATH", "missing-example-font.ttf");
    try testing.expectError(
        error.FileNotFound,
        load(testing.allocator, testing.io, &environ, preference),
    );
    try environ.put("STUDIOLA_FONT_SIZE", "-2");
    try testing.expectError(
        error.InvalidFontSize,
        load(testing.allocator, testing.io, &environ, preference),
    );
    try environ.put("STUDIOLA_FONT_PATH", "");
    try testing.expect(
        (try load(testing.allocator, testing.io, &environ, preference))
        == null,
    );
}

test "Font: installed PixelCode becomes the ImGui default"
{
    const testing = std.testing;
    var environ = try testing.environ.createMap(testing.allocator);
    defer environ.deinit();
    // Test the example preference independently of any user's override.
    try environ.put("STUDIOLA_FONT_SIZE", "18");
    _ = environ.swapRemove("STUDIOLA_FONT_PATH");
    const loaded = (
        try load(
            testing.allocator,
            testing.io,
            &environ,
            .{ .path = "PixelCode.ttf" },
        )
    ) orelse return error.SkipZigTest;
    defer loaded.deinit(testing.allocator);
    try testing.expectEqual(@as(f32, 18), loaded.size);
    gui.init(testing.allocator);
    defer gui.deinit();
    gui.Io.set_ini_filename(null);
    gui.Io.set_display_size(640, 480);
    gui.Io.set_delta_time(1.0 / 60.0);
    const selected_font = loaded.install();
    var width: c_int = 0;
    var height: c_int = 0;
    _ = zguiIoGetFontsTexDataAsRgba32(&width, &height);
    try testing.expect(
        (
            width > 0
            and height > 0
        ),
    );
    gui.new_frame();
    try testing.expectEqual(selected_font, gui.get_font());
    try testing.expectEqual(@as(f32, 18), gui.get_font_size());
    gui.end_frame();
}
