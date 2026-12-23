//! A hard-coded test app for the host loop: one activity with a counter
//! window.
//!
//!     zig build run-hello -- --frames 120

const std = @import("std");
const Studiola = @import("studiola");

const Hello = struct {
    count: u32 = 0,
    frames: u32 = 0,

    /// Draw and update the sample counter window.
    pub fn draw(
        self: *Hello,
        vi: *const Studiola.ViewInteraction,
    ) void
    {
        _ = vi;
        self.frames += 1;
        if (Studiola.zgui.begin("Hello", .{}))
        {
            if (Studiola.zgui.button("Click", .{}))
            {
                self.count += 1;
            }
            Studiola.zgui.text("clicks: {d}", .{self.count});
            Studiola.zgui.text("frames: {d}", .{self.frames});
        }
        Studiola.zgui.end();
    }
};

/// Run the Hello window and optional bounded frame counter.
pub fn main(
    init: std.process.Init,
) !u8
{
    var maybe_max_frames: ?u32 = null;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var i: usize = 1;
    while (i + 1 < args.len)
        : (i += 1)
    {
        if (std.mem.eql(u8, args[i], "--frames"))
        {
            maybe_max_frames = try std.fmt.parseInt(u32, args[i + 1], 10);
        }
    }

    var hello: Hello = .{};
    return Studiola.app_wrapper.main(
        init,
        Studiola.Activity(Hello){
            .name = "Hello",
            .state = &hello,
            .maybe_draw = Hello.draw,
        },
        .{
            .title = "Studiola Hello",
            .maybe_preferred_font = .{ .path = "PixelCode.ttf" },
            .maybe_max_frames = maybe_max_frames,
            // from zig-out/plugins/libhello-plugin.dylib, if installed
            .also_activate = &.{"Hello Plugin"},
        },
    );
}
