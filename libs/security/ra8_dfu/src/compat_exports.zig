//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary W5A->W5C test-hook compatibility aliases for `ra8_dfu`:
//! - `boot_program.priv_dfu_write_secure` for untouched `tests/misc/tests/ra8_dfu_program.zig`
//! - `abi.priv_dfu_boot_state_corrupt_copy` and `abi.priv_dfu_boot_state_reset_store`
//!   for untouched `tests/support/zig/misc_part1_api.zig`
//!
//! W5C removal: after W5B retires `tests/support/zig/misc_part1_api.zig` and
//! updates `tests/misc/tests/ra8_dfu_program.zig` to call `testWriteSecure`,
//! inline clean `abi` aliases back into `src/ra8_dfu.zig` and delete this file.

pub const boot_program = struct {
    const program_api = @import("program");
    pub const priv_dfu_write_secure = program_api.testWriteSecure;
};

pub const abi = struct {
    const dfu_boot_api = @import("dfu_boot");
    const dfu_host_api = @import("dfu_host");
    const launch_api = @import("launch");
    const program_api = @import("program");
    const boot_state_api = @import("boot_state");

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
    pub fn ra8_dfu_program_prepare(inactive: u8) u16 {
        return program_api.ra8_dfu_program_prepare(@fromBackingInt(inactive));
    }
    pub fn ra8_dfu_program_image(inactive: u8, img_offset: u32, data: ?[*]const u8, len: u32) u16 {
        return program_api.ra8_dfu_program_image(@fromBackingInt(inactive), img_offset, data, len);
    }
    pub fn ra8_dfu_program_commit(inactive: u8, img_offset: u32, seq: u32) u16 {
        return program_api.ra8_dfu_program_commit(@fromBackingInt(inactive), img_offset, seq);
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
    pub const testCorruptCopy = boot_state_api.testCorruptCopy;
    pub const testResetStore = boot_state_api.testResetStore;
    pub const priv_dfu_boot_state_corrupt_copy = boot_state_api.testCorruptCopy;
    pub const priv_dfu_boot_state_reset_store = boot_state_api.testResetStore;
};
