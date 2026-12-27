//! Use `MeshulaLab` to drive a native host from Zig. This module is a Zig
//! wrapper over the underlying C/C++ MeshulaLab implementation. It exposes
//! the C callback tables and orchestration functions that connect a
//! workspace to its tools and shared services.
//!
//! ## How the pieces fit together
//!
//! - A `Studio` describes a workspace. Its `ActivityConfig` entries name
//!   the Activities to activate and set their initial UI visibility.
//! - An `Activity` is a plugin that implements a tool or view. A viewer
//!   can render a scene while an inspector edits the selected object.
//! - A `Provider` is a plugin that supplies a named service. Both tools
//!   can use the same Provider to access the scene.
//! - The `Orchestrator` manages registration and activation. In a manual
//!   host, call `orchestrator_service` once per frame with elapsed seconds
//!   to apply requests and update active Activities.
//!
//! ## Activate a Studio without a window
//!
//! Import the `MeshulaLab` module from the build dependency. This example
//! registers an empty workspace and checks that the first service call
//! applies the activation request. If you drive the window loop yourself,
//! call `orchestrator_run_activity_uis` inside an ImGui frame. LabApp's
//! `Gui` method already handles both calls.
//!
//! ```zig
//! //! Activate an empty Studio in a standalone host.
//!
//! const std = @import("std");
//! const lab = @import("MeshulaLab");
//!
//! /// Register a workspace and verify that service activates it.
//! pub fn main(
//! ) !void
//! {
//!     var studio: lab.Studio = .{ .name = "Review" };
//!     const orch = lab.orchestrator_create() orelse return error.NoHost;
//!     defer lab.orchestrator_destroy(orch);
//!
//!     lab.orchestrator_register_studio(orch, &studio);
//!     lab.orchestrator_activate_studio(orch, studio.name);
//!     lab.orchestrator_service(orch, 0.0);
//!
//!     const name = lab.orchestrator_current_studio_name(orch);
//!     if (
//!         name == null
//!         or !std.mem.eql(u8, std.mem.span(name), "Review")
//!     )
//!     {
//!         return error.StudioNotActive;
//!     }
//! }
//! ```
//!
//! ## Choosing an API
//!
//! This module uses `translate-c` on the native declarations in
//! `StudioCore.hpp` and `OrchestratorC.h`, and mirrors its public structs as
//! documented `extern struct`s so Autodoc and ZLS show every field. Compile
//! time checks keep the mirrors aligned with the C layout. Keep registered
//! tables, callback code and borrowed state alive through host destruction.
//! For `orchestrator_register_activity`, a non-null `instance` must
//! point to a native C++ Activity.
//!
//! This module exposes the `Provider` descriptor. Use Studiola-Zig for
//! typed Provider registration and lookup, and for Zig-owned Activity
//! state. Its `app_wrapper.main` handles the window and frame loop.

const meshula_lab_c_includes = @import("meshula_lab_c_includes");

/// Native preference declarations from PreferencesC.h.
pub const preferences = meshula_lab_c_includes;

