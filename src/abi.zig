//! Zig mirrors of MeshulaLab's C ABI (`Core/StudioCore.hpp`) and the
//! orchestrator C API (`Core/OrchestratorC.h`).
//!
//! ## Conformance
//!
//! - Every struct is an `extern struct` matching the C layout.
//! - `test/abi_conformance.zig` compares sizes, alignments, mapped field
//!   names, offsets, and field/parameter types against the native headers via
//!   `translate-c`.
//! - Callback return and parameter types are checked; calling conventions are
//!   not compared automatically, so mirrors spell out `callconv(.c)`
//!   explicitly.

const std = @import("std");

/// Full view and managed viewport rectangle. In LabApp, the full view uses
/// logical ImGui coordinates while the managed central viewport rectangle
/// uses framebuffer pixels. Other hosts supply their own view dimensions.
pub const ViewDimensions = extern struct {
    /// Full view width.
    width: f32,
    /// Full view height.
    height: f32,
    /// Managed viewport X position supplied by the host.
    viewport_x: f32,
    /// Managed viewport Y position supplied by the host.
    viewport_y: f32,
    /// Viewport width.
    viewport_width: f32,
    /// Viewport height.
    viewport_height: f32,
};

/// View and pointer state passed by reference during host dispatch. Copy
/// values needed beyond the callback. Pointer state is meaningful during
/// input dispatch. The render and UI passes may run before the host updates
/// it.
pub const ViewInteraction = extern struct {
    /// Geometry supplied by the host.
    view: ViewDimensions,
    /// Pointer X relative to the viewport, in framebuffer pixels in LabApp.
    pointer_x: f32,
    /// Pointer Y relative to the viewport, in framebuffer pixels in LabApp.
    pointer_y: f32,
    /// Frame elapsed time in seconds.
    dt: f32,
    /// True on the first dispatch of a drag.
    start: bool,
    /// True on the final dispatch of a drag.
    end: bool,
};

/// Activity controls its own window.
pub const WINDOW_MODE_FREE: u32 = 0;
/// Position and size are supplied by the layout system.
pub const WINDOW_MODE_DOCKED: u32 = 1 << 0;
/// Floating overlay initially placed by the layout system.
pub const WINDOW_MODE_FLOATING: u32 = 1 << 1;

/// Raw C-compatible Activity callback table. Optional callbacks use null.
/// For Zig state, use `studiola.Activity(T)` or the shim functions below.
/// Direct C++ host registration expects a native Activity object when its
/// `instance` is non-null. Borrow callback arguments for the call duration.
pub const Activity = extern struct {
    /// Callback context. See the registration path for its lifetime and type.
    maybe_instance: ?*anyopaque = null,

    // Lifecycle
    /// Called on activation after the host marks the activity active.
    maybe_activate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    /// Called on deactivation after the host clears the active flag.
    maybe_deactivate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    /// Per-service update callback for active activities, in elapsed seconds.
    maybe_update: ?*const fn (
        ?*anyopaque,
        f32,
    ) callconv(.c) void = null,

    // Rendering
    /// Viewport rendering pass for active activities.
    maybe_render: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) void = null,
    /// Optional layout hook just before RunUI.
    maybe_pre_run_ui: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    /// UI callback during the active activity UI pass. The callback owns its
    /// window scopes.
    maybe_run_ui: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) void = null,

    // UI
    /// Main-menu contribution for active activities.
    maybe_menu: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    /// Optional toolbar hook for hosts that dispatch a toolbar pass.
    maybe_toolbar: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,

    // Viewport interaction
    /// Hover priority. The greatest nonnegative bid wins, -1 declines.
    maybe_viewport_hover_bid: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) c_int = null,
    /// Hover behavior invoked for the winning activity.
    maybe_viewport_hovering: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) void = null,
    /// Drag priority. The greatest nonnegative bid wins, -1 declines.
    maybe_viewport_drag_bid: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) c_int = null,
    /// Drag behavior invoked for the winning activity.
    maybe_viewport_dragging: ?*const fn (
        ?*anyopaque,
        *const ViewInteraction,
    ) callconv(.c) void = null,

    // Context sharing for plugins
    /// Optional hook for sharing the host ImPlot context with a plugin.
    maybe_set_implot_context: ?*const fn (
        ?*anyopaque,
        ?*anyopaque,
    ) callconv(.c) void = null,

    /// Optional borrowed NUL-terminated descriptive text.
    maybe_documentation: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) ?[*:0]const u8 = null,

    // Plugin metadata
    /// Version of the Activity ABI implemented by this table.
    maybe_get_abi_version: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Optional NUL-terminated origin or build description.
    maybe_get_provenance: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,

    /// NUL-terminated activity name. Ownership depends on the registration
    /// path.
    maybe_name: ?[*:0]const u8 = null,
    /// Host-managed activation state.
    active: bool = false,
    /// Host-managed UI visibility flag, separate from activation state.
    ui_visible: bool = false,
    /// Layout management flags, using the WINDOW_MODE constants.
    window_mode: u32 = WINDOW_MODE_FREE,
    /// Optional borrowed explicit window name.
    maybe_window_name: ?[*:0]const u8 = null,
    /// Layout-provided window X position when managed.
    window_x: f32 = 0,
    /// Layout-provided window Y position when managed.
    window_y: f32 = 0,
    /// Layout-provided window width when managed.
    window_width: f32 = 0,
    /// Layout-provided window height when managed.
    window_height: f32 = 0,
};

