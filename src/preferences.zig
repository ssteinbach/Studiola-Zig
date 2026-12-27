//! Shared preferences. The native host owns the handle on the UI thread.
//! Pass a stable activity name. Reads return caller-owned copies.

const std = @import("std");
const c = @import("MeshulaLab").preferences;

pub const Values = c.LabPreferencesValues;
pub const open = c.lab_preferences_open;
pub const close = c.lab_preferences_close;
pub const defaults = c.lab_preferences_defaults;
pub const read = c.lab_preferences_read;
pub const save = c.lab_preferences_save;
pub const host = c.lab_preferences_host;
pub const apply_theme = c.lab_preferences_apply_theme;
pub const shutdown = c.lab_preferences_shutdown;
pub const default_font = c.lab_preferences_default_font;

test "Preferences: translated snapshot defaults and activity API"
{
    var values = std.mem.zeroes(Values);
    values.struct_size = @sizeOf(Values);
    try std.testing.expectEqual(@as(i32, 0), defaults(&values));
    try std.testing.expect(
        (
            !values.has_font_size
            and values.target_fps == 60
        ),
    );
    defer shutdown();
    try std.testing.expectError(
        error.PreferenceWrite,
        save_activity("", "test", "invalid"),
    );
    try std.testing.expectError(
        error.PreferenceRead,
        read_activity(std.testing.allocator, "", "test"),
    );
}

pub fn read_activity(
    allocator: std.mem.Allocator,
    activity: [:0]const u8,
    key: [:0]const u8,
) !?[]u8
{
    var value: [*c]const u8 = null;
    const status = c.lab_preferences_activity_read(
        host(),
        activity.ptr,
        key.ptr,
        &value,
    );
    if (status == c.LAB_PREF_MISSING)
    {
        return null;
    }
    if (status != c.LAB_PREF_OK)
    {
        return error.PreferenceRead;
    }
    return try allocator.dupe(u8, std.mem.span(value));
}

pub fn save_activity(
    activity: [:0]const u8,
    key: [:0]const u8,
    value: [:0]const u8,
) !void
{
    switch (
        c.lab_preferences_activity_save(
            host(),
            activity.ptr,
            key.ptr,
            value.ptr,
        )
    )
    {
        c.LAB_PREF_OK => {},
        c.LAB_PREF_CONFLICT => return error.PreferenceConflict,
        else => return error.PreferenceWrite,
    }
}
