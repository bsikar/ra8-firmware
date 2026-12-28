//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `fw_core.log.emitError` in the LSM6DSO tests:
//! counts the calls and keeps the last message pointer for the tests to read back.

var log_count: u32 = 0;
var log_last: [*:0]const u8 = "";

pub const log = struct {
    pub fn emitError(tag_text: [*:0]const u8, message_text: [*:0]const u8) void {
        _ = tag_text;
        log_count += 1;
        log_last = message_text;
    }
};

pub fn reset() void {
    log_count = 0;
    log_last = "";
}

pub fn count() u32 {
    return log_count;
}

pub fn last() [*:0]const u8 {
    return log_last;
}