/// Raw C-compatible table for an application service. The foreign-provider
/// registration API copies the table and name and borrows its state.
pub const Provider = extern struct {
    /// Application-owned opaque provider state for foreign registration.
    maybe_instance: ?*anyopaque = null,
    /// Optional borrowed NUL-terminated description of this provider.
    maybe_documentation: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) ?[*:0]const u8 = null,
    /// Provider ABI version callback, if supplied.
    maybe_get_abi_version: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Optional origin or build description.
    maybe_get_provenance: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,
    /// Nonempty NUL-terminated provider name, copied by foreign registration.
    maybe_name: ?[*:0]const u8 = null,
};

/// One named activity and its initial visibility/layout configuration.
/// The Studio configuration callback returns a pointer to this entry.
pub const ActivityConfig = extern struct {
    /// NUL-terminated name of a registered activity.
    maybe_name: ?[*:0]const u8 = null,
    /// Whether the activity UI visibility flag is set on Studio activation.
    ui_initially_visible: bool = false,
    /// Optional layout panel identifier.
    maybe_panel_id: ?[*:0]const u8 = null,
    /// Optional explicit ImGui window name.
    maybe_window_name: ?[*:0]const u8 = null,
};

/// Raw C-compatible Studio callback table describing a workspace.
/// The C adapter reads configuration entries and their strings. Supply
/// both lifecycle callbacks for a foreign non-null context, even if they
/// are no-ops. Otherwise the base falls back to native Studio virtuals.
/// With a null context, configuration and layout callbacks receive null,
/// while lifecycle callbacks receive the native adapter pointer.
pub const Studio = extern struct {
    /// Context supplied to Studio callbacks, kept alive by the registrant.
    maybe_instance: ?*anyopaque = null,

    /// Optional call on Studio activation. Required for a foreign non-null
    /// context.
    maybe_activate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,
    /// Optional call on Studio deactivation. Required for a foreign non-null
    /// context.
    maybe_deactivate: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) void = null,

    /// Return the number of entries in the current configuration.
    maybe_get_activity_count: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) c_int = null,
    /// Return a borrowed entry by zero-based index, or null to skip it.
    maybe_get_activity_config: ?*const fn (
        ?*anyopaque,
        c_int,
    ) callconv(.c) ?*const ActivityConfig = null,
    /// Whether activation deactivates activities not listed in the
    /// configuration. Defaults to true in the C adapter.
    maybe_must_deactivate_unrelated_activities: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) bool = null,

    /// Optional borrowed NUL-terminated descriptive text.
    maybe_documentation: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) ?[*:0]const u8 = null,
    /// Optional callback returning a borrowed layout specification string.
    maybe_get_layout_spec: ?*const fn (
        ?*anyopaque,
    ) callconv(.c) ?[*:0]const u8 = null,

    /// Version of the Studio ABI, if provided.
    maybe_get_abi_version: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Optional origin or build description.
    maybe_get_provenance: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,

    /// NUL-terminated Studio name, borrowed by the registration factory.
    maybe_name: ?[*:0]const u8 = null,
    /// Host-managed active flag.
    active: bool = false,
};

