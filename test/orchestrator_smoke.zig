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
