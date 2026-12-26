//! ColorProvider supplies color transforms and reference data to a Studio.
//! The native C++ provider uses LabColor for named spaces and adds tools
//! such as illuminants, spectral data and colormaps.
//!
//! ## Query a running host
//!
//! LabApp registers the `color` command domain at startup. From Zig, use
//! Studiola-Zig's `commands.execute_json` to call it on the host thread.
//! A standalone orchestrator alone does not register these commands.
//!
//! Start with `color:spaces` to discover available names. For a conversion,
//! `color:convert-rgb` takes red, green, blue, source space and destination
//! space in that order. Pass the arguments as one array in `params`.
//!
//! ```zig
//! //! Query the color domain after LabApp startup.
//!
//! const std = @import("std");
//! const studiola = @import("studiola");
//! const commands = studiola.commands;
//!
//! fn show_spaces(
//! ) !void
//! {
//!     const response = try commands.execute_json(
//!         (
//!             "{\"jsonrpc\":\"2.0\",\"id\":1,"
//!             ++ "\"method\":\"color:spaces\",\"params\":[[]]}"
//!         ),
//!     );
//!     defer commands.string_free(response);
//!     std.debug.print("{s}\n", .{response});
//! }
//! ```
//!
//! The response contains the JSON-RPC result or an error. Inspect it
//! before using the returned data and release it with `string_free`.
//!
//! ## Convert samples without a host
//!
//! For direct conversions, use LabColor's C API or Studiola-Zig's
//! `color` module. The Zig API converts straight RGBA samples in place
//! and preserves alpha. This path needs no window or command registry.
//!
//! ```zig
//! //! Convert sRGB samples to linear Rec.709.
//!
//! const studiola = @import("studiola");
//! const color = studiola.color;
//!
//! fn linearize(
//!     samples: [][4]f32,
//! ) !void
//! {
//!     try color.convert(color.srgb, color.linear, samples);
//! }
//! ```