/// Plugin discovery and factory table returned from LabGetPluginDescriptor.
/// Supply a compatible GetABIVersion and all three Get*Count callbacks,
/// returning zero for unused categories. For each nonempty category supply
/// its name, create and destroy callbacks. Keep the table, metadata and
/// library loaded while instances or callbacks are in use. Release created
/// objects using the matching plugin destroy callback before unloading.
pub const PluginDescriptor = extern struct {
    /// Required framework ABI version used by the loader for compatibility.
    maybe_get_abi_version: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Optional build or origin description.
    maybe_get_provenance: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,
    /// Borrowed plugin name.
    maybe_get_plugin_name: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,
    /// Borrowed plugin version string.
    maybe_get_plugin_version: ?*const fn (
    ) callconv(.c) ?[*:0]const u8 = null,

    /// Required count of activity types. Return zero for an empty category.
    maybe_get_activity_count: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Borrowed activity name at a zero-based index, or null if invalid.
    maybe_get_activity_name: ?*const fn (
        c_int,
    ) callconv(.c) ?[*:0]const u8 = null,
    /// Create an activity by exact name, or return null on failure.
    maybe_create_activity: ?*const fn (
        [*:0]const u8,
    ) callconv(.c) ?*Activity = null,
    /// Release an activity previously created by this descriptor.
    maybe_destroy_activity: ?*const fn (
        ?*Activity,
    ) callconv(.c) void = null,

    /// Required count of provider types. Return zero for an empty category.
    maybe_get_provider_count: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Borrowed provider name at a zero-based index, or null if invalid.
    maybe_get_provider_name: ?*const fn (
        c_int,
    ) callconv(.c) ?[*:0]const u8 = null,
    /// Create a provider by name, or return null on failure.
    maybe_create_provider: ?*const fn (
        [*:0]const u8,
    ) callconv(.c) ?*Provider = null,
    /// Release a provider previously created by this descriptor.
    maybe_destroy_provider: ?*const fn (
        ?*Provider,
    ) callconv(.c) void = null,

    /// Required count of Studio types. Return zero for an empty category.
    maybe_get_studio_count: ?*const fn (
    ) callconv(.c) c_int = null,
    /// Borrowed Studio name at a zero-based index, or null if invalid.
    maybe_get_studio_name: ?*const fn (
        c_int,
    ) callconv(.c) ?[*:0]const u8 = null,
    /// Create a Studio by name, or return null on failure.
    maybe_create_studio: ?*const fn (
        [*:0]const u8,
    ) callconv(.c) ?*Studio = null,
    /// Release a Studio previously created by this descriptor.
    maybe_destroy_studio: ?*const fn (
        ?*Studio,
    ) callconv(.c) void = null,
};

/// C-callable plugin entry point type. Returns the borrowed descriptor.
pub const GetPluginDescriptorFn = *const fn (
) callconv(.c) ?*const PluginDescriptor;

/// The symbol every plugin dylib exports.
pub const PLUGIN_ENTRY_SYMBOL = "LabGetPluginDescriptor";

/// Opaque handle for `OrchestratorC.h`'s `LabOrchestrator`.
pub const Orchestrator = opaque {};