// Documented Zig mirrors of the C ABI structs. They keep the native field
// names and layout; the compile-time checks below keep them aligned with the
// translate-c declarations from `StudioCore.hpp`.
/// Full view and managed viewport rectangle. In LabApp the full view uses
/// logical ImGui coordinates, and the managed viewport rectangle uses
/// framebuffer pixels. Other hosts supply their own geometry.
pub const ViewDimensions = extern struct {
    /// Full view width.
    w: f32 = 0,
    /// Full view height.
    h: f32 = 0,
    /// Managed viewport X position supplied by the host.
    wx: f32 = 0,
    /// Managed viewport Y position supplied by the host.
    wy: f32 = 0,
    /// Managed viewport width supplied by the host.
    ww: f32 = 0,
    /// Managed viewport height supplied by the host.
    wh: f32 = 0,
};
/// Borrowed view, pointer and frame-time record passed to activity callbacks.
/// Pointer and drag fields are meaningful during input dispatch. The render
/// and UI passes may run before the host updates it.
pub const ViewInteraction = extern struct {
    /// Current view dimensions.
    view: ViewDimensions = .{},
    /// Pointer X relative to the viewport; framebuffer pixels in LabApp.
    x: f32 = 0,
    /// Pointer Y relative to the viewport; framebuffer pixels in LabApp.
    y: f32 = 0,
    /// Elapsed frame time in seconds.
    dt: f32 = 0,
    /// True at the start of a drag.
    start: bool = false,
    /// True at the end of a drag.
    end: bool = false,
};
/// Native C-compatible Activity callback table with lifecycle, rendering, UI
/// and interaction callbacks. Optional callbacks are null. For Zig-owned
/// state, use the Studiola-Zig Activity shim instead of a foreign context.
/// Keep registered tables, strings and callback code alive through host
/// destruction.
pub const Activity = extern struct {
    /// Callback context passed as the first argument to callbacks that take
    /// one. For native registration a non-null value must point to a native
    /// C++ Activity; foreign contexts need an adapter such as Studiola-Zig's
    /// Activity shim.
    instance: ?*anyopaque = null,

    // Lifecycle callbacks
    /// Called when activation is applied, after the host marks the Activity
    /// active.
    Activate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    /// Called when deactivation is applied, after the host clears the active
    /// flag.
    Deactivate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    /// Per-service update for an active Activity; `dt` is elapsed seconds.
    Update: ?*const fn (
        ?*anyopaque,
        dt: f32,
    ) callconv(.c) void = null,

    // Rendering callbacks
    /// Viewport rendering pass for an active Activity. `vi` is borrowed for
    /// the call.
    Render: ?*const fn (
        ?*anyopaque,
        [*c]const ViewInteraction,
    ) callconv(.c) void = null,
    /// Optional layout hook called immediately before `RunUI`.
    PreRunUI: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    /// Active UI pass. `vi` is borrowed for the call; callbacks using ImGui
    /// own their window scopes.
    RunUI: ?*const fn (
        ?*anyopaque,
        [*c]const ViewInteraction,
    ) callconv(.c) void = null,

    // UI callbacks
    /// Main-menu contribution for an active Activity.
    Menu: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    /// Optional toolbar contribution for hosts that dispatch a toolbar pass.
    ToolBar: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,

    // Viewport interaction callbacks
    /// Hover priority for viewport dispatch. The greatest nonnegative bid
    /// wins; return -1 to decline.
    ViewportHoverBid: ?*const fn (
        ?*anyopaque,
        [*c]const ViewInteraction,
    ) callconv(.c) c_int = null,
    /// Hover callback invoked for the winning Activity while hovering.
    ViewportHovering: ?*const fn (
        ?*anyopaque,
        [*c]const ViewInteraction,
    ) callconv(.c) void = null,
    /// Drag priority for viewport dispatch. The greatest nonnegative bid
    /// wins; return -1 to decline.
    ViewportDragBid: ?*const fn (
        ?*anyopaque,
        [*c]const ViewInteraction,
    ) callconv(.c) c_int = null,
    /// Drag callback invoked for the winning Activity while dragging.
    ViewportDragging: ?*const fn (
        ?*anyopaque,
        [*c]const ViewInteraction,
    ) callconv(.c) void = null,

    // Context sharing for plugins
    /// Sets the host ImPlot context shared with this Activity.
    SetImPlotContext: ?*const fn (
        ?*anyopaque,
        implot_context: ?*anyopaque,
    ) callconv(.c) void = null,

    // Documentation
    /// Optional callback returning borrowed NUL-terminated descriptive text,
    /// or null when unavailable.
    Documentation: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) [*c]const u8 = null,

    // Plugin metadata
    /// Returns the Activity ABI version implemented by this table.
    GetABIVersion: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Optional callback returning a borrowed NUL-terminated origin or build
    /// description, or null when unavailable.
    GetProvenance: ?*const fn (
    ) callconv(.c) [*c]const u8 = null,

    /// Borrowed NUL-terminated Activity name. Required for registration and
    /// must remain valid through host destruction.
    name: [*c]const u8 = null,
    /// Host-managed activation flag. Set on activation and cleared on
    /// deactivation.
    active: bool = false,
    /// Host-managed UI visibility flag, independent of activation state.
    uiVisible: bool = false,
    /// Layout window mode flags: 0 controls its own window, bit 0 position
    /// and size managed by the layout, bit 1 floating overlay initially
    /// placed by the layout. The layout system writes this before `RunUI`.
    windowMode: u32 = 0,
    /// Optional borrowed NUL-terminated explicit window name; null when
    /// unspecified.
    windowName: [*c]const u8 = null,
    /// Layout-provided window X position when the layout manages it.
    x: f32 = 0,
    /// Layout-provided window Y position when the layout manages it.
    y: f32 = 0,
    /// Layout-provided window width when the layout manages it.
    w: f32 = 0,
    /// Layout-provided window height when the layout manages it.
    h: f32 = 0,
};
/// C-compatible named service descriptor. For foreign registration the host
/// copies the table and name and borrows the instance and callback code.
pub const Provider = extern struct {
    /// Borrowed service state passed to `Documentation` for foreign C
    /// registration. The caller keeps it alive through host destruction.
    instance: ?*anyopaque = null,
    /// Optional callback returning borrowed NUL-terminated descriptive text.
    Documentation: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) [*c]const u8 = null,
    /// Returns the Provider ABI version implemented by this table.
    GetABIVersion: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Optional callback returning a borrowed NUL-terminated origin or build
    /// description.
    GetProvenance: ?*const fn (
    ) callconv(.c) [*c]const u8 = null,
    /// Borrowed NUL-terminated Provider name, copied by foreign registration.
    name: [*c]const u8 = null,
};
/// One Activity entry in a Studio configuration: a named Activity and its
/// initial UI visibility and optional layout fields.
pub const ActivityConfig = extern struct {
    /// Borrowed NUL-terminated name of the Activity to activate.
    name: [*c]const u8 = null,
    /// Whether the Activity UI visibility flag is set on Studio activation.
    uiInitiallyVisible: bool = false,
    /// Optional borrowed LabLayout panel id used to host the Activity; null
    /// leaves placement to the host.
    panelId: [*c]const u8 = null,
    /// Optional borrowed ImGui window name; null defaults to `name`.
    windowName: [*c]const u8 = null,
};
/// C-compatible workspace configuration and lifecycle callback table.
/// The C adapter borrows the registered table through host destruction and
/// copies it when creating the Studio. Configuration and layout callbacks
/// receive `instance`; for a non-null foreign context supply both lifecycle
/// callbacks (no-ops are valid) to avoid the native C++ virtual fallback.
pub const Studio = extern struct {
    /// Context forwarded to Studio callbacks. Non-null foreign contexts
    /// require both `Activate` and `Deactivate`.
    instance: ?*anyopaque = null,

    // Lifecycle callbacks
    /// Called on Studio activation. Required for a foreign non-null context.
    Activate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    /// Called on Studio deactivation. Required for a foreign non-null
    /// context.
    Deactivate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,

    /// Returns the number of configuration entries currently supplied.
    GetActivityCount: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) c_int = null,
    /// Returns a borrowed configuration entry at a zero-based index, or null
    /// for an invalid index. Keep entries and strings valid while the host
    /// copies them.
    GetActivityConfig: ?*const fn (
        ?*anyopaque,
        c_int,
    ) callconv(.c) [*c]const ActivityConfig = null,
    /// Whether activation deactivates Activities not listed in the
    /// configuration. Defaults to true in the C adapter when null.
    MustDeactivateUnrelatedActivities: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) bool = null,

    /// Optional callback returning borrowed NUL-terminated descriptive text.
    Documentation: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) [*c]const u8 = null,

    // Layout
    /// Optional callback returning a borrowed LabLayout specification string,
    /// or null when the host should use its default layout.
    GetLayoutSpec: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) [*c]const u8 = null,

    // Plugin metadata
    /// Returns the Studio ABI version implemented by this table.
    GetABIVersion: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Optional callback returning a borrowed NUL-terminated origin or build
    /// description.
    GetProvenance: ?*const fn (
    ) callconv(.c) [*c]const u8 = null,

    /// Borrowed NUL-terminated Studio name. Required for registration and
    /// copied by the C adapter on creation.
    name: [*c]const u8 = null,
    /// Host-managed active flag.
    active: bool = false,
};
/// C-compatible discovery and factory table returned by a plugin. The loader
/// borrows the descriptor, strings and callback code while the library is
/// loaded. Supply `GetABIVersion` and all three `Get*Count` callbacks (zero
/// for an unused category), and name/create/destroy callbacks for each
/// nonempty category. Release created instances with the matching destroy
/// callback before unloading. A non-null plugin instance is interpreted by
/// the native host as the corresponding C++ interface.
pub const PluginDescriptor = extern struct {
    /// Required framework ABI version callback used by the loader for
    /// compatibility.
    GetABIVersion: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Optional callback returning a borrowed NUL-terminated origin or build
    /// description.
    GetProvenance: ?*const fn (
    ) callconv(.c) [*c]const u8 = null,
    /// Returns the borrowed NUL-terminated plugin name.
    GetPluginName: ?*const fn (
    ) callconv(.c) [*c]const u8 = null,
    /// Returns the borrowed NUL-terminated plugin version string.
    GetPluginVersion: ?*const fn (
    ) callconv(.c) [*c]const u8 = null,

    // Activity discovery
    /// Required count of Activity types; return 0 when this category is
    /// empty.
    GetActivityCount: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Borrowed Activity name at a zero-based index, or null if invalid.
    GetActivityName: ?*const fn (
        index: c_int,
    ) callconv(.c) [*c]const u8 = null,
    /// Create an Activity by exact name, or return null on failure. Release
    /// it with `DestroyActivity`.
    CreateActivity: ?*const fn (
        name: [*c]const u8,
    ) callconv(.c) [*c]Activity = null,
    /// Destroy an Activity created by this descriptor.
    DestroyActivity: ?*const fn (
        activity: [*c]Activity,
    ) callconv(.c) void = null,

    // Provider discovery
    /// Required count of Provider types; return 0 when this category is
    /// empty.
    GetProviderCount: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Borrowed Provider name at a zero-based index, or null if invalid.
    GetProviderName: ?*const fn (
        index: c_int,
    ) callconv(.c) [*c]const u8 = null,
    /// Create a Provider by exact name, or return null on failure. Release
    /// it with `DestroyProvider`.
    CreateProvider: ?*const fn (
        name: [*c]const u8,
    ) callconv(.c) [*c]Provider = null,
    /// Destroy a Provider created by this descriptor.
    DestroyProvider: ?*const fn (
        provider: [*c]Provider,
    ) callconv(.c) void = null,

    // Studio discovery
    /// Required count of Studio types; return 0 when this category is empty.
    GetStudioCount: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Borrowed Studio name at a zero-based index, or null if invalid.
    GetStudioName: ?*const fn (
        index: c_int,
    ) callconv(.c) [*c]const u8 = null,
    /// Create a Studio by exact name, or return null on failure. Release it
    /// with `DestroyStudio`.
    CreateStudio: ?*const fn (
        name: [*c]const u8,
    ) callconv(.c) [*c]Studio = null,
    /// Destroy a Studio created by this descriptor.
    DestroyStudio: ?*const fn (
        studio: [*c]Studio,
    ) callconv(.c) void = null,
};

