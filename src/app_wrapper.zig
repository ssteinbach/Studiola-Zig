//! Run a windowed Studiola with MeshulaLab and ImGui.
//! See `main` for a complete app and the frame lifecycle. Use `Options`
//! to configure the window, shared services and startup hooks.

const std = @import("std");
const zlgl = @import("zlgl");
const abi = @import("abi.zig");
const font = @import("font.zig");
const preferences = @import("preferences.zig");

const zgui = zlgl.zgui;
const zplot = zlgl.zplot;
const native = zlgl.native;

/// An optional default font preference for a windowed app.
pub const FontPreference = font.Preference;

/// Initial window options and lifecycle hooks. Borrowed state, names,
/// provider descriptions and function pointers must remain valid throughout
/// the blocking `main` call.
pub const Options = struct {
    /// NUL-terminated title of the host window.
    title: [:0]const u8 = "Studiola",
    /// Requested initial window width and height, in window coordinates.
    size: [2]i32 = .{ 1280, 800 },
    /// Preferred default ImGui font, searched locally if present.
    /// STUDIOLA_FONT_PATH and STUDIOLA_FONT_SIZE override the preference.
    maybe_preferred_font: ?FontPreference = null,
    /// Provider descriptors registered before activity activation requests.
    /// Their original states must remain alive until `main` returns.
    providers: []const abi.Provider = &.{},
    /// Names of other registered activities (for example from plugins) to
    /// activate at startup, after the ones passed to `main`.
    also_activate: []const [:0]const u8 = &.{},
    /// Called after provider/activity registration and startup activation
    /// requests. The actual activations are deferred to host service.
    maybe_post_init: ?*const fn (
    ) void = null,
    /// Called during window cleanup, before destroying LabApp. This may
    /// run after a partial initialization failure. Keep it safe in that case.
    maybe_pre_shutdown: ?*const fn (
    ) void = null,
    /// Stop when the draw-frame counter reaches this limit. Null runs until
    /// the window or host requests shutdown.
    maybe_max_frames: ?u32 = null,
};

// Planned (see STUDIOLA_ZIG_DESIGN.md 4.3): layout spec, plugin dir override,
// file drop, logger.

/// The exit code `main` returns when the host fails to start.
pub const EXIT_FAILURE: u8 = 1;

/// Set by the first `main` call. The LabApp, ImGui and ImPlot are process
/// singletons, so a second app in one process is refused.
var has_run: bool = false;

/// One registered activity, type-erased for cleanup.
const Registered = struct {
    ptr: *anyopaque,
    destroy: *const fn (
        *anyopaque,
    ) void,
};

/// Run a windowed app on the UI thread, once per process. Pass one
/// Activity or a tuple of Activities. The call blocks until the window
/// closes, the app requests Quit or the optional frame limit is reached.
///
/// The wrapper registers Providers and Activities, requests activation
/// by name and runs the frame loop. Each frame starts ImGui, runs
/// LabApp's menus, dockspace, Activity UIs and viewport dispatch, then
/// renders. The host destroys its orchestrator and registrations before
/// returning. Keep caller-owned state alive at stable addresses until then.
///
/// Returns 0 on normal exit and `EXIT_FAILURE` on startup failure or a
/// repeated call.
///
/// ## Example
///
/// ```zig
/// //! A windowed app with a single viewer.
///
/// const std = @import("std");
/// const studiola = @import("studiola");
///
/// const Viewer = struct {
///     /// Draw the viewer window.
///     pub fn draw(
///         _: *Viewer,
///         _: *const studiola.ViewInteraction,
///     ) void
///     {
///         if (studiola.zgui.begin("Viewer", .{}))
///         {
///             studiola.zgui.text("Ready", .{});
///         }
///         studiola.zgui.end();
///     }
/// };
///
/// /// Start the viewer and return the host exit status.
/// pub fn main(
///     init: std.process.Init,
/// ) u8
/// {
///     var viewer: Viewer = .{};
///     return studiola.app_wrapper.main(
///         init,
///         studiola.Activity(Viewer){
///             .name = "Viewer",
///             .state = &viewer,
///             .maybe_draw = Viewer.draw,
///         },
///         .{ .title = "Viewer" },
///     );
/// }
/// ```
pub fn main(
    init: std.process.Init,
    activities: anytype,
    options: Options,
) u8
{
    if (has_run)
    {
        std.log.err(
            "studiola: app_wrapper.main can run once per process",
            .{},
        );
        return EXIT_FAILURE;
    }
    has_run = true;

    const tuple = if (comptime is_tuple(@TypeOf(activities))) activities
    else .{activities};
    const Runner = RunnerFor(@TypeOf(tuple));
    const prefs = preferences.host();
    defer preferences.shutdown();
    var saved = std.mem.zeroes(preferences.Values);
    saved.struct_size = @sizeOf(preferences.Values);
    _ = preferences.read(prefs, &saved);
    const preferred = (
        options.maybe_preferred_font
        orelse FontPreference{
            .path = if (saved.has_font_path) std.mem.span(saved.font_path)
            else "",
            .size = if (saved.has_font_size) saved.font_size else 16,
        }
    );
    const maybe_font = font.load(
        init.gpa,
        init.io,
        init.environ_map,
        preferred,
    )
    catch |err| blk: {
        std.log.warn(
            "studiola: font preference ignored ({s})",
            .{@errorName(err)},
        );
        break :blk null;
    };
    defer if (maybe_font)
        |loaded_font|
    {
        loaded_font.deinit(init.gpa);
    };
    const fallback_size = if (init.environ_map.get("STUDIOLA_FONT_SIZE"))
        |raw|
        std.fmt.parseFloat(f32, raw) catch 0
    else if (
        saved.has_font_size
        and options.maybe_preferred_font == null
    ) saved.font_size
    else 0;
    return Runner.run(init.gpa, tuple, options, maybe_font, fallback_size);
}

