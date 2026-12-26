//! Zig plugins for MeshulaLab hosts.
//!
//! A plugin is a shared library that exports `LabGetPluginDescriptor`. This
//! module generates that descriptor at comptime from plain Zig structs.
//!
//! ## Quick Start
//!
//! ```zig
//! //! A viewer plugin that counts its UI frames.
//!
//! const Studiola = @import("studiola");
//!
//! const Viewer = struct {
//!     pub const LAB_NAME: [:0]const u8 = "Viewer";
//!
//!     frames: u64 = 0,
//!
//!     /// Count and display calls to the UI callback.
//!     pub fn draw(
//!         self: *Viewer,
//!         _: *const Studiola.ViewInteraction,
//!     ) void
//!     {
//!         self.frames += 1;
//!         if (Studiola.zgui.begin("Viewer", .{}))
//!         {
//!             Studiola.zgui.text("Frames: {d}", .{self.frames});
//!         }
//!         Studiola.zgui.end();
//!     }
//! };
//!
//! comptime {
//!     Studiola.plugin.export_plugin(
//!         .{
//!             .name = "viewer-plugin",
//!             .version = "0.1.0",
//!             .activities = .{Viewer},
//!         },
//!     );
//! }
//! ```
//!
//! ## Activity Contract
//!
//! Each activity type declares `LAB_NAME` and any subset of:
//!
//! - **Hooks** (matching `Activity(T)` signatures): `draw`, `update`,
//!   `activate`, `deactivate`, `menu`, `toolbar`, `render`, `hover_bid`,
//!   `hovering`, `drag_bid`, `dragging`
//! - **Metadata**: optional `LAB_DOCUMENTATION: [:0]const u8`
//! - **Lifecycle**: optional `init(allocator) !T` (defaults to `.{}`) and
//!   `deinit(*T, allocator)`
//!
//! ## Lifetime & Unloading
//!
//! - Each `CreateActivity` call allocates one state instance; the current host
//!   caches created activities by name across activation/deactivation.
//! - `DestroyActivity` invokes `deinit` (as does a later creation failure after
//!   successful `init`).
//! - **Unloading rule:** Hosts must release created instances before unloading
//!   the plugin library.
//! - The shim in `src/shim/zig_activity.cpp` supplies the native C++ `Activity`
//!   instance expected by `LabApp`.

const std = @import("std");
const abi = @import("abi.zig");
const activity_mod = @import("activity.zig");

const Activity = activity_mod.Activity;
const zlgl = @import("zlgl");
const zgui = zlgl.zgui;

/// The plugin dylib holds its own copy of the Zig side of zgui (the C ImGui
/// and its one context live in the shared library), so its formatting buffer
/// is set up while any of its activities exists. Not atomic: plugin
/// activities must be created and destroyed on the UI thread.
var live_activities: usize = 0;

fn track_created(
) void
{
    if (live_activities == 0)
    {
        zgui.init_no_context(std.heap.c_allocator);
    }
    live_activities += 1;
}

fn track_destroyed(
) void
{
    live_activities -= 1;
    if (live_activities == 0)
    {
        zgui.deinit_no_context();
    }
}

/// MeshulaLab's `LABRAVEN_ABI_VERSION` (the plugin loader rejects others).
pub const FRAMEWORK_ABI_VERSION: c_int = 1;

/// Hooks that are forwarded when a type declares them.
const HOOKS = [_][:0]const u8{
    "draw",
    "update",
    "activate",
    "deactivate",
    "menu",
    "toolbar",
    "render",
    "hover_bid",
    "hovering",
    "drag_bid",
    "dragging",
};

/// The per-created-instance object behind a plugin activity.
fn Handle(
    comptime T: type,
) type
{
    return struct {
        allocator: std.mem.Allocator,
        state: T,
        registration: *Activity(T).Registration,
    };
}

/// The hook `name` of `T`, or null.
fn hook(
    comptime T: type,
    comptime name: []const u8,
) @FieldType(Activity(T), "maybe_" ++ name)
{
    return (
        if (comptime @hasDecl(T, name)) @field(T, name)
        else null
    );
}

fn create_one(
    comptime T: type,
) ?*abi.Activity
{
    return create_one_or_error(T) catch null;
}

