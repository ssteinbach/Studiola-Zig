//! An Activity is a plugin that adds a tool or view to a Studiola.
//! For example, a Studiola can pair a viewer that displays a scene
//! with an inspector that edits the selected object. Both Activities
//! can access the same scene through a shared Provider.
//!
//! See `Activity` for the callback lifecycle, registration example and
//! ownership rules.

const std = @import("std");
const abi = @import("abi.zig");

/// Borrowed view and input state passed to Activity callbacks.
pub const ViewInteraction = abi.ViewInteraction;

/// Value of `GetABIVersion` for activities (MeshulaLab's
/// `LABRAVEN_ACTIVITY_ABI_VERSION`).
pub const ACTIVITY_ABI_VERSION: c_int = 1;

/// Describe a tool or view with a name, app-owned state of type `T` and
/// optional Zig callbacks. For example, a viewer and an inspector can
/// share a scene through a Provider.
///
/// ## In a windowed app
///
/// Pass the Activity to `app_wrapper.main` to register it and request
/// activation. Keep its state at a stable address until the call returns.
/// The host invokes callbacks on the UI thread.
///
/// A viewer might update its camera in `maybe_update`, render the scene
/// in `maybe_render` and draw ImGui controls in `maybe_draw`. Each
/// callback receives the same state pointer.
///
/// Registration makes an Activity available by name. The orchestrator
/// applies activation requests during service and updates active
/// Activities. The host dispatches UI separately. Deactivation leaves
/// the state available for reactivation.
///
/// ## In a custom host
///
/// Given an allocator and a `viewer` with a draw callback, register the
/// Activity and request activation by name.
///
/// ```zig
/// const studiola = @import("studiola");
/// const act = studiola.Activity(Viewer){
///     .name = "Viewer",
///     .state = &viewer,
///     .maybe_draw = Viewer.draw,
/// };
/// const reg = try act.register(allocator);
/// defer reg.destroy();
/// const orch = (
///     studiola.abi.lab_orchestrator_create()
///     orelse return error.NoHost
/// );
/// defer studiola.abi.lab_orchestrator_destroy(orch);
///
/// if (!reg.register_with(orch))
/// {
///     return error.RegistrationFailed;
/// }
/// studiola.abi.lab_orchestrator_activate_activity(
///     orch,
///     reg.owned_name.ptr,
/// );
/// // Each frame, call lab_orchestrator_service, then run the UI pass
/// // inside an ImGui frame with lab_orchestrator_run_activity_uis.
/// // The defers destroy the orchestrator before the registration.
/// ```
///
/// Keep the registration and state at stable addresses through host
/// teardown. Destroy the registration afterward, while its allocator
/// is still alive. The caller owns the state.
pub fn Activity(
    comptime T: type,
) type
{
    return struct {
        const Self = @This();

        /// Shown in menus and used to activate by name. Copied on register.
        name: [:0]const u8,
        /// Caller-owned state at a stable address through host teardown.
        state: *T,

        /// Build the activity UI when the host dispatches active activity
        /// UIs.
        /// The callback borrows view state only until it returns. Own the
        /// ImGui window scopes used by this activity and honor UI visibility
        /// if needed.
        maybe_draw: ?*const fn (
            *T,
            *const ViewInteraction,
        ) void = null,
        /// Update an active activity during service, with elapsed seconds.
        maybe_update: ?*const fn (
            *T,
            f32,
        ) void = null,
        /// Called when activation is applied, including subsequent activation
        /// requests. The state is already allocated by its owner.
        maybe_activate: ?*const fn (
            *T,
        ) void = null,
        /// Called when deactivation is applied. The state remains available
        /// to later activations. Release final resources during owner
        /// cleanup.
        maybe_deactivate: ?*const fn (
            *T,
        ) void = null,
        /// Contribute items in the host main menu for an active activity.
        maybe_menu: ?*const fn (
            *T,
        ) void = null,
        /// Optional toolbar contribution for a host that dispatches it.
        /// The standard LabApp loop currently has no automatic toolbar pass.
        maybe_toolbar: ?*const fn (
            *T,
        ) void = null,
        /// Draw to the host viewport during the rendering pass beneath UI.
        /// Borrow the view details for the duration of the callback.
        maybe_render: ?*const fn (
            *T,
            *const ViewInteraction,
        ) void = null,
        /// Bid for a viewport hover dispatch. Return -1 to decline, or a
        /// nonnegative priority. The greatest bid wins.
        maybe_hover_bid: ?*const fn (
            *T,
            *const ViewInteraction,
        ) i32 = null,
        /// Handle a viewport hover when this activity wins the hover bid.
        maybe_hovering: ?*const fn (
            *T,
            *const ViewInteraction,
        ) void = null,
        /// Bid for a viewport drag dispatch. Return -1 to decline. The host
        /// selects the greatest nonnegative bid for that dispatch.
        maybe_drag_bid: ?*const fn (
            *T,
            *const ViewInteraction,
        ) i32 = null,
        /// Handle a viewport drag when this activity wins the drag bid.
        /// Use `start` and `end` from the borrowed interaction state.
        maybe_dragging: ?*const fn (
            *T,
            *const ViewInteraction,
        ) void = null,
        /// Optional descriptive text exposed via the C Documentation
        /// callback.
        /// Copied on registration.
        maybe_documentation: ?[:0]const u8 = null,

        /// The C++ shim wraps the Zig callback table in a native Activity.
        /// Use `register_with` because raw registration expects a C++
        /// Activity when the instance pointer is non-null.
        ///
        /// Heap-allocated Zig callback context and owned metadata. The C++
        /// shim wraps this table and borrows the registration until teardown.
        /// Keep it and the original state alive at their current addresses.
        /// Treat bookkeeping fields as internal storage.
        pub const Registration = struct {
            /// Allocator that owns this registration and copied metadata.
            allocator: std.mem.Allocator,
            /// Copied callback configuration with a borrowed state pointer.
            fns: Self,
            /// Registration-owned NUL-terminated activity name.
            owned_name: [:0]u8,
            /// Registration-owned optional documentation text.
            maybe_owned_documentation: ?[:0]u8,
            /// C callback table whose instance points at this registration.
            lab_activity: abi.Activity,
            /// The owner that created this Registration, if it is not the
            /// caller (plugin.zig keeps its per-activity handle here).
            maybe_owner: ?*anyopaque = null,

            /// Borrow the Zig callback table. Use `register_with` for a host
            /// or the plugin construction shim to wrap it as a C++ Activity.
            /// The raw `lab_orchestrator_register_activity` function expects
            /// a native C++ instance when `instance` is non-null.
            pub fn lab(
                self: *Registration,
            ) *abi.Activity
            {
                return &self.lab_activity;
            }

            /// Register with the orchestrator through the C++ shim. Returns
            /// true when the factory is registered. The host normally creates
            /// and caches the native Activity on first lookup. Use unique
            /// names to avoid replacing an existing factory. The registration
            /// and state must outlive all host callbacks.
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

            /// Free the registration and copied metadata. Call only before
            /// registration or after its host and callback users are gone.
            /// The original app-owned state is not freed.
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

        /// Allocate a registration and its backing C table. This prepares
        /// callbacks and copies the name and documentation but does not
        /// publish a factory or activate the activity. The caller owns the
        /// returned registration and separately owns the state.
        pub fn register(
            self: Self,
            allocator: std.mem.Allocator,
        ) !*Registration
        {
            const reg = try allocator.create(Registration);
            errdefer allocator.destroy(reg);
            const name = try allocator.dupeSentinel(u8, self.name, 0);
            errdefer allocator.free(name);
            const maybe_doc: ?[:0]u8 = if (self.maybe_documentation)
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
                    .maybe_instance = reg,
                    .maybe_activate = if (self.maybe_activate != null) (
                        Thunks.activate
                    )
                    else null,
                    .maybe_deactivate = (
                        if (self.maybe_deactivate != null) Thunks.deactivate
                        else null
                    ),
                    .maybe_update = if (self.maybe_update != null) (
                        Thunks.update
                    )
                    else null,
                    .maybe_render = if (self.maybe_render != null) (
                        Thunks.render
                    )
                    else null,
                    .maybe_run_ui = if (self.maybe_draw != null) Thunks.draw
                    else null,
                    .maybe_menu = if (self.maybe_menu != null) Thunks.menu
                    else null,
                    .maybe_toolbar = if (self.maybe_toolbar != null) (
                        Thunks.toolbar
                    )
                    else null,
                    .maybe_viewport_hover_bid = (
                        if (self.maybe_hover_bid != null) Thunks.hover_bid
                        else null
                    ),
                    .maybe_viewport_hovering = (
                        if (self.maybe_hovering != null) Thunks.hovering
                        else null
                    ),
                    .maybe_viewport_drag_bid = (
                        if (self.maybe_drag_bid != null) Thunks.drag_bid
                        else null
                    ),
                    .maybe_viewport_dragging = (
                        if (self.maybe_dragging != null) Thunks.dragging
                        else null
                    ),
                    // Always filled: with one shared imgui/implot dylib it is
                    // a no-op, and a plugin built against its own copy must
                    // still receive the context.
                    .maybe_set_implot_context = Thunks.set_implot_context,
                    .maybe_documentation = (
                        if (maybe_doc != null) Thunks.documentation else null
                    ),
                    .maybe_get_abi_version = Thunks.abi_version,
                    .maybe_get_provenance = Thunks.provenance,
                    .maybe_name = name.ptr,
                    .active = false,
                    .ui_visible = true,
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
                const registration = from(instance);
                if (registration.fns.maybe_activate)
                    |f|
                {
                    f(registration.fns.state);
                }
            }

            fn deactivate(
                instance: ?*anyopaque,
            ) callconv(.c) void
            {
                const registration = from(instance);
                if (registration.fns.maybe_deactivate)
                    |f|
                {
                    f(registration.fns.state);
                }
            }

            fn update(
                instance: ?*anyopaque,
                dt: f32,
            ) callconv(.c) void
            {
                const registration = from(instance);
                registration.fns.maybe_update.?(registration.fns.state, dt);
            }

            fn render(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) void
            {
                const registration = from(instance);
                registration.fns.maybe_render.?(registration.fns.state, vi);
            }

            fn draw(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) void
            {
                const registration = from(instance);
                registration.fns.maybe_draw.?(registration.fns.state, vi);
            }

            fn menu(
                instance: ?*anyopaque,
            ) callconv(.c) void
            {
                const registration = from(instance);
                registration.fns.maybe_menu.?(registration.fns.state);
            }

            fn toolbar(
                instance: ?*anyopaque,
            ) callconv(.c) void
            {
                const registration = from(instance);
                registration.fns.maybe_toolbar.?(registration.fns.state);
            }

            fn hover_bid(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) c_int
            {
                const registration = from(instance);
                return registration.fns.maybe_hover_bid.?(
                    registration.fns.state,
                    vi,
                );
            }

            fn hovering(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) void
            {
                const registration = from(instance);
                registration.fns.maybe_hovering.?(registration.fns.state, vi);
            }

            fn drag_bid(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) c_int
            {
                const registration = from(instance);
                return registration.fns.maybe_drag_bid.?(
                    registration.fns.state,
                    vi,
                );
            }

            fn dragging(
                instance: ?*anyopaque,
                vi: *const abi.ViewInteraction,
            ) callconv(.c) void
            {
                const registration = from(instance);
                registration.fns.maybe_dragging.?(registration.fns.state, vi);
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
                const registration = from(instance);
                return (
                    if (registration.maybe_owned_documentation)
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
        self.last_x = vi.pointer_x;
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
        return @intFromFloat(vi.pointer_x);
    }
};

test "Activity: only provided callbacks get thunks"
{
    var counter: Counter = .{};
    const reg = try (
        Activity(Counter){
            .name = "Counter",
            .state = &counter,
            .maybe_draw = Counter.draw,
        }
    ).register(std.testing.allocator);
    defer reg.destroy();

    const lab = reg.lab();
    try std.testing.expect(lab.maybe_run_ui != null);
    try std.testing.expect(lab.maybe_update == null);
    try std.testing.expect(lab.maybe_activate == null);
    try std.testing.expect(lab.maybe_menu == null);
    try std.testing.expect(lab.maybe_viewport_hover_bid == null);
    try std.testing.expect(lab.maybe_documentation == null);
    try std.testing.expect(lab.maybe_set_implot_context != null);
    try std.testing.expectEqual(
        ACTIVITY_ABI_VERSION,
        lab.maybe_get_abi_version.?(),
    );
    try std.testing.expectEqualStrings(
        "Counter",
        std.mem.span(lab.maybe_name.?),
    );
}

test "Activity: thunks dispatch to the typed state without a window"
{
    var counter: Counter = .{};
    const reg = try (
        Activity(Counter){
            .name = "Counter",
            .state = &counter,
            .maybe_draw = Counter.draw,
            .maybe_update = Counter.update,
            .maybe_activate = Counter.activate,
            .maybe_hover_bid = Counter.hover,
            .maybe_documentation = "counts frames",
        }
    ).register(std.testing.allocator);
    defer reg.destroy();

    const lab = reg.lab();
    var vi = std.mem.zeroes(ViewInteraction);
    vi.pointer_x = 7;

    lab.maybe_activate.?(lab.maybe_instance);
    lab.maybe_update.?(lab.maybe_instance, 0.25);
    lab.maybe_run_ui.?(lab.maybe_instance, &vi);
    lab.maybe_run_ui.?(lab.maybe_instance, &vi);

    try std.testing.expect(counter.activated);
    try std.testing.expectEqual(@as(u32, 2), counter.draws);
    try std.testing.expectEqual(@as(u32, 1), counter.updates);
    try std.testing.expectEqual(@as(f32, 0.25), counter.last_dt);
    try std.testing.expectEqual(@as(f32, 7), counter.last_x);
    try std.testing.expectEqual(
        @as(c_int, 7),
        lab.maybe_viewport_hover_bid.?(lab.maybe_instance, &vi),
    );
    try std.testing.expectEqualStrings(
        "counts frames",
        std.mem.span(lab.maybe_documentation.?(lab.maybe_instance).?),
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
    try std.testing.expectEqualStrings(
        "Temp",
        std.mem.span(reg.lab().maybe_name.?),
    );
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
