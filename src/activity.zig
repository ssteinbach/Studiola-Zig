//! `Activity(T)`: the typed way to hand a Zig struct to MeshulaLab's
//! orchestrator.
//!
//! The user fills in plain Zig function pointers (no `callconv(.c)`):
//!
//!     const act = Activity(Viewer){
//!         .name = "Viewer",
//!         .state = &viewer,
//!         .draw = Viewer.draw,
//!     };
//!     const reg = try act.register(allocator);
//!     _ = reg.register_with(orch);
//!     ... run, then lab_app_destroy() ...
//!     reg.destroy(); // only after the orchestrator is gone
//!
//! The `LabActivity` callbacks receive `instance`; it points at a heap
//! `Registration` that holds the typed state pointer and the Zig function
//! pointers, and the C thunks dispatch through it.
//!
//! Registration goes through a small C++ shim, not
//! `lab_orchestrator_register_activity`. The orchestrator treats a non-null
//! `LabActivity.instance` as a C++ `Activity` subclass (it writes into it and
//! calls its virtuals), so a Zig context cannot be `instance`. The shim makes
//! its own `Activity` subclass the instance and forwards each callback to the
//! Zig table with the Zig context. It copies the table, so only the
//! Registration (context) and `state` must outlive the orchestrator: destroy
//! the Registration after the orchestrator is destroyed (`lab_app_destroy`). `state` stays owned by
//! the caller.

const std = @import("std");
const abi = @import("abi.zig");

pub const ViewInteraction = abi.ViewInteraction;

/// Value of `GetABIVersion` for activities (MeshulaLab's
/// `labraven_activity_abi_version`).
pub const ACTIVITY_ABI_VERSION: c_int = 1;