// An error-returning body, so the errdefers below run on every failure.
fn create_one_or_error(
    comptime T: type,
) !*abi.Activity
{
    const allocator = std.heap.c_allocator;
    const handle = try allocator.create(Handle(T));
    errdefer allocator.destroy(handle);

    handle.allocator = allocator;
    if (comptime @hasDecl(T, "init"))
    {
        handle.state = try T.init(allocator);
    }
    else
    {
        handle.state = .{};
    }
    errdefer if (comptime @hasDecl(T, "deinit"))
    {
        handle.state.deinit(allocator);
    };

    var typed: Activity(T) = .{
        .name = T.LAB_NAME,
        .state = &handle.state,
        .maybe_documentation = if (comptime @hasDecl(T, "LAB_DOCUMENTATION")) (
            T.LAB_DOCUMENTATION
        )
        else null,
    };
    inline for (HOOKS)
        |hook_name|
    {
        @field(typed, "maybe_" ++ hook_name) = hook(T, hook_name);
    }

    const registration = try typed.register(allocator);
    errdefer registration.destroy();
    registration.maybe_owner = handle;
    handle.registration = registration;

    const lab_activity = (
        abi.studiola_make_zig_activity(registration.lab())
        orelse return error.OutOfMemory
    );
    track_created();
    return lab_activity;
}

fn destroy_one(
    comptime T: type,
    lab_activity: *abi.Activity,
) void
{
    const context = abi.studiola_destroy_zig_activity(lab_activity).?;
    const registration: *Activity(T).Registration = @ptrCast(
        @alignCast(context),
    );
    const handle: *Handle(T) = @ptrCast(
        @alignCast(registration.maybe_owner.?),
    );
    const allocator = handle.allocator;
    if (comptime @hasDecl(T, "deinit"))
    {
        handle.state.deinit(allocator);
    }
    registration.destroy();
    allocator.destroy(handle);
    track_destroyed();
}

