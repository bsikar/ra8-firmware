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

/// Compatibility namespace (direct Zig functions, zero C-ABI indirection).
pub const abi = struct {
    pub const ra8_dfu_crc32 = dfu_boot_api.ra8_dfu_crc32;
    pub const ra8_dfu_hdr_valid = dfu_boot_api.ra8_dfu_hdr_valid;
    pub const ra8_dfu_run_target_valid = dfu_boot_api.ra8_dfu_run_target_valid;
    pub const ra8_dfu_select_slot = dfu_boot_api.ra8_dfu_select_slot;
    pub const ra8_dfu_boot_decide = dfu_boot_api.ra8_dfu_boot_decide;
    pub const ra8_dfu_host_run = dfu_host_api.ra8_dfu_host_run;
    pub const ra8_dfu_host_program = dfu_host_api.ra8_dfu_host_program;
    pub const ra8_dfu_launch_unverified = launch_api.ra8_dfu_launch_unverified;
    pub fn ra8_dfu_slot_base(which: u8) usize {
        return program_api.ra8_dfu_slot_base(@fromBackingInt(which));
    }
    pub fn ra8_dfu_other_slot(which: u8) u8 {
        return @backingInt(program_api.ra8_dfu_other_slot(@fromBackingInt(which)));
    }
    pub const ra8_dfu_read_header = program_api.ra8_dfu_read_header;
    pub const ra8_dfu_slot_valid = program_api.ra8_dfu_slot_valid;
    pub fn ra8_dfu_slot_seq(which: u8, out_seq: ?*u32) u16 {
        return program_api.ra8_dfu_slot_seq(@fromBackingInt(which), out_seq);
    }
    pub const ra8_dfu_set_bundle_hooks = program_api.ra8_dfu_set_bundle_hooks;
    pub fn ra8_dfu_program_prepare(target: u8) u16 {
        return program_api.ra8_dfu_program_prepare(@fromBackingInt(target));
    }
    pub fn ra8_dfu_program_image(target: u8, offset: u32, data: ?[*]const u8, len: u32) u16 {
        return program_api.ra8_dfu_program_image(@fromBackingInt(target), offset, data, len);
    }
    pub fn ra8_dfu_program_commit(target: u8, img_len: u32, seq: u32) u16 {
        return program_api.ra8_dfu_program_commit(@fromBackingInt(target), img_len, seq);
    }
    pub const ra8_dfu_program_verify = program_api.ra8_dfu_program_verify;
    pub const ra8_dfu_boot_state_valid = boot_state_api.ra8_dfu_boot_state_valid;
    pub const ra8_dfu_boot_state_prepare = boot_state_api.ra8_dfu_boot_state_prepare;
    pub const ra8_dfu_boot_state_pick = boot_state_api.ra8_dfu_boot_state_pick;
    pub const ra8_dfu_boot_state_read = boot_state_api.ra8_dfu_boot_state_read;
    pub const ra8_dfu_boot_state_write = boot_state_api.ra8_dfu_boot_state_write;
    pub const ra8_dfu_confirm = boot_state_api.ra8_dfu_confirm;
    pub const ra8_dfu_boot_state_erase_all = boot_state_api.ra8_dfu_boot_state_erase_all;
    pub const ra8_dfu_boot_decide_trial = boot_state_api.ra8_dfu_boot_decide_trial;
    pub const priv_dfu_boot_state_corrupt_copy = boot_state_api.testCorruptCopy;
    pub const priv_dfu_boot_state_reset_store = boot_state_api.testResetStore;
};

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