pub fn Activity(
    comptime T: type,
) type
{
    return struct {
        const Self = @This();

        /// Shown in menus and used to activate by name. Copied on register.
        name: [:0]const u8,
        state: *T,

        draw: ?*const fn (
            *T,
            *const ViewInteraction,
        ) void = null,
        update: ?*const fn (
            *T,
            f32,
        ) void = null,
        activate: ?*const fn (
            *T,
        ) void = null,
        deactivate: ?*const fn (
            *T,
        ) void = null,
        menu: ?*const fn (
            *T,
        ) void = null,
        toolbar: ?*const fn (
            *T,
        ) void = null,
        render: ?*const fn (
            *T,
            *const ViewInteraction,
        ) void = null,
        hover_bid: ?*const fn (
            *T,
            *const ViewInteraction,
        ) i32 = null,
        hovering: ?*const fn (
            *T,
            *const ViewInteraction,
        ) void = null,
        drag_bid: ?*const fn (
            *T,
            *const ViewInteraction,
        ) i32 = null,
        dragging: ?*const fn (
            *T,
            *const ViewInteraction,
        ) void = null,
        /// Copied on register.
        documentation: ?[:0]const u8 = null,

        /// The heap object behind `LabActivity.instance`.
        pub const Registration = struct {
            allocator: std.mem.Allocator,
            fns: Self,
            owned_name: [:0]u8,
            maybe_owned_documentation: ?[:0]u8,
            lab_activity: abi.Activity,
            /// The owner that created this Registration, if it is not the
            /// caller (plugin.zig keeps its per-activity handle here).
            maybe_owner: ?*anyopaque = null,

            /// The pointer to give `lab_orchestrator_register_activity`.
            pub fn lab(
                self: *Registration,
            ) *abi.Activity
            {
                return &self.lab_activity;
            }

            /// Registers with the orchestrator through the C++ shim
            /// (src/shim/zig_activity.cpp). The shim copies the callback
            /// table, so only `state` and this Registration (the callback
            /// context) must outlive the orchestrator.
            pub fn register_with(
                self: *Registration,
                orch: *abi.Orchestrator,
            ) bool
            {
                return abi.studiola_register_zig_activity(
                    orch,
                    &self.lab_activity,
                );
            }

            pub fn destroy(
                self: *Registration,
            ) void
            {
                const allocator = self.allocator;
                allocator.free(self.owned_name);
                if (self.maybe_owned_documentation)
                    |doc|
                {
                    allocator.free(doc);
                }
                allocator.destroy(self);
            }
        };

        /// Builds the C struct and its backing Registration.
        pub fn register(
            self: Self,
            allocator: std.mem.Allocator,
        ) !*Registration
        {
            const reg = try allocator.create(Registration);
            errdefer allocator.destroy(reg);
            const name = try allocator.dupeSentinel(u8, self.name, 0);
            errdefer allocator.free(name);
            const maybe_doc: ?[:0]u8 = if (self.documentation)
                |doc|
                try allocator.dupeSentinel(u8, doc, 0)
            else
                null;

            reg.* = .{
                .allocator = allocator,
                .fns = self,
                .owned_name = name,
                .maybe_owned_documentation = maybe_doc,
                .lab_activity = .{
                    .instance = reg,
                    .Activate = if (self.activate != null) Thunks.activate
                    else null,
                    .Deactivate = (
                        if (self.deactivate != null) Thunks.deactivate
                        else null
                    ),
                    .Update = if (self.update != null) Thunks.update else null,
                    .Render = if (self.render != null) Thunks.render else null,
                    .RunUI = if (self.draw != null) Thunks.draw else null,
                    .Menu = if (self.menu != null) Thunks.menu else null,
                    .ToolBar = if (self.toolbar != null) Thunks.toolbar
                    else null,
                    .ViewportHoverBid = (
                        if (self.hover_bid != null) Thunks.hover_bid else null
                    ),
                    .ViewportHovering = (
                        if (self.hovering != null) Thunks.hovering else null
                    ),
                    .ViewportDragBid = (
                        if (self.drag_bid != null) Thunks.drag_bid else null
                    ),
                    .ViewportDragging = (
                        if (self.dragging != null) Thunks.dragging else null
                    ),
                    // Always filled: with one shared imgui/implot dylib it is
                    // a no-op, and a plugin built against its own copy must
                    // still receive the context.
                    .SetImPlotContext = Thunks.set_implot_context,
                    .Documentation = (
                        if (maybe_doc != null) Thunks.documentation else null
                    ),
                    .GetABIVersion = Thunks.abi_version,
                    .GetProvenance = Thunks.provenance,
                    .name = name.ptr,
                    .active = false,
                    .uiVisible = true,
                },
            };
            return reg;
        }

        const Thunks = struct {
            fn from(
                instance: ?*anyopaque,
            ) *Registration
            {
                return @ptrCast(@alignCast(instance.?));
            }

            fn activate(
                instance: ?*anyopaque,
            ) callconv(.c) void
            {
                const r = from(instance);
                if (r.fns.activate)
                    |f|
                {
                    f(r.fns.state);
                }
            }

            fn deactivate(
                instance: ?*anyopaque,
            ) callconv(.c) void
            {
                const r = from(instance);
                if (r.fns.deactivate)
                    |f|
                {
                    f(r.fns.state);
                }
            }

            fn update(
                instance: ?*anyopaque,
                dt: f32,
            ) callconv(.c) void
            {
                const r = from(instance);
                r.fns.update.?(r.fns.state, dt);
            }

            fn render(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) void
            {
                const r = from(instance);
                r.fns.render.?(r.fns.state, vi);
            }

            fn draw(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) void
            {
                const r = from(instance);
                r.fns.draw.?(r.fns.state, vi);
            }

            fn menu(
                instance: ?*anyopaque,
            ) callconv(.c) void
            {
                const r = from(instance);
                r.fns.menu.?(r.fns.state);
            }

            fn toolbar(
                instance: ?*anyopaque,
            ) callconv(.c) void
            {
                const r = from(instance);
                r.fns.toolbar.?(r.fns.state);
            }

            fn hover_bid(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) c_int
            {
                const r = from(instance);
                return r.fns.hover_bid.?(r.fns.state, vi);
            }

            fn hovering(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) void
            {
                const r = from(instance);
                r.fns.hovering.?(r.fns.state, vi);
            }

            fn drag_bid(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) c_int
            {
                const r = from(instance);
                return r.fns.drag_bid.?(r.fns.state, vi);
            }

            fn dragging(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) void
            {
                const r = from(instance);
                r.fns.dragging.?(r.fns.state, vi);
            }

            fn set_implot_context(
                instance: ?*anyopaque,
                implot_context: ?*anyopaque,
            ) callconv(.c) void
            {
                _ = instance;
                _ = implot_context;
            }

            fn documentation(
                instance: ?*anyopaque,
            ) callconv(.c) ?[*:0]const u8
            {
                const r = from(instance);
                return (
                    if (r.maybe_owned_documentation)
                        |doc|
                        doc.ptr
                    else
                        null
                );
            }

            fn abi_version(
            ) callconv(.c) c_int
            {
                return ACTIVITY_ABI_VERSION;
            }

            fn provenance(
            ) callconv(.c) ?[*:0]const u8
            {
                return "studiola-zig";
            }
        };
    };
}

