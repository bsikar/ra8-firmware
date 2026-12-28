//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `ra8_dfu` (zero `export fn` / `extern fn` in
//! production sources; MRAM `linksection` placements preserved).

pub const crc32 = @import("crc32");
pub const image = @import("image");
pub const slot = @import("slot");
pub const dfu_boot_api = @import("dfu_boot");
pub const dfu_host_api = @import("dfu_host");
pub const launch_api = @import("launch");
pub const program_api = @import("program");
pub const boot_state_api = @import("boot_state");

/// Compatibility namespace (direct Zig functions; temporary `priv_dfu_*`
/// test aliases isolated in `compat_exports.zig` until W5C).
pub const abi = @import("compat_exports.zig").abi;

pub const program = struct {
    pub fn prepare(target: u8) u16 {
        return abi.ra8_dfu_program_prepare(target);
    }

    pub fn writeImage(target: u8, offset: u32, data: []const u8) u16 {
        return abi.ra8_dfu_program_image(target, offset, data.ptr, @intCast(data.len));
    }

    pub fn commit(target: u8, img_len: u32, seq: u32) u16 {
        return abi.ra8_dfu_program_commit(target, img_len, seq);
    }
};

pub const slots = struct {
    pub fn seq(which: u8, out_seq: *u32) u16 {
        return abi.ra8_dfu_slot_seq(which, out_seq);
    }

    pub fn other(which: u8) u8 {
        return abi.ra8_dfu_other_slot(which);
    }

    pub fn base(which: u8) usize {
        return abi.ra8_dfu_slot_base(which);
    }
};

pub const launch = struct {
    pub fn isTargetValid(entry: u32, img_len: u32) bool {
        return dfu_boot_api.ra8_dfu_run_target_valid(entry, img_len);
    }

    pub fn unverified(src: usize, img_len: u32, entry: u32) void {
        launch_api.ra8_dfu_launch_unverified(src, img_len, entry);
    }
};

test "ra8_dfu facade exposes program, slots, and launch wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(program, "prepare"));
    try std.testing.expect(@hasDecl(program, "writeImage"));
    try std.testing.expect(@hasDecl(program, "commit"));
    try std.testing.expect(@hasDecl(slots, "base"));
    try std.testing.expect(@hasDecl(launch, "isTargetValid"));
}
