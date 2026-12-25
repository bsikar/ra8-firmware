//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace package registrations for the `core` group (13 packages).

const ws = @import("workspace.zig");

const ra8_target_model = @import("core/ra8_target_model.zig");
const fw_core = @import("core/fw_core.zig");
const fw_mem = @import("core/fw_mem.zig");
const fw_xml = @import("core/fw_xml.zig");
const fw_box = @import("core/fw_box.zig");
const fw_arch_armv8m = @import("core/fw_arch_armv8m.zig");
const fw_rpc = @import("core/fw_rpc.zig");
const fw_rpc_rtos = @import("core/fw_rpc_rtos.zig");
const fw_rtos = @import("core/fw_rtos.zig");
const @"if" = @import("core/if.zig");
const if_ra8_cgc = @import("core/if_ra8_cgc.zig");
const if_ra8_gpt = @import("core/if_ra8_gpt.zig");
const if_ra8_vfs = @import("core/if_ra8_vfs.zig");

pub const specs: []const ws.Spec = &.{
    .{ .name = "ra8_target_model", .root = "", .build_fn = ra8_target_model.build },
    .{ .name = "fw_core", .root = "libs/core/fw_core", .build_fn = fw_core.build },
    .{ .name = "fw_mem", .root = "libs/core/fw_mem", .build_fn = fw_mem.build },
    .{ .name = "fw_xml", .root = "libs/core/fw_xml", .build_fn = fw_xml.build },
    .{ .name = "fw_box", .root = "libs/core/fw_box", .build_fn = fw_box.build },
    .{ .name = "fw_arch_armv8m", .root = "libs/core/fw_arch_armv8m", .build_fn = fw_arch_armv8m.build },
    .{ .name = "fw_rpc", .root = "", .build_fn = fw_rpc.build },
    .{ .name = "fw_rpc_rtos", .root = "libs/os/fw_rpc_rtos", .build_fn = fw_rpc_rtos.build },
    .{ .name = "fw_rtos", .root = "libs/os/fw_rtos", .build_fn = fw_rtos.build },
    .{ .name = "if", .root = "libs/core/if", .build_fn = @"if".build },
    .{ .name = "if_ra8_cgc", .root = "libs/hal/if_ra8_cgc", .build_fn = if_ra8_cgc.build },
    .{ .name = "if_ra8_gpt", .root = "libs/hal/if_ra8_gpt", .build_fn = if_ra8_gpt.build },
    .{ .name = "if_ra8_vfs", .root = "libs/hal/if_ra8_vfs", .build_fn = if_ra8_vfs.build },
};