// OrchestratorC.h. Linked from MeshulaLab's core library.
/// Create a standalone orchestrator. The caller destroys it with the paired
/// destroy function. Use one host at a time on its owning thread.
pub extern fn lab_orchestrator_create(
) ?*Orchestrator;
/// Release a standalone orchestrator and its managed activity/studio objects.
/// Keep registered callback contexts and provider state valid until it
/// returns.
/// Use `lab_app_destroy` instead for an orchestrator borrowed from LabApp.
pub extern fn lab_orchestrator_destroy(
    orch: *Orchestrator,
) void;
/// Copy a foreign provider table and its nonempty name. Retain the opaque
/// non-null state and callback code through host destruction. Returns false
/// for invalid input, name collisions or allocation failure.
pub extern fn lab_orchestrator_register_provider(
    orch: *Orchestrator,
    provider: *const Provider,
) bool;
/// Borrow a registered C provider table and original opaque state until host
/// destruction. Native C++ providers and unknown names return null. No lazy
/// native factory is invoked.
pub extern fn lab_orchestrator_find_provider(
    orch: *Orchestrator,
    name: [*:0]const u8,
) ?*const Provider;
/// Register a raw native Activity table by name. The host keeps the original
/// table pointer in a factory and copies it when creating the Activity. Keep
/// the table and metadata alive through teardown. Use the Zig-specific shim
/// below for foreign non-null context pointers.
pub extern fn lab_orchestrator_register_activity(
    orch: *Orchestrator,
    activity: *Activity,
) void;
/// Implemented by src/shim/zig_activity.cpp (not in OrchestratorC.h). Prefer
/// this to `lab_orchestrator_register_activity` for Zig contexts, which the
/// orchestrator expects to be a C++ Activity. Copies the table and name.
/// The borrowed Zig context, metadata pointers and callbacks must outlive
/// the registered factory and all created instances.
pub extern fn studiola_register_zig_activity(
    orch: *Orchestrator,
    table: *const Activity,
) bool;
/// Plugin path of the shim. Creates a C++ Activity forwarding to `table` and
/// returns the
/// C table inside it (its `instance` is the C++ object). Copies the table.
/// The original Zig context and callbacks must remain valid until
/// destruction.
pub extern fn studiola_make_zig_activity(
    table: *const Activity,
) ?*Activity;
/// Deletes what `studiola_make_zig_activity` made and returns the Zig context
/// (the `instance` of the table it was made from). The context is still owned
/// by the caller, which can now release it.
pub extern fn studiola_destroy_zig_activity(
    activity: *Activity,
) ?*anyopaque;
/// Register a raw Studio table by name. The registration factory borrows
/// the table until host destruction and copies it on first creation. Both
/// lifecycle callbacks must exist for a foreign non-null instance.
pub extern fn lab_orchestrator_register_studio(
    orch: *Orchestrator,
    studio: *Studio,
) void;
/// Request a registered Studio by exact name. Lookup may create it now.
/// The activation, including its activity configuration, runs on service.
pub extern fn lab_orchestrator_activate_studio(
    orch: *Orchestrator,
    name: [*:0]const u8,
) void;
/// Request activity activation and visible UI by exact name. Lookup may
/// create
/// a cached instance now. The activation callback runs on service.
pub extern fn lab_orchestrator_activate_activity(
    orch: *Orchestrator,
    name: [*:0]const u8,
) void;
/// Request deactivation by exact name, applied on service. The host retains
/// the cached activity and may later reactivate the same instance.
pub extern fn lab_orchestrator_deactivate_activity(
    orch: *Orchestrator,
    name: [*:0]const u8,
) void;
/// Service pending transactions and commands, apply activation requests and
/// dispatch active updates with elapsed time `dt` in seconds. Call once per
/// host frame on the owning thread. LabApp.Gui calls this internally.
pub extern fn lab_orchestrator_service(
    orch: *Orchestrator,
    dt: f32,
) void;
/// Run the active activity UI pass. If callbacks use ImGui, call within a
/// live ImGui frame. Borrow the interaction record for the duration of the
/// pass.
pub extern fn lab_orchestrator_run_activity_uis(
    orch: *Orchestrator,
    vi: *const ViewInteraction,
) void;
/// Dispatch main-menu contributions from active activities. A host using
/// ImGui calls this within its main-menu scope.
pub extern fn lab_orchestrator_run_main_menu(
    orch: *Orchestrator,
) void;
/// Borrow the name of the current Studio, or null if no Studio is active.
/// Copy the string if it must survive further host mutations or teardown.
pub extern fn lab_orchestrator_current_studio_name(
    orch: *Orchestrator,
) ?[*:0]const u8;
/// Count registered activity names, including inactive or uncreated
/// instances.
pub extern fn lab_orchestrator_get_activity_count(
    orch: *Orchestrator,
) c_int;
/// Borrow a registered activity name by zero-based index. Returns null for
/// an invalid index. Copy before registrations or later enumeration changes.
pub extern fn lab_orchestrator_get_activity_name(
    orch: *Orchestrator,
    index: c_int,
) ?[*:0]const u8;
/// Query the active flag for a named activity, false if unknown. Lookup may
/// invoke the creation factory and cache an inactive instance.
pub extern fn lab_orchestrator_is_activity_active(
    orch: *Orchestrator,
    name: [*:0]const u8,
) bool;
/// Query the UI visibility flag for a named activity, false if unknown.
/// This flag is independent of activation state. Lookup may create the
/// instance.
pub extern fn lab_orchestrator_is_activity_ui_visible(
    orch: *Orchestrator,
    name: [*:0]const u8,
) bool;
/// Count registered Studio names, including uncreated instances.
pub extern fn lab_orchestrator_get_studio_count(
    orch: *Orchestrator,
) c_int;
/// Borrow a registered Studio name by zero-based index, or null out of range.
/// Copy before registrations or later enumeration changes.
pub extern fn lab_orchestrator_get_studio_name(
    orch: *Orchestrator,
    index: c_int,
) ?[*:0]const u8;

