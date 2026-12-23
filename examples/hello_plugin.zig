//! A Zig plugin with one activity. Build it with `zig build install-hello-plugin`
//! (installed to <prefix>/plugins, where the host finds it when it is run
//! from <prefix>/bin).

const std = @import("std");
const Studiola = @import("studiola");

const HelloPlugin = struct {
    pub const LAB_NAME: [:0]const u8 = "Hello Plugin";
    pub const LAB_DOCUMENTATION: [:0]const u8 = (
        "An activity loaded from a plugin"
    );

    clicks: u32 = 0,

    /// Draw the plugin counter window.
    pub fn draw(
        self: *HelloPlugin,
        vi: *const Studiola.ViewInteraction,
    ) void
    {
        _ = vi;
        if (Studiola.zgui.begin("Hello Plugin", .{}))
        {
            if (Studiola.zgui.button("Click", .{}))
            {
                self.clicks += 1;
            }
            Studiola.zgui.text("plugin clicks: {d}", .{self.clicks});
        }
        Studiola.zgui.end();
    }
};

comptime {
    Studiola.plugin.export_plugin(
        .{
            .name = "hello-plugin",
            .version = "0.1.0",
            .activities = .{HelloPlugin},
        },
    );
}
