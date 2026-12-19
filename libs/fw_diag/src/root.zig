//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `fw_diag`: zero-heap interactive diagnostics shell
//! (`RA8FW-1812`) over a pluggable service vtable.

pub const services = @import("services.zig");
pub const commands = @import("commands.zig");
pub const shell = @import("shell.zig");

pub const Shell = shell.Shell;
pub const Services = services.Services;
pub const Output = services.Output;

// --- tests ---

const std = @import("std");

test {
    std.testing.refAllDecls(@This());
}