comptime {
    const check = struct {
        const std = @import("std");

        /// Structural type compatibility between the documented mirrors and
        /// the translate-c declarations.
        fn sameAbiType(
            comptime A: type,
            comptime B: type,
        ) bool
        {
            return switch (@typeInfo(A)) {
                .optional => |opt| sameAbiType(opt.child, B),
                else =>
                    switch (@typeInfo(B)) {
                        .optional => |opt| sameAbiType(A, opt.child),
                        else => sameAbiTypeUnwrapped(A, B),
                    },
            };
        }

        fn sameAbiTypeUnwrapped(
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
                                pa.size == pb.size
                                and pa.attrs.@"const" == pb.attrs.@"const"
                                and sameAbiType(pa.child, pb.child)
                            ),
                        else => return false,
                    },
                .@"opaque" => return @typeInfo(B) == .@"opaque",
                .@"struct" =>
                    return (
                        @typeInfo(B) == .@"struct"
                        and @sizeOf(A) == @sizeOf(B)
                        and @alignOf(A) == @alignOf(B)
                    ),
                .@"fn" => |fa|
                    switch (@typeInfo(B)) {
                        .@"fn" => |fb| {
                            if (fa.param_types.len != fb.param_types.len)
                            {
                                return false;
                            }
                            if (
                                !sameAbiType(
                                    fa.return_type.?,
                                    fb.return_type.?,
                                )
                            )
                            {
                                return false;
                            }
                            inline for (fa.param_types, fb.param_types)
                                |pa, pb|
                            {
                                if (!sameAbiType(pa.?, pb.?))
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

        fn expectAbiLayout(
            comptime ZigType: type,
            comptime CType: type,
        ) void
        {
            const zig_info = @typeInfo(ZigType).@"struct";
            const c_info = @typeInfo(CType).@"struct";
            if (@sizeOf(ZigType) != @sizeOf(CType))
            {
                @compileError("ABI size differs: " ++ @typeName(ZigType));
            }
            if (@alignOf(ZigType) != @alignOf(CType))
            {
                @compileError("ABI alignment differs: " ++ @typeName(ZigType));
            }
            if (zig_info.field_names.len != c_info.field_names.len)
            {
                @compileError(
                    "ABI field count differs: " ++ @typeName(ZigType),
                );
            }
            inline for (zig_info.field_names, c_info.field_names)
                |zig_name, c_name|
            {
                if (!std.mem.eql(u8, zig_name, c_name))
                {
                    @compileError(
                        "ABI field name differs: "
                        ++ @typeName(ZigType)
                        ++ "."
                        ++ zig_name,
                    );
                }
                if (@offsetOf(ZigType, zig_name) != @offsetOf(CType, c_name))
                {
                    @compileError(
                        "ABI field offset differs: "
                        ++ @typeName(ZigType)
                        ++ "."
                        ++ zig_name,
                    );
                }
                if (
                    !sameAbiType(
                        @FieldType(ZigType, zig_name),
                        @FieldType(CType, c_name),
                    )
                )
                {
                    @compileError(
                        "ABI field type differs: "
                        ++ @typeName(ZigType)
                        ++ "."
                        ++ zig_name,
                    );
                }
            }
        }
    };
    check.expectAbiLayout(
        ViewDimensions,
        meshula_lab_c_includes.LabViewDimensions,
    );
    check.expectAbiLayout(
        ViewInteraction,
        meshula_lab_c_includes.LabViewInteraction,
    );
    check.expectAbiLayout(Activity, meshula_lab_c_includes.LabActivity);
    check.expectAbiLayout(Provider, meshula_lab_c_includes.LabProvider);
    check.expectAbiLayout(
        ActivityConfig,
        meshula_lab_c_includes.LabActivityConfig,
    );
    check.expectAbiLayout(Studio, meshula_lab_c_includes.LabStudio);
    check.expectAbiLayout(
        PluginDescriptor,
        meshula_lab_c_includes.LabPluginDescriptor,
    );
}

// Orchestrator opaque handle
/// Opaque native orchestrator handle. Use the C lifecycle functions and keep
/// callbacks alive through teardown.
pub const Orchestrator = meshula_lab_c_includes.LabOrchestrator;

// Orchestrator C API functions
/// Create a standalone orchestrator. The caller owns the returned handle and
/// destroys it with orchestrator_destroy.
pub const orchestrator_create = (
    meshula_lab_c_includes.lab_orchestrator_create
);
/// Release a standalone orchestrator. Keep registered table pointers and
/// state valid until this returns. LabApp-owned handles are released with
/// lab_app_destroy.
pub const orchestrator_destroy = (
    meshula_lab_c_includes.lab_orchestrator_destroy
);
/// Register a native Activity factory. Keep the original C table alive
/// through host destruction. A non-null instance must point to a C++
/// Activity. Use Studiola-Zig for Zig-owned callback state.
pub fn orchestrator_register_activity(
    orch: ?*Orchestrator,
    activity: [*c]Activity,
) void
{
    meshula_lab_c_includes.lab_orchestrator_register_activity(
        orch,
        @ptrCast(activity),
    );
}
/// Register a Studio table, borrowed until host destruction. For a foreign
/// non-null context supply both lifecycle callbacks to avoid the native
/// virtual fallback.
pub fn orchestrator_register_studio(
    orch: ?*Orchestrator,
    studio: [*c]Studio,
) void
{
    meshula_lab_c_includes.lab_orchestrator_register_studio(
        orch,
        @ptrCast(studio),
    );
}
/// Request activation of a known Studio by name. Lookup may create the
/// instance immediately. Service applies the activation.
pub const orchestrator_activate_studio = (
    meshula_lab_c_includes.lab_orchestrator_activate_studio
);
/// Request activation and visible UI for a named activity. Lookup may create
/// it immediately. Service applies the activation.
pub const orchestrator_activate_activity = (
    meshula_lab_c_includes.lab_orchestrator_activate_activity
);
/// Request deactivation of a named activity. Service applies the request
/// while the host retains the cached instance.
pub const orchestrator_deactivate_activity = (
    meshula_lab_c_includes.lab_orchestrator_deactivate_activity
);
/// Process pending transactions, commands and activation requests, then
/// dispatch active updates. Pass elapsed seconds on the owning thread.
pub const orchestrator_service = (
    meshula_lab_c_includes.lab_orchestrator_service
);
/// Dispatch active activity UI callbacks with a borrowed interaction record.
/// Hosts drawing through ImGui call this within an active frame.
pub fn orchestrator_run_activity_uis(
    orch: ?*Orchestrator,
    vi: [*c]const ViewInteraction,
) void
{
    meshula_lab_c_includes.lab_orchestrator_run_activity_uis(
        orch,
        @ptrCast(vi),
    );
}
/// Dispatch active main-menu callbacks inside the host menu scope.
pub const orchestrator_run_main_menu = (
    meshula_lab_c_includes.lab_orchestrator_run_main_menu
);
/// Borrow the current Studio name or null when none is active. Copy before
/// retaining beyond host mutations.
pub const orchestrator_current_studio_name = (
    meshula_lab_c_includes.lab_orchestrator_current_studio_name
);
/// Count registered activity names, including inactive and uncreated
/// instances.
pub const orchestrator_get_activity_count = (
    meshula_lab_c_includes.lab_orchestrator_get_activity_count
);
/// Borrow a registered activity name by zero-based index or null if invalid.
/// Copy before further registrations or enumeration changes.
pub const orchestrator_get_activity_name = (
    meshula_lab_c_includes.lab_orchestrator_get_activity_name
);
/// Return the named activity active flag, or false for an unknown name.
/// Lookup may create and cache an inactive instance.
pub const orchestrator_is_activity_active = (
    meshula_lab_c_includes.lab_orchestrator_is_activity_active
);
/// Return the named activity UI visibility flag, or false for an unknown
/// name. Visibility is separate from activation. Lookup may create an
/// instance.
pub const orchestrator_is_activity_ui_visible = (
    meshula_lab_c_includes.lab_orchestrator_is_activity_ui_visible
);
/// Count registered Studio names, including uncreated instances.
pub const orchestrator_get_studio_count = (
    meshula_lab_c_includes.lab_orchestrator_get_studio_count
);
/// Borrow a registered Studio name by zero-based index or null if invalid.
/// Copy before further registrations or enumeration changes.
pub const orchestrator_get_studio_name = (
    meshula_lab_c_includes.lab_orchestrator_get_studio_name
);

/// Type of the `LabGetPluginDescriptor` export. The descriptor is borrowed
/// and must remain valid while the plugin is loaded and used.
pub const GetPluginDescriptor = *const fn (
) callconv(.c) ?*const PluginDescriptor;