/// Generate a static activity-plugin descriptor from a comptime specification
/// containing `.name`, `.version` and `.activities`, a tuple of activity
/// types.
/// Types declare a unique `LAB_NAME`, optional `LAB_DOCUMENTATION` and the
/// hooks supported by `Activity(T)`. Each create allocates state using the C
/// allocator and optional `init`, and each destroy calls optional `deinit`.
/// The current helper advertises no provider or studio factories. Create and
/// destroy activities on the UI thread. Keep the plugin library loaded while
/// any callbacks or created instances are in use.
pub fn Plugin(
    comptime spec: anytype,
) type
{
    const count = spec.activities.len;
    const names: [count][:0]const u8 = comptime names: {
        var out: [count][:0]const u8 = undefined;
        for (spec.activities, 0..)
            |T, i|
        {
            if (!@hasDecl(T, "LAB_NAME"))
            {
                @compileError(
                    "plugin activity "
                    ++ @typeName(T)
                    ++ " needs `pub const LAB_NAME: [:0]const u8`",
                );
            }
            out[i] = T.LAB_NAME;
            for (out[0..i])
                |earlier|
            {
                if (std.mem.eql(u8, earlier, T.LAB_NAME))
                {
                    @compileError(
                        "duplicate plugin activity name: " ++ T.LAB_NAME,
                    );
                }
            }
        }
        break :names out;
    };

    return struct {
        /// Static descriptor in plugin storage. The host borrows this table
        /// and its metadata for as long as the shared library is loaded.
        pub const descriptor: abi.PluginDescriptor = .{
            .maybe_get_abi_version = abi_version,
            .maybe_get_provenance = provenance,
            .maybe_get_plugin_name = plugin_name,
            .maybe_get_plugin_version = plugin_version,
            .maybe_get_activity_count = activity_count,
            .maybe_get_activity_name = activity_name,
            .maybe_create_activity = create_activity,
            .maybe_destroy_activity = destroy_activity,
            // PluginLoader calls these on every plugin when looking up a
            // provider or studio, so they must exist.
            .maybe_get_provider_count = zero_count,
            .maybe_get_provider_name = no_name,
            .maybe_create_provider = no_provider,
            .maybe_destroy_provider = no_destroy_provider,
            .maybe_get_studio_count = zero_count,
            .maybe_get_studio_name = no_name,
            .maybe_create_studio = no_studio,
            .maybe_destroy_studio = no_destroy_studio,
        };

        /// C-callable accessor for the static descriptor. Normally exported
        /// as `LabGetPluginDescriptor` by `export_plugin`.
        pub fn get_descriptor(
        ) callconv(.c) ?*const abi.PluginDescriptor
        {
            return &descriptor;
        }

        fn abi_version(
        ) callconv(.c) c_int
        {
            return FRAMEWORK_ABI_VERSION;
        }

        fn provenance(
        ) callconv(.c) ?[*:0]const u8
        {
            return "studiola-zig";
        }

        fn plugin_name(
        ) callconv(.c) ?[*:0]const u8
        {
            return spec.name.ptr;
        }

        fn plugin_version(
        ) callconv(.c) ?[*:0]const u8
        {
            return spec.version.ptr;
        }

        fn activity_count(
        ) callconv(.c) c_int
        {
            return count;
        }

        fn activity_name(
            index: c_int,
        ) callconv(.c) ?[*:0]const u8
        {
            if (
                index < 0
                or index >= count
            )
            {
                return null;
            }
            return names[@intCast(index)].ptr;
        }

        fn create_activity(
            name: [*:0]const u8,
        ) callconv(.c) ?*abi.Activity
        {
            inline for (spec.activities)
                |T|
            {
                if (std.mem.eql(u8, std.mem.span(name), T.LAB_NAME))
                {
                    return create_one(T);
                }
            }
            return null;
        }

        fn destroy_activity(
            maybe_activity: ?*abi.Activity,
        ) callconv(.c) void
        {
            const lab_activity = maybe_activity orelse return;
            // the name lives in memory destroy_one frees, so match first
            const name = std.mem.span(lab_activity.maybe_name.?);
            inline for (spec.activities)
                |T|
            {
                if (std.mem.eql(u8, name, T.LAB_NAME))
                {
                    destroy_one(T, lab_activity);
                    return;
                }
            }
        }

        fn zero_count(
        ) callconv(.c) c_int
        {
            return 0;
        }

        fn no_name(
            index: c_int,
        ) callconv(.c) ?[*:0]const u8
        {
            _ = index;
            return null;
        }

        fn no_provider(
            name: [*:0]const u8,
        ) callconv(.c) ?*abi.Provider
        {
            _ = name;
            return null;
        }

        fn no_destroy_provider(
            provider: ?*abi.Provider,
        ) callconv(.c) void
        {
            _ = provider;
        }

        fn no_studio(
            name: [*:0]const u8,
        ) callconv(.c) ?*abi.Studio
        {
            _ = name;
            return null;
        }

        fn no_destroy_studio(
            studio: ?*abi.Studio,
        ) callconv(.c) void
        {
            _ = studio;
        }
    };
}

/// Export the `LabGetPluginDescriptor` entry point for the activity plugin
/// described by `spec` (`.name`, `.version`, `.activities`). Call once from a
/// `comptime` block in the shared library root. Build against the same
/// MeshulaLab and zlgl runtime ABI as the host. Use the host's ImGui context.
pub fn export_plugin(
    comptime spec: anytype,
) void
{
    @export(
        &Plugin(spec).get_descriptor,
        .{ .name = abi.PLUGIN_ENTRY_SYMBOL },
    );
}

const TestActivity = struct {
    pub const LAB_NAME: [:0]const u8 = "TestActivity";
    pub const LAB_DOCUMENTATION: [:0]const u8 = "a test";

    var draws: u32 = 0;
    var inits: u32 = 0;
    var deinits: u32 = 0;

    value: u32 = 0,

    /// Initialize the test instance.
    pub fn init(
        allocator: std.mem.Allocator,
    ) !TestActivity
    {
        _ = allocator;
        inits += 1;
        return .{ .value = 41 };
    }

    /// Record destruction of the test instance.
    pub fn deinit(
        self: *TestActivity,
        allocator: std.mem.Allocator,
    ) void
    {
        _ = allocator;
        _ = self;
        deinits += 1;
    }

    /// Record a frame dispatched to the test instance.
    pub fn draw(
        self: *TestActivity,
        vi: *const abi.ViewInteraction,
    ) void
    {
        _ = vi;
        self.value += 1;
        draws = self.value;
    }
};

