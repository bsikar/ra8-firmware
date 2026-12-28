//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary W5A HAL symbol fallback for `ra8_ble_host` (to be deleted in W5C
//! once `build/workspace/ra8_pkgs.zig` wires `ra8_hal` directly into `ra8_ble_host`).

const hci_c6 = @import("ble_hci_c6link.zig");
const hci_ra8 = @import("ble_hci_ra8_ble.zig");
const abi = @import("nimble_abi_types.zig");

fn sym(comptime Fn: type, comptime name: []const u8) Fn {
    return @extern(Fn, .{ .name = name });
}

pub fn bleRxPush(h4_pkt: ?[*]const u8, len: u16) u16 {
    return sym(*const fn (?[*]const u8, u16) callconv(.c) u16, "ra8_ble_rx_push")(h4_pkt, len);
}

pub fn bleBindTransport(transport: *const hci_c6.BleTransport) u16 {
    return sym(*const fn (*const hci_c6.BleTransport) callconv(.c) u16, "ra8_ble_bind_transport")(transport);
}

pub fn bleUnbindTransport() u16 {
    return sym(*const fn () callconv(.c) u16, "ra8_ble_unbind_transport")();
}

pub fn bleAttachEventHandler(fn_ptr: ?hci_ra8.EventFn, ctx: ?*anyopaque) abi.Ra8Err {
    return sym(*const fn (?hci_ra8.EventFn, ?*anyopaque) callconv(.c) abi.Ra8Err, "ra8_ble_attach_event_handler")(fn_ptr, ctx);
}

pub fn bleAttachAclHandler(fn_ptr: ?hci_ra8.AclFn, ctx: ?*anyopaque) abi.Ra8Err {
    return sym(*const fn (?hci_ra8.AclFn, ?*anyopaque) callconv(.c) abi.Ra8Err, "ra8_ble_attach_acl_handler")(fn_ptr, ctx);
}

pub fn bleDispatch() abi.Ra8Err {
    return sym(*const fn () callconv(.c) abi.Ra8Err, "ra8_ble_dispatch")();
}

pub fn bleHciSendCommand(opcode: u16, params: ?[*]const u8, params_len: u8) abi.Ra8Err {
    return sym(*const fn (u16, ?[*]const u8, u8) callconv(.c) abi.Ra8Err, "ra8_ble_hci_send_command")(opcode, params, params_len);
}

pub fn bleHciSendAclData(handle: u16, payload: ?[*]const u8, len: u16) abi.Ra8Err {
    return sym(*const fn (u16, ?[*]const u8, u16) callconv(.c) abi.Ra8Err, "ra8_ble_hci_send_acl_data")(handle, payload, len);
}
