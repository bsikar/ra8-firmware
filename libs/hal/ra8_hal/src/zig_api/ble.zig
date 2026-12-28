//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` BLE host-test loopback helpers.

const hal_common = @import("../hal_common.zig");
const ble_mod = @import("../internal/ble.zig");

pub const adv_data_max: u8 = ble_mod.adv_data_max;
pub const Config = ble_mod.Config;
pub const Transport = ble_mod.Transport;

pub inline fn ra8_ble_test_bind_loopback() u16 {
    const target = @import("../ble.zig").testBindLoopback;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_ble_test_reset_capture() void {
    const target = @import("../ble.zig").testResetCapture;
    target();
}
pub inline fn ra8_ble_test_inject_rx(_p0: ?[*]const u8, _p1: u16) void {
    const target = @import("../ble.zig").testInjectRx;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1));
}
pub inline fn ra8_ble_test_tx_capture(_p0: ?*u16) [*]const u8 {
    const target = @import("../ble.zig").testTxCapture;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet([*]const u8, target(hal_common.coerceArg(P[0].?, _p0)));
}
