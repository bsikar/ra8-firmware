//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_devcfg demo: RAM-store commit/resolve round trip plus read-only probe.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_state: u16 = 0x104;
const k_ra8_err_invalid_size: u16 = 0x105;

const k_uart_chan: u8 = 8;
const k_console_baud: u32 = 115_200;
const k_medium_bytes: usize = 448;
const k_blank_byte: u8 = 0xFF;
const k_vcom_mv: u16 = 2300;
const k_hw_rev: u16 = 2;
const k_fixture_id: u16 = 7;
const k_mfg_date: u32 = 20260916;
const k_key_id: u32 = 0x5A5A_0001;
const k_cal_seed: u32 = 0x11;
const k_cal_step: u32 = 3;

const k_flag_provisioned: u32 = 0x0000_0001;
const k_flag_vcom_valid: u32 = 0x0000_0002;
const k_flag_touch_valid: u32 = 0x0000_0004;
const k_schema_ver: u16 = 1;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const IoStream = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const DevcfgBody = extern struct {
    serial: [16]u8 = @splat(0),
    panel_serial: [12]u8 = @splat(0),
    panel_lut_id: [8]u8 = @splat(0),
    touch_cal: [36]u8 = @splat(0),
    mfg_date: u32 = 0,
    device_key_id: u32 = 0,
    hw_rev: u16 = 0,
    fixture_id: u16 = 0,
    panel_vcom_mv: u16 = 0,
};

const DevcfgRecord = extern struct {
    body: DevcfgBody = .{},
    flags: u32 = 0,
    seq: u32 = 0,
    schema_version: u16 = 0,
};

const DevcfgReadFn = *const fn (u32, [*]u8, u32) callconv(.c) u16;
const DevcfgWriteFn = *const fn (u32, [*]const u8, u32) callconv(.c) u16;

const DevcfgStore = extern struct {
    read: DevcfgReadFn,
    write: DevcfgWriteFn,
};

const DevcfgFactoryToken = extern struct {
    magic: u32 = 0,
    version: u16 = 0,
    reserved: u16 = 0,
    flags: u32 = 0,
    nonce: [16]u8 = @splat(0),
    serial: [16]u8 = @splat(0),
    payload_hash: [32]u8 = @splat(0),
    signature: [64]u8 = @splat(0),
};

comptime {
    if (@sizeOf(DevcfgFactoryToken) != 140) {
        @compileError("DevcfgFactoryToken must match 140-byte C ABI");
    }
}

extern fn ra8_log_init() void;
extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32;
extern fn ra8_board_console_stream(out: *IoStream) u32;
extern fn ra8_io_log_attach(s: *IoStream) u16;
extern fn ra8_io_stream_puts(s: *IoStream, str: [*:0]const u8) u16;
extern fn ra8_io_stream_put_u32(s: *IoStream, value: u32) u16;
extern fn ra8_sci_flush(channel: u8) u16;

extern fn ra8_devcfg_reset() void;
extern fn ra8_devcfg_load(store: *const DevcfgStore) u16;
extern fn ra8_devcfg_is_blank() bool;
extern fn ra8_devcfg_get_vcom_mv(out_mv: *u16) u16;
extern fn ra8_devcfg_get_body(out_body: *?*const DevcfgBody) u16;
extern fn ra8_devcfg_default_store() *const DevcfgStore;
extern fn ra8_devcfg_get_provision_challenge(out_nonce: *[16]u8) u16;
extern fn ra8_devcfg_set_token_pubkey_for_test(pubkey_32: [*]const u8) void;
extern fn ra8_devcfg_build_token(
    rec: *const DevcfgRecord,
    nonce: *const [16]u8,
    secret_key: *const [64]u8,
    out_token: *DevcfgFactoryToken,
) u16;
extern fn ra8_devcfg_provision(
    store: *const DevcfgStore,
    rec: *const DevcfgRecord,
    token: *const DevcfgFactoryToken,
) u16;

var s_medium: [k_medium_bytes]u8 = @splat(0);
var s_uart: IoStream = .{};

fn print(text: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
}

fn mediumRead(offset: u32, dst: [*]u8, len: u32) callconv(.c) u16 {
    if (offset > k_medium_bytes or len > (k_medium_bytes - offset)) {
        return k_ra8_err_invalid_size;
    }
    @memcpy(dst[0..len], s_medium[offset .. offset + len]);
    return k_ra8_ok;
}

fn mediumWrite(offset: u32, src: [*]const u8, len: u32) callconv(.c) u16 {
    if (offset > k_medium_bytes or len > (k_medium_bytes - offset)) {
        return k_ra8_err_invalid_size;
    }
    @memcpy(s_medium[offset .. offset + len], src[0..len]);
    return k_ra8_ok;
}

const s_ram_store = DevcfgStore{
    .read = mediumRead,
    .write = mediumWrite,
};

