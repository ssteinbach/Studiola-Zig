//! C ABI wrapper for MeshulaLab's process-wide LabCmd2 command registry.
//!
//! See `register_domain` for registration and ownership, `Handler` for
//! callback rules and `execute_json` for calling a command.
//!
//! ## Contract
//!
//! - Register host-implemented command domains before starting transports.
//! - Every command receives one array of ordered string arguments (`argv`)
//!   through the shared registry and replies synchronously with a JSON object.
//! - Requests execute inline on the caller's thread.

const std = @import("std");

/// Reply callback supplied by the command registry. Arguments are the reply
/// context, a NUL-terminated JSON object, and the success flag. The registry
/// copies the JSON before returning. False sets the Ack path to `error`.
pub const Reply = *const fn (
    ?*anyopaque,
    [*:0]const u8,
    bool,
) callconv(.c) void;
/// C-callable command handler taking borrowed argument JSON, the registered
/// opaque context, a reply callback, and its borrowed reply context. Accept
/// an array of strings or a named object containing `argv`. Validate inputs
/// and reply exactly once before returning. Retain neither argument JSON nor
/// the reply context.
pub const Handler = *const fn (
    [*:0]const u8,
    ?*anyopaque,
    Reply,
    ?*anyopaque,
) callconv(.c) void;

/// C-compatible command specification. Registration copies the strings and
/// table. Handler code and context remain borrowed for the registry lifetime.
pub const Spec = extern struct {
    /// Unique command name within the domain, using ASCII letters, digits,
    /// underscore and hyphen.
    name: [*:0]const u8,
    /// Human-readable command purpose exposed through discovery.
    description: [*:0]const u8,
    /// Argument syntax for the ordered `argv` array.
    usage: [*:0]const u8,
    /// Callback that executes the operation and sets the reply.
    handler: Handler,
    /// Optional application-owned pointer forwarded to the handler.
    maybe_context: ?*anyopaque = null,
};

/// Raw registration API.
///
/// | Code | Meaning |
/// | :--- | :--- |
/// | `0` | Success |
/// | `1` | Invalid specifications |
/// | `2` | Domain or tool name collision |
/// | `3` | Registration failure |
pub extern fn lab_command_register_domain(
    [*:0]const u8,
    [*:0]const u8,
    [*]const Spec,
    usize,
) c_int;
/// Execute a NUL-terminated JSON-RPC request inline. Caller owns the returned
/// C string and releases it with `lab_command_string_free`. Notifications
/// return an empty string. A null return means bridge failure. The JSON
/// response may itself report a command error.
pub extern fn lab_command_execute_json(
    [*:0]const u8,
) ?[*:0]u8;
/// Allocate the registry's MCP tool schemas as a JSON string. Returns null
/// on failure. Release successful results with `lab_command_string_free`.
pub extern fn lab_command_tools_json(
) ?[*:0]u8;
/// Allocate the registry's human-readable help. Returns null on failure.
/// Release successful results with `lab_command_string_free`.
pub extern fn lab_command_help(
) ?[*:0]u8;
/// Release strings allocated by a `lab_command_*` function.
pub extern fn lab_command_string_free(
    [*:0]u8,
) void;

/// Register a domain before starting transports. A domain must have at least
/// one command. Use ASCII letters, digits, underscore and hyphen in names.
/// MeshulaLab copies specs and metadata. Handler code and contexts must
/// stay alive for the process-wide registry lifetime. Registered commands
/// are non-journaled. Returns `InvalidCommandSpec` for invalid input,
/// `DomainAlreadyRegistered` for a domain or tool name collision, or
/// `CommandRegistrationFailed` on other registration failures.
pub fn register_domain(
    name: [:0]const u8,
    description: [:0]const u8,
    specs: []const Spec,
) !void
{
    switch (
        lab_command_register_domain(
            name.ptr,
            description.ptr,
            specs.ptr,
            specs.len,
        )
    )
    {
        0 => {},
        1 => return error.InvalidCommandSpec,
        2 => return error.DomainAlreadyRegistered,
        else => return error.CommandRegistrationFailed,
    }
}

/// Execute JSON-RPC inline. Use the thread required by the operation, usually
/// the host/UI thread for Studio state. For an argv command, send one array
/// parameter (`params: [["one", "two"]]`) or a named `argv` object.
/// The caller owns the returned JSON-RPC response and must release it with
/// `string_free`. Notifications return an empty string. A command error is
/// represented in the response itself.
/// `error.CommandExecutionFailed` means the bridge produced no string.
pub fn execute_json(
    request: [:0]const u8,
) ![:0]u8
{
    return std.mem.span(
        (
            lab_command_execute_json(request.ptr)
            orelse return error.CommandExecutionFailed
        ),
    );
}

/// Release a response from `execute_json` with the runtime allocator.
pub fn string_free(
    value: [:0]u8,
) void
{
    lab_command_string_free(value.ptr);
}