/// `App` from `Core/App.h`: the C application interface MeshulaLab's LabApp
/// fills in (`gApp()`).
pub const App = extern struct {
    /// Bind the supplied ImGui context and provide arguments and window size
    /// to initialization.
    maybe_init: ?*const fn (
        ?*anyopaque,
        c_int,
        ?[*]?[*:0]u8,
        c_int,
        c_int,
    ) callconv(.c) void = null,
    /// Service the host and dispatch its rendering/UI during a live ImGui
    /// frame.
    maybe_gui: ?*const fn (
    ) callconv(.c) void = null,
    /// Platform cleanup hook. The singleton is released separately by
    /// lab_app_destroy.
    maybe_cleanup: ?*const fn (
    ) callconv(.c) void = null,
    /// Platform file-drop hook taking a count and borrowed path array.
    maybe_file_drop: ?*const fn (
        c_int,
        ?[*]?[*:0]const u8,
    ) callconv(.c) void = null,
    /// Whether the host has not requested termination.
    maybe_is_running: ?*const fn (
    ) callconv(.c) bool = null,
    /// Whether idle power saving is currently effective.
    maybe_power_save: ?*const fn (
    ) callconv(.c) bool = null,
    /// Set the host power-saving preference.
    maybe_set_power_save: ?*const fn (
        bool,
    ) callconv(.c) void = null,
    /// Prepare LabGL capture for a frame with framebuffer width and height.
    maybe_begin_frame: ?*const fn (
        c_int,
        c_int,
    ) callconv(.c) void = null,
    /// Finish LabGL capture for the frame.
    maybe_present_frame: ?*const fn (
    ) callconv(.c) void = null,
};

/// The LabApp singleton's App table (creates the LabApp on first use).
pub const g_app = gApp;
// zfw: allow snake-case -- native C symbol
extern fn gApp(
) *App;
/// Borrow the LabApp-owned orchestrator, creating LabApp on first use.
/// Release the singleton with `lab_app_destroy`.
pub extern fn lab_app_orchestrator(
) ?*Orchestrator;
/// Obtain the LabApp-owned orchestrator and atomically register the supplied
/// foreign providers. A rejected batch registers none and returns null.
/// Keep provider states and callbacks valid through `lab_app_destroy`.
pub extern fn lab_app_orchestrator_with_providers(
    providers: [*]const Provider,
    count: usize,
) ?*Orchestrator;
/// Destroy the LabApp singleton and orchestrator. Registered external state
/// and callbacks must remain valid until this call returns.
pub extern fn lab_app_destroy(
) void;

