//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig cross-reset crashlog unit (zero `export fn`, zero `extern fn`).
//! Preserves permanent `.noinit` linker section boundary on target builds.

const builtin = @import("builtin");

pub const crashlog = @import("fault_crashlog");
pub const record = @import("fault_record");

pub const on_target = builtin.target.os.tag == .freestanding;

const storage = if (on_target) struct {
    pub var cell: crashlog.Record linksection(".noinit") = undefined;
} else struct {
    pub var cell: crashlog.Record = .{};
};

const rec: *volatile crashlog.Record = &storage.cell;

pub const PersistFn = *const fn (decoded: *const volatile record.Last) void;
pub const PersistRegistrarFn = *const fn (hook: ?PersistFn) void;

pub var persist_registrar: ?PersistRegistrarFn = null;

fn persistCallback(decoded: *const volatile record.Last) void {
    crashlog.recordFault(rec, decoded);
}

pub fn install() void {
    if (persist_registrar) |reg| reg(&persistCallback);
}

pub fn recordFault(decoded: ?*const volatile record.Last) void {
    const snapshot = decoded orelse return;
    crashlog.recordFault(rec, snapshot);
}

pub fn peek(out: ?*crashlog.Record) bool {
    const slot = out orelse return false;
    return crashlog.peek(rec, slot);
}

pub fn claim() void {
    crashlog.claim(rec);
}

pub fn safeModeRequested() bool {
    return crashlog.safeModeRequested(rec);
}

pub fn testRecord() *volatile crashlog.Record {
    return rec;
}

pub fn testWipe() void {
    crashlog.wipe(rec);
}
