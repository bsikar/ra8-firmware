//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared pure-Zig NimBLE ABI types and constants used by `runtime`,
//! `ble_hci_ra8_ble`, and `nimble_npl_threadx`.

const fw_core = @import("fw_core");
const tx = @import("tx_types");
const types = @import("types.zig");

pub const Ra8Err = u16;
pub const ok: Ra8Err = fw_core.err.ok;
pub const not_initialized: Ra8Err = fw_core.err.not_initialized;

/// NimBLE C-ABI compatibility status (`0` = success, `-1` = failure).
pub const NimbleStatus = i32;
pub const nimble_ok: NimbleStatus = 0;
pub const nimble_err: NimbleStatus = -1;

/// Translate a typed `BleError!void` result at NimBLE C-ABI boundaries.
pub inline fn toNimbleStatus(res: types.BleError!void) NimbleStatus {
    res catch return nimble_err;
    return nimble_ok;
}

pub const evt_buf_max: usize = 257;
pub const acl_buf_max: usize = 255;

pub const OsMbufPkthdr = extern struct {
    omp_len: u16 = 0,
    omp_flags: u16 = 0,
};

pub const OsMbuf = extern struct {
    om_data: ?[*]u8 = null,
    om_flags: u16 = 0,
    om_pkthdr_len: u8 = 0,
    om_len: u16 = 0,
    om_omp: ?*OsMbufPkthdr = null,
    om_next: ?*OsMbuf = null,
    om_databuf: ?[*]u8 = null,
};

pub const BleNplTime = u32;
pub const BleNplStime = i32;
pub const BleNplError = u32;

pub const npl_ok: BleNplError = 0;
pub const npl_invalid_param: BleNplError = 3;
pub const npl_timeout: BleNplError = 6;
pub const npl_error: BleNplError = 7;

pub const npl_time_forever: BleNplTime = 0xFFFFFFFF;
pub const npl_eventq_depth: u32 = 64;

pub const BleNplEventFn = *const fn (?*BleNplEvent) void;

pub const BleNplEvent = extern struct {
    queued: u8 = 0,
    @"fn": ?BleNplEventFn = null,
    arg: ?*anyopaque = null,
};

pub const BleNplEventq = extern struct {
    q: tx.TxQueue = .{},
    storage: [256]u8 = @splat(0),
};

pub const BleNplCallout = extern struct {
    handle: tx.TxTimer = .{},
    evq: ?*BleNplEventq = null,
    ev: BleNplEvent = .{},
    ticks: BleNplTime = 0,
    initialized: u8 = 0,
};

pub const BleNplMutex = extern struct {
    handle: tx.TxMutex = .{},
};

pub const BleNplSem = extern struct {
    handle: tx.TxSemaphore = .{},
};