fn is_tuple(
    comptime T: type,
) bool
{
    return switch (@typeInfo(T)) {
        .@"struct" => |info| info.is_tuple,
        else => false,
    };
}

fn RunnerFor(
    comptime Tuple: type,
) type
{
    const count = @typeInfo(Tuple).@"struct".field_names.len;

    return struct {
        var allocator: std.mem.Allocator = undefined;
        var activities: Tuple = undefined;
        var options: Options = undefined;
        var maybe_font: ?font.Loaded = null;
        var default_size: f32 = 0;
        var registered: [count]?Registered = @splat(null);
        var frames: u32 = 0;
        var failed: bool = false;
        /// on_init ran to completion
        var initialized: bool = false;

        fn run(
            gpa: std.mem.Allocator,
            tuple: Tuple,
            opts: Options,
            loaded_font: ?font.Loaded,
            fallback_size: f32,
        ) u8
        {
            allocator = gpa;
            activities = tuple;
            options = opts;
            maybe_font = loaded_font;
            default_size = fallback_size;
            frames = 0;
            failed = false;
            initialized = false;

            const window_ok = zlgl.app.run(
                .{
                    .title = opts.title.ptr,
                    .width = opts.size[0],
                    .height = opts.size[1],
                    .maybe_init = on_init,
                    .draw = on_draw,
                    .maybe_cleanup = on_cleanup,
                    .maybe_quit_requested = quit_requested,
                },
            );

            maybe_font = null;
            if (window_ok == false)
            {
                std.log.err("studiola: could not create the window", .{});
                return EXIT_FAILURE;
            }
            return if (failed) EXIT_FAILURE else 0;
        }

        fn on_init(
        ) void
        {
            // Docking is required by the studio layouts and the dockspace.
            _ = preferences.apply_theme(preferences.host());
            zgui.Io.set_config_flags(
                .{ .dock_enable = true, .nav_enable_keyboard = true },
            );

            if (maybe_font)
                |loaded|
            {
                _ = loaded.install();
            }
            else if (
                default_size >= 10
                and default_size <= 24
            )
            {
                _ = preferences.default_font(default_size);
            }

            // ImGui is ready. Create the shared plotting context before the
            // host or any activity can issue ImPlot calls.
            zplot.init();

            // Creates the LabApp (orchestrator, CSP, plugins, built-ins).
            const orch = abi.lab_app_orchestrator_with_providers(
                options.providers.ptr,
                options.providers.len,
            ) orelse {
                std.log.err(
                    "studiola: could not initialize app providers",
                    .{},
                );
                failed = true;
                return;
            };

            inline for (0..count)
                |i|
            {
                const Act = @TypeOf(activities[i]);
                const reg = activities[i].register(allocator)
                catch {
                    failed = true;
                    return;
                };
                registered[i] = .{
                    .ptr = reg,
                    .destroy = struct {
                        fn destroy(
                            ptr: *anyopaque,
                        ) void
                        {
                            const registration: *Act.Registration = @ptrCast(
                                @alignCast(ptr),
                            );
                            registration.destroy();
                        }
                    }.destroy,
                };
                if (reg.register_with(orch) == false)
                {
                    std.log.err(
                        "studiola: could not register activity {s}",
                        .{reg.owned_name},
                    );
                    failed = true;
                    return;
                }
                abi.lab_orchestrator_activate_activity(
                    orch,
                    reg.owned_name.ptr,
                );
            }

            for (options.also_activate)
                |name|
            {
                abi.lab_orchestrator_activate_activity(orch, name.ptr);
            }

            if (options.maybe_post_init)
                |post_init|
            {
                post_init();
            }
        }

        fn on_draw(
        ) void
        {
            frames += 1;

            zgui.new_frame();
            if (abi.g_app().maybe_gui)
                |gui|
            {
                gui();
            }
            zgui.render();
            native.ImGui_ImplLabGL_RenderDrawData(
                @ptrCast(zgui.get_draw_data()),
            );
        }

        fn quit_requested(
        ) bool
        {
            if (failed)
            {
                return true;
            }
            if (options.maybe_max_frames)
                |max|
            {
                if (frames >= max)
                {
                    return true;
                }
            }
            if (abi.g_app().maybe_is_running)
                |is_running|
            {
                return is_running() == false;
            }
            return false;
        }

        fn on_cleanup(
        ) void
        {
            if (options.maybe_pre_shutdown)
                |pre_shutdown|
            {
                pre_shutdown();
            }

            // The orchestrator calls into activities while it shuts down, so
            // the registrations (callback contexts) outlive it.
            abi.lab_app_destroy();
            zplot.deinit();

            for (&registered)
                |*maybe_reg|
            {
                if (maybe_reg.*)
                    |reg|
                {
                    reg.destroy(reg.ptr);
                    maybe_reg.* = null;
                }
            }
        }
    };
}

test "app_wrapper: tuple detection"
{
    try std.testing.expect(is_tuple(@TypeOf(.{ 1, 2 })));
    try std.testing.expect(!is_tuple(struct { first: u8 }));
    try std.testing.expect(!is_tuple(u8));
}