const PlainActivity = struct {
    pub const LAB_NAME: [:0]const u8 = "Plain";
};

const TestPlugin = Plugin(
    .{
        .name = "test-plugin",
        .version = "1.2.3",
        .activities = .{ TestActivity, PlainActivity },
    },
);

test "plugin: descriptor reports the plugin and its activities"
{
    const descriptor = TestPlugin.get_descriptor().?;
    try std.testing.expectEqual(
        FRAMEWORK_ABI_VERSION,
        descriptor.maybe_get_abi_version.?(),
    );
    try std.testing.expectEqualStrings(
        "test-plugin",
        std.mem.span(descriptor.maybe_get_plugin_name.?().?),
    );
    try std.testing.expectEqualStrings(
        "1.2.3",
        std.mem.span(descriptor.maybe_get_plugin_version.?().?),
    );
    try std.testing.expectEqual(
        @as(c_int, 2),
        descriptor.maybe_get_activity_count.?(),
    );
    try std.testing.expectEqualStrings(
        "TestActivity",
        std.mem.span(descriptor.maybe_get_activity_name.?(0).?),
    );
    try std.testing.expectEqualStrings(
        "Plain",
        std.mem.span(descriptor.maybe_get_activity_name.?(1).?),
    );
    try std.testing.expect(descriptor.maybe_get_activity_name.?(2) == null);
    try std.testing.expect(descriptor.maybe_get_activity_name.?(-1) == null);
    try std.testing.expectEqual(
        @as(c_int, 0),
        descriptor.maybe_get_provider_count.?(),
    );
    try std.testing.expectEqual(
        @as(c_int, 0),
        descriptor.maybe_get_studio_count.?(),
    );
    try std.testing.expect(descriptor.maybe_create_activity.?("Nope") == null);
}

test "plugin: a created activity is a C++ Activity that forwards to Zig"
{
    const descriptor = TestPlugin.get_descriptor().?;
    TestActivity.inits = 0;
    TestActivity.deinits = 0;
    TestActivity.draws = 0;

    const lab = descriptor.maybe_create_activity.?("TestActivity").?;
    try std.testing.expectEqual(@as(u32, 1), TestActivity.inits);
    // the instance is the shim's C++ object, not the Zig handle
    try std.testing.expect(lab.maybe_instance != null);
    try std.testing.expectEqualStrings(
        "TestActivity",
        std.mem.span(lab.maybe_name.?),
    );
    try std.testing.expect(lab.maybe_run_ui != null);
    try std.testing.expect(lab.maybe_update == null);
    try std.testing.expectEqualStrings(
        "a test",
        std.mem.span(lab.maybe_documentation.?(lab.maybe_instance).?),
    );

    const vi = std.mem.zeroes(abi.ViewInteraction);
    lab.maybe_run_ui.?(lab.maybe_instance, &vi);
    lab.maybe_run_ui.?(lab.maybe_instance, &vi);
    try std.testing.expectEqual(@as(u32, 43), TestActivity.draws);

    descriptor.maybe_destroy_activity.?(lab);
    try std.testing.expectEqual(@as(u32, 1), TestActivity.deinits);
}

test "plugin: activities are independent and hookless ones are allowed"
{
    const descriptor = TestPlugin.get_descriptor().?;
    TestActivity.draws = 0;
    const first = descriptor.maybe_create_activity.?("TestActivity").?;
    const second = descriptor.maybe_create_activity.?("TestActivity").?;
    const plain = descriptor.maybe_create_activity.?("Plain").?;
    try std.testing.expect(plain.maybe_run_ui == null);
    try std.testing.expect(first.maybe_instance != second.maybe_instance);

    const vi = std.mem.zeroes(abi.ViewInteraction);
    first.maybe_run_ui.?(first.maybe_instance, &vi);
    first.maybe_run_ui.?(first.maybe_instance, &vi);
    second.maybe_run_ui.?(second.maybe_instance, &vi);
    try std.testing.expectEqual(@as(u32, 42), TestActivity.draws);

    descriptor.maybe_destroy_activity.?(plain);
    descriptor.maybe_destroy_activity.?(second);
    descriptor.maybe_destroy_activity.?(first);
}