/// Stable LabColor IDs. Verified against LabColor.h by the ABI tests.
pub const ColorSpace = enum(u32) {
    /// Linear ACES AP1 (ACEScg).
    linear_ap1 = 0x101,
    /// Linear ACES AP0 (ACES 2065-1).
    linear_ap0 = 0x102,
    /// Linear Rec.709 with D65 white point.
    linear_rec709 = 0x103,
    /// Linear P3 primaries with D65 white point.
    linear_p3d65 = 0x104,
    /// Linear Rec.2020.
    linear_rec2020 = 0x105,
    /// Linear Adobe RGB primaries.
    linear_adobergb = 0x106,
    /// Linear CIE XYZ with D65 white point.
    linear_ciexyzd65 = 0x107,
    /// sRGB transfer function with Rec.709 primaries.
    srgb_rec709 = 0x201,
    /// Gamma 2.4 with Rec.709 primaries.
    g24_rec709 = 0x301,
    /// Gamma 2.2 with Rec.709 primaries.
    g22_rec709 = 0x302,
    /// Gamma 1.8 with Rec.709 primaries.
    g18_rec709 = 0x303,
    /// sRGB transfer function with AP1 primaries.
    srgb_ap1 = 0x202,
    /// Gamma 2.2 with AP1 primaries.
    g22_ap1 = 0x304,
    /// sRGB transfer function with P3-D65 primaries.
    srgb_p3d65 = 0x203,
    /// Gamma 2.2 with Adobe RGB primaries.
    g22_adobergb = 0x305,
    _,
};

/// Number of currently available LabColor catalog spaces.
pub extern fn lab_color_space_count(
) usize;
/// Return the stable ID for a zero-based enumeration index, or zero if
/// invalid.
pub extern fn lab_color_space_at(
    index: usize,
) u32;
/// Resolve a NUL-terminated name, alias or description to a stable ID.
/// Returns zero when unavailable. Prefer `color.from_name` in Zig.
pub extern fn lab_color_space_from_name(
    name: [*:0]const u8,
) u32;
/// Borrow the canonical name for an available ID, or null for invalid IDs.
pub extern fn lab_color_space_to_name(
    space: u32,
) ?[*:0]const u8;
/// Convert `count` straight RGBA float tuples in place using stable IDs.
/// Supply four valid floats per sample. RGB is unclipped and alpha unchanged.
/// Unsupported IDs fail before writing. Prefer the typed `color.convert`.
pub extern fn lab_color_convert_rgba_id(
    from: u32,
    to: u32,
    rgba: [*]f32,
    count: usize,
) bool;
/// Borrow a canonical runtime name by enumeration index, or null out of
/// range.
pub extern fn lab_color_space_name(
    index: usize,
) ?[*:0]const u8;
/// Name-based variant of `lab_color_convert_rgba_id`, with the same buffer
/// contract and failure behavior.
pub extern fn lab_color_convert_rgba(
    from: [*:0]const u8,
    to: [*:0]const u8,
    rgba: [*]f32,
    count: usize,
) bool;
/// Convert original device RGB samples to extended encoded sRGB on Apple.
/// `length` is profile size in bytes and `count` is RGBA tuple count. Borrow
/// the profile for this call. Alpha stays unchanged. Discard output on
/// failure.
pub extern fn lab_color_icc_to_srgb(
    profile: [*]const u8,
    length: usize,
    rgba: [*]f32,
    count: usize,
) bool;

test "abi: orchestrator handle is opaque and non-zero sized structs exist"
{
    try std.testing.expect(@sizeOf(Activity) > 0);
    try std.testing.expect(@sizeOf(ViewInteraction) > 0);
}
