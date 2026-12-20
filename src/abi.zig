//! Zig mirrors of MeshulaLab's C ABI (`Core/StudioCore.hpp`) and the
//! orchestrator C API (`Core/OrchestratorC.h`).
//!
//! Every struct is an `extern struct`, so its layout is the C layout. The
//! conformance test in `test/abi_conformance.zig` compares sizes, alignments,
//! field names, offsets and field/parameter types (structurally) with the real
//! headers through translate-c. Callbacks are checked by return and parameter
//! types. Calling convention is not compared; the mirrors spell out
//! `callconv(.c)` themselves.

const std = @import("std");

pub const ViewDimensions = extern struct {
    w: f32,
    h: f32,
    wx: f32,
    wy: f32,
    ww: f32,
    wh: f32,
};

pub const ViewInteraction = extern struct {
    view: ViewDimensions,
    x: f32,
    y: f32,
    dt: f32,
    start: bool,
    end: bool,
};

pub const WINDOW_MODE_FREE: u32 = 0;
pub const WINDOW_MODE_DOCKED: u32 = 1 << 0;
pub const WINDOW_MODE_FLOATING: u32 = 1 << 1;

pub const Activity = extern struct {
    instance: ?*anyopaque = null,

    // Lifecycle
    Activate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    Deactivate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    Update: ?*const fn (
        ?*anyopaque,
        f32,
    ) callconv(.c) void = null,

    // Rendering
    Render: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) void = null,
    PreRunUI: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    RunUI: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) void = null,

    // UI
    Menu: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    ToolBar: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,

    // Viewport interaction
    ViewportHoverBid: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) c_int = null,
    ViewportHovering: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) void = null,
    ViewportDragBid: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) c_int = null,
    ViewportDragging: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) void = null,

    // Context sharing for plugins
    SetImPlotContext: ?*const fn (
        ?*anyopaque,
        ?*anyopaque,
    ) callconv(.c) void = null,

    Documentation: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) ?[*:0]const u8 = null,

    // Plugin metadata
    GetABIVersion: ?*const fn (
    ) callconv(.c) c_int = null,
    GetProvenance: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,

    name: ?[*:0]const u8 = null,
    active: bool = false,
    uiVisible: bool = false,
    windowMode: u32 = WINDOW_MODE_FREE,
    windowName: ?[*:0]const u8 = null,
    x: f32 = 0,
    y: f32 = 0,
    w: f32 = 0,
    h: f32 = 0,
};

pub const Provider = extern struct {
    instance: ?*anyopaque = null,
    Documentation: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) ?[*:0]const u8 = null,
    GetABIVersion: ?*const fn (
    ) callconv(.c) c_int = null,
    GetProvenance: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,
    name: ?[*:0]const u8 = null,
};

pub const ActivityConfig = extern struct {
    name: ?[*:0]const u8 = null,
    uiInitiallyVisible: bool = false,
    panelId: ?[*:0]const u8 = null,
    windowName: ?[*:0]const u8 = null,
};

pub const Studio = extern struct {
    instance: ?*anyopaque = null,

    Activate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    Deactivate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,

    GetActivityCount: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) c_int = null,
    GetActivityConfig: ?*const fn (
        ?*anyopaque,
        c_int,
    ) callconv(.c) ?*const ActivityConfig = null,
    MustDeactivateUnrelatedActivities: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) bool = null,

    Documentation: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) ?[*:0]const u8 = null,
    GetLayoutSpec: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) ?[*:0]const u8 = null,

    GetABIVersion: ?*const fn (
    ) callconv(.c) c_int = null,
    GetProvenance: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,

    name: ?[*:0]const u8 = null,
    active: bool = false,
};

