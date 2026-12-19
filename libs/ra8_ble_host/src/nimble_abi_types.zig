//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared pure-Zig NimBLE C-ABI types and constants used by `nimble_compat`,
//! `ble_hci_ra8_ble`, and `nimble_npl_threadx`.

const tx = @import("tx_types.zig");

pub const ra8_err_t = u16;
pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_err_not_initialized: ra8_err_t = 0x10F;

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
pub const BleNplError = c_uint;

pub const npl_ok: BleNplError = 0;
pub const npl_invalid_param: BleNplError = 3;
pub const npl_timeout: BleNplError = 6;
pub const npl_error: BleNplError = 7;

pub const npl_time_forever: BleNplTime = 0xFFFFFFFF;
pub const npl_eventq_depth: u32 = 64;

pub const BleNplEventFn = *const fn (?*BleNplEvent) callconv(.c) void;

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