fn makeRecord() DevcfgRecord {
    var rec = DevcfgRecord{};
    const serial = "RA8D2-DEMO-0001";
    const panel = "PANEL-0001";
    const lut = "M641";
    @memcpy(rec.body.serial[0..serial.len], serial);
    @memcpy(rec.body.panel_serial[0..panel.len], panel);
    @memcpy(rec.body.panel_lut_id[0..lut.len], lut);
    for (&rec.body.touch_cal, 0..) |*slot, i| {
        slot.* = @truncate(k_cal_seed + (@as(u32, @intCast(i)) * k_cal_step));
    }
    rec.body.mfg_date = k_mfg_date;
    rec.body.device_key_id = k_key_id;
    rec.body.hw_rev = k_hw_rev;
    rec.body.fixture_id = k_fixture_id;
    rec.body.panel_vcom_mv = k_vcom_mv;
    rec.flags = k_flag_provisioned | k_flag_vcom_valid | k_flag_touch_valid;
    rec.schema_version = k_schema_ver;
    return rec;
}

const s_demo_seed: [64]u8 = @as([32]u8, @splat(0x24)) ++ @as([32]u8, @splat(0));
const s_demo_pubkey = [32]u8{
    0x58, 0x93, 0x66, 0x04, 0xab, 0xda, 0x11, 0x2b,
    0xc9, 0x49, 0x33, 0x56, 0x9c, 0x82, 0xf8, 0xd0,
    0xcc, 0x0d, 0xdf, 0x92, 0xa3, 0xf8, 0x32, 0x9f,
    0x2f, 0x44, 0x8f, 0x7f, 0x48, 0x4a, 0x59, 0x4c,
};

fn roundTrip() u16 {
    @memset(&s_medium, k_blank_byte);
    ra8_devcfg_reset();
    _ = ra8_devcfg_load(&s_ram_store);
    if (!ra8_devcfg_is_blank()) return k_ra8_err_invalid_state;

    var refused_mv: u16 = 0;
    if (ra8_devcfg_get_vcom_mv(&refused_mv) == k_ra8_ok) return k_ra8_err_invalid_state;

    const rec = makeRecord();
    var nonce: [16]u8 = @splat(0);
    if (ra8_devcfg_get_provision_challenge(&nonce) != k_ra8_ok) return k_ra8_err_invalid_state;

    ra8_devcfg_set_token_pubkey_for_test(&s_demo_pubkey);

    var tok = DevcfgFactoryToken{};
    if (ra8_devcfg_build_token(&rec, &nonce, &s_demo_seed, &tok) != k_ra8_ok) {
        return k_ra8_err_invalid_state;
    }
    const prov_err = ra8_devcfg_provision(&s_ram_store, &rec, &tok);
    if (prov_err != k_ra8_ok) return prov_err;

    if (ra8_devcfg_provision(&s_ram_store, &rec, &tok) == k_ra8_ok) return k_ra8_err_invalid_state;
    if (ra8_devcfg_get_provision_challenge(&nonce) == k_ra8_ok) return k_ra8_err_invalid_state;

    ra8_devcfg_reset();
    const load_err = ra8_devcfg_load(&s_ram_store);
    if (load_err != k_ra8_ok) return load_err;
    if (ra8_devcfg_is_blank()) return k_ra8_err_invalid_state;

    var vcom_mv: u16 = 0;
    const vcom_err = ra8_devcfg_get_vcom_mv(&vcom_mv);
    if (vcom_err != k_ra8_ok) return vcom_err;

    var body_ptr: ?*const DevcfgBody = null;
    const body_err = ra8_devcfg_get_body(&body_ptr);
    if (body_err != k_ra8_ok) return body_err;
    const body = body_ptr orelse return k_ra8_err_invalid_state;

    if (vcom_mv != k_vcom_mv or
        !std.mem.eql(u8, &body.touch_cal, &rec.body.touch_cal) or
        !std.mem.eql(u8, &body.serial, &rec.body.serial) or
        body.device_key_id != k_key_id)
    {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn probeUnit() void {
    ra8_devcfg_reset();
    const store = ra8_devcfg_default_store();
    _ = ra8_devcfg_load(store);
    if (ra8_devcfg_is_blank()) {
        print("devcfg_record_demo: unit UNPROVISIONED (read-only probe)\r\n");
        return;
    }
    var unit_mv: u16 = 0;
    if (ra8_devcfg_get_vcom_mv(&unit_mv) == k_ra8_ok) {
        print("devcfg_record_demo: unit provisioned, vcom ");
        _ = ra8_io_stream_put_u32(&s_uart, unit_mv);
        print(" mV\r\n");
        return;
    }
    print("devcfg_record_demo: unit provisioned, vcom not valid\r\n");
}

pub export fn main() void {
    ra8_log_init();
    const bringup_cfg = BringupCfg{ .console_baud = k_console_baud };
    var bringup_out = BringupOut{};
    const bringup_err = ra8_board_bringup(&bringup_cfg, &bringup_out);
    _ = ra8_board_console_stream(&s_uart);
    _ = ra8_io_log_attach(&s_uart);
    print("devcfg_record_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        print("devcfg_record_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(k_uart_chan);
        while (true) {}
    }

    if (roundTrip() == k_ra8_ok) {
        print("devcfg_record_demo: record round trip PASS\r\n");
    } else {
        print("devcfg_record_demo: record round trip FAIL\r\n");
    }
    probeUnit();

    _ = ra8_sci_flush(k_uart_chan);
    while (true) {}
}
