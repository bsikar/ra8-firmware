//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `fw_core` log sinks used by `ra8_devcfg`
//! standalone unit tests (replaces link-time `export fn ra8_log_emit_*`).

pub const log = struct {
    pub fn emitError(_: [*:0]const u8, _: [*:0]const u8) void {}
    pub fn emitWarn(_: [*:0]const u8, _: [*:0]const u8) void {}
    pub fn emitErrorVal(_: [*:0]const u8, _: [*:0]const u8, _: u32) void {}
};
