//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary W5A->W5C C-ABI exports for `ra8_rot_launch`.
//!
//! Required only while `examples/ek_ra8d2/dfu_bootloader/src/main.zig` and
//! `examples/ek_ra8d2/secure_boot_hil/src/main.zig` still declare
//! `extern fn ra8_dfu_launch` / `extern fn ra8_dfu_launch_trial`.
//!
//! W5C removal: wire `ra8_rot_launch` module import into those two examples,
//! switch them to `ra8_rot_launch.launch` / `ra8_rot_launch.launchTrial`, add
//! `ra8_rot_launch` to `build/archives.zig` `archive_free_libs`, and delete
//! this file.

const gate_api = @import("launch_gate_api");

export fn ra8_dfu_launch(src: usize, img_len: u32, entry: u32) void {
    gate_api.launch(src, img_len, entry);
}

export fn ra8_dfu_launch_trial(src: usize, img_len: u32, entry: u32) void {
    gate_api.launchTrial(src, img_len, entry);
}