pub const PluginDescriptor = extern struct {
    GetABIVersion: ?*const fn (
    ) callconv(.c) c_int = null,
    GetProvenance: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,
    GetPluginName: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,
    GetPluginVersion: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,

    GetActivityCount: ?*const fn (
    ) callconv(.c) c_int = null,
    GetActivityName: ?*const fn (
        c_int,
    ) callconv(.c) ?[*:0]const u8 = null,
    CreateActivity: ?*const fn (
        [*:0]const u8,
    ) callconv(.c) ?*Activity = null,
    DestroyActivity: ?*const fn (
        ?*Activity,
    ) callconv(.c) void = null,

    GetProviderCount: ?*const fn (
    ) callconv(.c) c_int = null,
    GetProviderName: ?*const fn (
        c_int,
    ) callconv(.c) ?[*:0]const u8 = null,
    CreateProvider: ?*const fn (
        [*:0]const u8,
    ) callconv(.c) ?*Provider = null,
    DestroyProvider: ?*const fn (
        ?*Provider,
    ) callconv(.c) void = null,

    GetStudioCount: ?*const fn (
    ) callconv(.c) c_int = null,
    GetStudioName: ?*const fn (
        c_int,
    ) callconv(.c) ?[*:0]const u8 = null,
    CreateStudio: ?*const fn (
        [*:0]const u8,
    ) callconv(.c) ?*Studio = null,
    DestroyStudio: ?*const fn (
        ?*Studio,
    ) callconv(.c) void = null,
};

pub const GetPluginDescriptorFn = *const fn (
) callconv(.c) ?*const PluginDescriptor;

/// The symbol every plugin dylib exports.
pub const PLUGIN_ENTRY_SYMBOL = "LabGetPluginDescriptor";

/// Opaque handle for `OrchestratorC.h`'s `LabOrchestrator`.
pub const Orchestrator = opaque {};

// OrchestratorC.h. Linked from MeshulaLab's core library.
pub extern fn lab_orchestrator_create(
) ?*Orchestrator;
pub extern fn lab_orchestrator_destroy(
    orch: *Orchestrator,
) void;
pub extern fn lab_orchestrator_register_provider(
    orch: *Orchestrator,
    provider: *const Provider,
) bool;
pub extern fn lab_orchestrator_find_provider(
    orch: *Orchestrator,
    name: [*:0]const u8,
) ?*const Provider;
pub extern fn lab_orchestrator_register_activity(
    orch: *Orchestrator,
    activity: *Activity,
) void;
/// Implemented by src/shim/zig_activity.cpp (not in OrchestratorC.h). Prefer
/// this to `lab_orchestrator_register_activity` for Zig contexts, which the
/// orchestrator would otherwise mistake for a C++ Activity. Copies `table`.
pub extern fn studiola_register_zig_activity(
    orch: *Orchestrator,
    table: *const Activity,
) bool;
/// Plugin path of the shim: a C++ Activity forwarding to `table`; returns the
/// C table inside it (its `instance` is the C++ object). Copies `table`.
pub extern fn studiola_make_zig_activity(
    table: *const Activity,
) ?*Activity;
/// Deletes what `studiola_make_zig_activity` made; returns the Zig context
/// (the `instance` of the table it was made from).
pub extern fn studiola_destroy_zig_activity(
    activity: *Activity,
) ?*anyopaque;
pub extern fn lab_orchestrator_register_studio(
    orch: *Orchestrator,
    studio: *Studio,
) void;
pub extern fn lab_orchestrator_activate_studio(
    orch: *Orchestrator,
    name: [*:0]const u8,
) void;
pub extern fn lab_orchestrator_activate_activity(
    orch: *Orchestrator,
    name: [*:0]const u8,
) void;
pub extern fn lab_orchestrator_deactivate_activity(
    orch: *Orchestrator,
    name: [*:0]const u8,
) void;
pub extern fn lab_orchestrator_service(
    orch: *Orchestrator,
    dt: f32,
) void;
pub extern fn lab_orchestrator_run_activity_uis(
    orch: *Orchestrator,
    vi: *const ViewInteraction,
) void;
pub extern fn lab_orchestrator_run_main_menu(
    orch: *Orchestrator,
) void;
pub extern fn lab_orchestrator_current_studio_name(
    orch: *Orchestrator,
) ?[*:0]const u8;
pub extern fn lab_orchestrator_get_activity_count(
    orch: *Orchestrator,
) c_int;
pub extern fn lab_orchestrator_get_activity_name(
    orch: *Orchestrator,
    index: c_int,
) ?[*:0]const u8;
pub extern fn lab_orchestrator_is_activity_active(
    orch: *Orchestrator,
    name: [*:0]const u8,
) bool;
pub extern fn lab_orchestrator_is_activity_ui_visible(
    orch: *Orchestrator,
    name: [*:0]const u8,
) bool;
pub extern fn lab_orchestrator_get_studio_count(
    orch: *Orchestrator,
) c_int;
pub extern fn lab_orchestrator_get_studio_name(
    orch: *Orchestrator,
    index: c_int,
) ?[*:0]const u8;