const Counter = struct {
    draws: u32 = 0,
    updates: u32 = 0,
    last_dt: f32 = 0,
    activated: bool = false,
    last_x: f32 = 0,

    fn draw(
        self: *Counter,
        vi: *const ViewInteraction,
    ) void
    {
        self.draws += 1;
        self.last_x = vi.x;
    }

    fn update(
        self: *Counter,
        dt: f32,
    ) void
    {
        self.updates += 1;
        self.last_dt = dt;
    }

    fn activate(
        self: *Counter,
    ) void
    {
        self.activated = true;
    }

    fn hover(
        self: *Counter,
        vi: *const ViewInteraction,
    ) i32
    {
        _ = self;
        return @intFromFloat(vi.x);
    }
};

test "Activity: only provided callbacks get thunks"
{
    var counter: Counter = .{};
    const reg = try (
        Activity(Counter){
            .name = "Counter",
            .state = &counter,
            .draw = Counter.draw,
        }
    ).register(std.testing.allocator);
    defer reg.destroy();

    const lab = reg.lab();
    try std.testing.expect(lab.RunUI != null);
    try std.testing.expect(lab.Update == null);
    try std.testing.expect(lab.Activate == null);
    try std.testing.expect(lab.Menu == null);
    try std.testing.expect(lab.ViewportHoverBid == null);
    try std.testing.expect(lab.Documentation == null);
    try std.testing.expect(lab.SetImPlotContext != null);
    try std.testing.expectEqual(ACTIVITY_ABI_VERSION, lab.GetABIVersion.?());
    try std.testing.expectEqualStrings("Counter", std.mem.span(lab.name.?));
}

test "Activity: thunks dispatch to the typed state without a window"
{
    var counter: Counter = .{};
    const reg = try (
        Activity(Counter){
            .name = "Counter",
            .state = &counter,
            .draw = Counter.draw,
            .update = Counter.update,
            .activate = Counter.activate,
            .hover_bid = Counter.hover,
            .documentation = "counts frames",
        }
    ).register(std.testing.allocator);
    defer reg.destroy();

    const lab = reg.lab();
    var vi = std.mem.zeroes(ViewInteraction);
    vi.x = 7;

    lab.Activate.?(lab.instance);
    lab.Update.?(lab.instance, 0.25);
    lab.RunUI.?(lab.instance, &vi);
    lab.RunUI.?(lab.instance, &vi);

    try std.testing.expect(counter.activated);
    try std.testing.expectEqual(@as(u32, 2), counter.draws);
    try std.testing.expectEqual(@as(u32, 1), counter.updates);
    try std.testing.expectEqual(@as(f32, 0.25), counter.last_dt);
    try std.testing.expectEqual(@as(f32, 7), counter.last_x);
    try std.testing.expectEqual(
        @as(c_int, 7),
        lab.ViewportHoverBid.?(lab.instance, &vi),
    );
    try std.testing.expectEqualStrings(
        "counts frames",
        std.mem.span(lab.Documentation.?(lab.instance).?),
    );
}

test "Activity: name and documentation are copied"
{
    var counter: Counter = .{};
    var name_buf = "Temp".*;
    const name: [:0]const u8 = name_buf[0..4:0];
    const reg = try (
        Activity(Counter){
            .name = name,
            .state = &counter,
        }
    ).register(std.testing.allocator);
    defer reg.destroy();

    name_buf[0] = 'X';
    try std.testing.expectEqualStrings("Temp", std.mem.span(reg.lab().name.?));
}

test "Activity: allocation failure leaks nothing"
{
    var counter: Counter = .{};
    var failing = std.testing.FailingAllocator.init(
        std.testing.allocator,
        .{ .fail_index = 1 },
    );
    try std.testing.expectError(
        error.OutOfMemory,
        (
            Activity(Counter){
                .name = "Counter",
                .state = &counter,
            }
        ).register(failing.allocator()),
    );
}
