//! C ABI wrapper for MeshulaLab's process-wide LabCmd2 command registry.

const std = @import("std");

pub const Reply = *const fn (
    ?*anyopaque,
    [*:0]const u8,
    bool,
) callconv(.c) void;
pub const Handler = *const fn (
    [*:0]const u8,
    ?*anyopaque,
    Reply,
    ?*anyopaque,
) callconv(.c) void;

pub const Spec = extern struct {
    name: [*:0]const u8,
    description: [*:0]const u8,
    usage: [*:0]const u8,
    handler: Handler,
    context: ?*anyopaque = null,
};

pub extern fn lab_command_register_domain(
    [*:0]const u8,
    [*:0]const u8,
    [*]const Spec,
    usize,
) c_int;
pub extern fn lab_command_execute_json(
    [*:0]const u8,
) ?[*:0]u8;
pub extern fn lab_command_tools_json(
) ?[*:0]u8;
pub extern fn lab_command_help(
) ?[*:0]u8;
pub extern fn lab_command_string_free(
    [*:0]u8,
) void;

/// Register before starting transports. Callback code and context must stay
/// alive for the process lifetime. Specs are copied by MeshulaLab.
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

/// Caller owns the response and must release it with string_free.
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

pub fn string_free(
    value: [:0]u8,
) void
{
    lab_command_string_free(value.ptr);
}
