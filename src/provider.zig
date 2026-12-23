//! Register and borrow app-owned typed Provider state through MeshulaLab.
//! The C table is copied into the host, while state remains owned by the app.

const std = @import("std");
const abi = @import("abi.zig");

/// Create a typed provider interface for state `T` with a unique, nonempty
/// NUL-terminated name. Share this declaration with consumers so the name and
/// type agree. The host copies the table and name, and borrows the state at
/// its original address until host destruction. Register and access it on
/// the host thread. The application owns initialization and cleanup of `T`.
///
/// Given an existing orchestrator `orch`:
/// ```zig
/// const studiola = @import("studiola");
/// const CounterProvider = studiola.Provider(u32, "counter");
/// var counter: u32 = 0;
/// try CounterProvider.register_with(orch, &counter);
/// CounterProvider.find(orch).?.* += 1;
/// ```
pub fn Provider(
    comptime T: type,
    comptime name: [:0]const u8,
) type
{
    if (
        name.len == 0
        or std.mem.indexOfScalar(u8, name, 0) != null
    )
    {
        @compileError("Invalid provider name");
    }
    return struct {
        /// Create a temporary C descriptor for
        /// `app_wrapper.Options.providers`
        /// or direct C registration. State must remain at a stable address.
        /// The table itself may be discarded after successful registration.
        pub fn descriptor(
            state: *T,
        ) abi.Provider
        {
            return .{ .maybe_name = name.ptr, .maybe_instance = state };
        }

        /// Register the borrowed state with an existing orchestrator. The
        /// host
        /// rejects name collisions with an existing C or native provider.
        /// Any rejection, including allocation failure, is reported as
        /// `error.ProviderAlreadyRegistered`.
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

        /// Borrow the exact original state pointer by name. Returns null for
        /// unknown names or native C++ providers. This does not invoke lazy
        /// native factories. Use the same `T` for registration and lookup,
        /// because the host cannot check Zig state types. The pointer is
        /// valid
        /// only while the registered state and orchestrator remain alive.
        pub fn find(
            orch: *abi.Orchestrator,
        ) ?*T
        {
            const table = (
                abi.lab_orchestrator_find_provider(orch, name.ptr)
                orelse return null
            );
            return @ptrCast(
                @alignCast(table.maybe_instance orelse return null),
            );
        }
    };
}
