//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_devcfg` (zero `export fn` emissions).

pub const constants = @import("internal/root.zig");
pub const Body = constants.Body;
pub const Record = constants.Record;
pub const FactoryToken = constants.FactoryToken;

pub const flag_provisioned = constants.flag_provisioned;
pub const flag_vcom_valid = constants.flag_vcom_valid;
pub const flag_touch_valid = constants.flag_touch_valid;

pub const RawErr = u16;
pub const ReadFn = *const fn (offset: u32, dst: [*]u8, len: u32) callconv(.c) RawErr;
pub const WriteFn = *const fn (offset: u32, src: [*]const u8, len: u32) callconv(.c) RawErr;

pub const Store = extern struct {
    read: ?ReadFn = null,
    write: ?WriteFn = null,
};

pub const abi = struct {
    pub extern fn ra8_devcfg_load(store: ?*const Store) callconv(.c) RawErr;
    pub extern fn ra8_devcfg_get_vcom_mv(out_mv: ?*u16) callconv(.c) RawErr;
    pub extern fn ra8_devcfg_get_body(out_body: ?*?*const Body) callconv(.c) RawErr;
    pub extern fn ra8_devcfg_is_blank() callconv(.c) bool;
    pub extern fn ra8_devcfg_reset() callconv(.c) void;
    pub extern fn ra8_devcfg_get_provision_challenge(out_nonce: ?[*]u8) callconv(.c) RawErr;
    pub extern fn ra8_devcfg_provision(store: ?*const Store, rec: ?*const Record, token: ?*const FactoryToken) callconv(.c) RawErr;
    pub extern fn ra8_devcfg_default_store() callconv(.c) *const Store;
};
