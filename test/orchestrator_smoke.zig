//! Runs a Zig `Activity(T)` through a live MeshulaLab orchestrator: create,
//! register through the C++ shim, activate, service, run the UI pass, destroy.
//! No window or ImGui context is involved because the activity does not call
//! ImGui.

const std = @import("std");
const studiola = @import("studiola");

const abi = studiola.abi;

const Counter = struct {
    activations: u32 = 0,
    deactivations: u32 = 0,
    updates: u32 = 0,
    draws: u32 = 0,
    last_dt: f32 = 0,

    fn activate(
        self: *Counter,
    ) void
    {
        self.activations += 1;
    }

    fn deactivate(
        self: *Counter,
    ) void
    {
        self.deactivations += 1;
    }

    fn update(
        self: *Counter,
        dt: f32,
    ) void
    {
        self.updates += 1;
        self.last_dt = dt;
    }

    fn draw(
        self: *Counter,
        vi: *const abi.ViewInteraction,
    ) void
    {
        _ = vi;
        self.draws += 1;
    }
};

test "Orchestrator: a Zig activity runs through a live orchestrator"
{
    const orch = abi.lab_orchestrator_create().?;

    var counter: Counter = .{};
    const reg = try (
        studiola.Activity(Counter){
            .name = "Counter",
            .state = &counter,
            .activate = Counter.activate,
            .deactivate = Counter.deactivate,
            .update = Counter.update,
            .draw = Counter.draw,
        }
    ).register(std.testing.allocator);

    try std.testing.expect(reg.register_with(orch));
    try std.testing.expectEqual(
        @as(c_int, 1),
        abi.lab_orchestrator_get_activity_count(orch),
    );
    try std.testing.expectEqualStrings(
        "Counter",
        std.mem.span(abi.lab_orchestrator_get_activity_name(orch, 0).?),
    );

    // activation is deferred to the next service call
    abi.lab_orchestrator_activate_activity(orch, "Counter");
    try std.testing.expectEqual(@as(u32, 0), counter.activations);

    abi.lab_orchestrator_service(orch, 0.5);
    try std.testing.expectEqual(@as(u32, 1), counter.activations);
    try std.testing.expect(
        abi.lab_orchestrator_is_activity_active(orch, "Counter"),
    );
    try std.testing.expectEqual(@as(u32, 1), counter.updates);
    try std.testing.expectEqual(@as(f32, 0.5), counter.last_dt);

    // several frames: the orchestrator's per-frame state sync must not
    // disturb the Zig state
    var vi = std.mem.zeroes(abi.ViewInteraction);
    for (0..3)
        |_|
    {
        abi.lab_orchestrator_service(orch, 0.016);
        abi.lab_orchestrator_run_activity_uis(orch, &vi);
    }
    try std.testing.expectEqual(@as(u32, 3), counter.draws);
    try std.testing.expectEqual(@as(u32, 4), counter.updates);

    abi.lab_orchestrator_deactivate_activity(orch, "Counter");
    abi.lab_orchestrator_service(orch, 0.016);
    try std.testing.expectEqual(@as(u32, 1), counter.deactivations);

    abi.lab_orchestrator_destroy(orch);
    reg.destroy();
}

test "Orchestrator: an activity with only draw set activates safely"
{
    const orch = abi.lab_orchestrator_create().?;

    var counter: Counter = .{};
    const reg = try (
        studiola.Activity(Counter){
            .name = "DrawOnly",
            .state = &counter,
            .draw = Counter.draw,
        }
    ).register(std.testing.allocator);

    try std.testing.expect(reg.register_with(orch));
    abi.lab_orchestrator_activate_activity(orch, "DrawOnly");
    abi.lab_orchestrator_service(orch, 0.016);
    var vi = std.mem.zeroes(abi.ViewInteraction);
    abi.lab_orchestrator_run_activity_uis(orch, &vi);
    try std.testing.expectEqual(@as(u32, 1), counter.draws);

    abi.lab_orchestrator_destroy(orch);
    reg.destroy();
}

test "Orchestrator: provider lookup borrows the original state and rejects duplicates"
{
    const CounterProvider = studiola.Provider(Counter, "test.Counter");
    var first: Counter = .{};
    var second: Counter = .{};
    const orch = abi.lab_orchestrator_create().?;
    defer abi.lab_orchestrator_destroy(orch);
    try std.testing.expect(CounterProvider.find(orch) == null);
    try CounterProvider.register_with(orch, &first);
    try std.testing.expectError(
        error.ProviderAlreadyRegistered,
        CounterProvider.register_with(orch, &second),
    );
    try std.testing.expect(CounterProvider.find(orch) == &first);
}

test "color spaces decode an sRGB ramp, retain alpha and reject unsupported transforms"
{
    const c = studiola.color;
    const t = std.testing;
    var n: usize = 0;
    while (c.spaceName(n))
        |name|
        : (n += 1)
    {
        try t.expect(n < 256);
        const space = c.spaceAt(n).?;
        try t.expectEqual(space, c.fromName(name).?);
        try t.expectEqualStrings(name, c.nameOf(space).?);
        try c.convertNamed(name, "lin_rec709_scene", &.{});
    }
    try t.expect(n > 0);
    var pixels: [256][4]f32 = undefined;
    for (&pixels, 0..)
        |*p, i|
    {
        const value = @as(f32, @floatFromInt(i)) / 255;
        p.* = .{ value, 0, 1, value };
    }
    const original = pixels;
    try t.expectError(
        error.UnsupportedColorSpace,
        c.convertNamed("no-such-space", "lin_rec709_scene", &pixels),
    );
    try t.expectEqualDeep(original, pixels);
    try c.convert(.srgb_rec709, .linear_rec709, &pixels);
    for (pixels, original)
        |p, source|
    {
        const v = source[0];
        const expected = if (v <= 0.04045) v / 12.92
        else std.math.pow(f32, (v + 0.055) / 1.055, 2.4);
        try t.expectApproxEqAbs(expected, p[0], 0.0001);
        try t.expectApproxEqAbs(@as(f32, 0), p[1], 0.0001);
        try t.expectApproxEqAbs(@as(f32, 1), p[2], 0.0001);
        try t.expectEqual(source[3], p[3]);
    }
    try c.convert(.linear_rec709, .srgb_rec709, &pixels);
    for (pixels, original)
        |p, source|
    {
        try t.expectApproxEqAbs(source[0], p[0], 0.0002);
    }
    try t.expectError(
        error.UnsupportedProfile,
        c.iccToSrgb("broken", &pixels),
    );
}

test "color aliases, unsupported IDs and named conversion match the typed path"
{
    const c = studiola.color;
    const t = std.testing;
    try t.expectEqual(c.Space.srgb_rec709, c.fromName("srgb_texture").?);
    try t.expect(c.fromName("acescg\x00bad") == null);
    try t.expect(c.spaceAt(c.spaceCount()) == null);
    const future: c.Space = @enumFromInt(0xfffffff0);
    try t.expect(c.nameOf(future) == null);
    var v = [_][4]f32{.{ 0.5, 0, 1, 0.25 }};
    var named = v;
    try t.expectError(
        error.UnsupportedColorSpace,
        c.convert(future, .linear_rec709, &v),
    );
    try t.expectEqualDeep(named, v);
    try c.convertNamed("srgb_texture", "lin_rec709_scene", &named);
    try c.convert(.srgb_rec709, .linear_rec709, &v);
    try t.expectEqualDeep(named, v);
    try t.expectApproxEqAbs(@as(f32, 0.21404114), v[0][0], 0.0001);
}