test "abi: orchestrator handle is opaque and non-zero sized structs exist"
{
    try std.testing.expect(@sizeOf(Activity) > 0);
    try std.testing.expect(@sizeOf(ViewInteraction) > 0);
}

/// `App` from `Core/App.h`: the C application interface MeshulaLab's LabApp
/// fills in (`gApp()`).
pub const App = extern struct {
    Init: ?*const fn (
        ?*anyopaque,
        c_int,
        ?[*]?[*:0]u8,
        c_int,
        c_int,
    ) callconv(.c) void = null,
    Gui: ?*const fn (
    ) callconv(.c) void = null,
    Cleanup: ?*const fn (
    ) callconv(.c) void = null,
    FileDrop: ?*const fn (
        c_int,
        ?[*]?[*:0]const u8,
    ) callconv(.c) void = null,
    IsRunning: ?*const fn (
    ) callconv(.c) bool = null,
    PowerSave: ?*const fn (
    ) callconv(.c) bool = null,
    SetPowerSave: ?*const fn (
        bool,
    ) callconv(.c) void = null,
    BeginFrame: ?*const fn (
        c_int,
        c_int,
    ) callconv(.c) void = null,
    PresentFrame: ?*const fn (
    ) callconv(.c) void = null,
};

/// The LabApp singleton's App table (creates the LabApp on first use).
pub extern fn gApp(
) *App;
/// The LabApp's orchestrator. Owned by the LabApp, not by the caller.
pub extern fn lab_app_orchestrator(
) ?*Orchestrator;
pub extern fn lab_app_orchestrator_with_providers(
    providers: [*]const Provider,
    count: usize,
) ?*Orchestrator;
/// Destroys the LabApp singleton (and with it the orchestrator).
pub extern fn lab_app_destroy(
) void;

/// Stable LabColor IDs. Verified against LabColor.h by the ABI tests.
pub const ColorSpace = enum(u32) {
    linear_ap1 = 0x101,
    linear_ap0 = 0x102,
    linear_rec709 = 0x103,
    linear_p3d65 = 0x104,
    linear_rec2020 = 0x105,
    linear_adobergb = 0x106,
    linear_ciexyzd65 = 0x107,
    srgb_rec709 = 0x201,
    g24_rec709 = 0x301,
    g22_rec709 = 0x302,
    g18_rec709 = 0x303,
    srgb_ap1 = 0x202,
    g22_ap1 = 0x304,
    srgb_p3d65 = 0x203,
    g22_adobergb = 0x305,
    _,
};

pub extern fn lab_color_space_count(
) usize;
pub extern fn lab_color_space_at(
    index: usize,
) u32;
pub extern fn lab_color_space_from_name(
    name: [*:0]const u8,
) u32;
pub extern fn lab_color_space_to_name(
    space: u32,
) ?[*:0]const u8;
pub extern fn lab_color_convert_rgba_id(
    from: u32,
    to: u32,
    rgba: [*]f32,
    count: usize,
) bool;
pub extern fn lab_color_space_name(
    index: usize,
) ?[*:0]const u8;
pub extern fn lab_color_convert_rgba(
    from: [*:0]const u8,
    to: [*:0]const u8,
    rgba: [*]f32,
    count: usize,
) bool;
pub extern fn lab_color_icc_to_srgb(
    profile: [*]const u8,
    length: usize,
    rgba: [*]f32,
    count: usize,
) bool;
