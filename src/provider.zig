const abi = @import("abi.zig");

/// A name identifies one concrete state type across the application.
/// Share this declaration with consumers. The host copies the table and
/// borrows the state at its original address until host destruction.
pub fn Provider(
    comptime T: type,
    comptime name: [:0]const u8,
) type
{
    if (
        name.len == 0
        or @import("std").mem.indexOfScalar(u8, name, 0) != null
    )
    {
        @compileError("Invalid provider name");
    }
    return struct {
        pub fn descriptor(
            state: *T,
        ) abi.Provider
        {
            return .{ .name = name.ptr, .instance = state };
        }

        pub fn register_with(
            orch: *abi.Orchestrator,
            state: *T,
        ) !void
        {
            const table = descriptor(state);
            if (!abi.lab_orchestrator_register_provider(orch, &table))
            {
                return error.ProviderAlreadyRegistered;
            }
        }

        /// Only use for names registered with the same T.
        pub fn find(
            orch: *abi.Orchestrator,
        ) ?*T
        {
            const table = (
                abi.lab_orchestrator_find_provider(orch, name.ptr)
                orelse return null
            );
            return @ptrCast(@alignCast(table.instance orelse return null));
        }
    };
}
