//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_devcfg demo: RAM-store commit/resolve round trip plus read-only probe.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const devcfg = @import("ra8_devcfg");

pub const panic = std.debug.no_panic;

const uart_chan: u8 = 8;
const console_baud_val: u32 = 115_200;
const medium_bytes: usize = 448;
const blank_byte: u8 = 0xFF;
const vcom_mv_val: u16 = 2300;
const hw_rev_val: u16 = 2;
const fixture_id_val: u16 = 7;
const mfg_date_val: u32 = 20260916;
const key_id: u32 = 0x5A5A_0001;
const cal_seed: u32 = 0x11;
const cal_step: u32 = 3;

const schema_ver: u16 = 1;

comptime {
    if (@sizeOf(devcfg.FactoryToken) != 140) {
        @compileError("DevcfgFactoryToken must match 140-byte extern ABI");
    }
}

var medium: [medium_bytes]u8 = @splat(0);
var uart: board.console_stream.IoStream = .{};

fn uartStream() *io.Stream {
    return @ptrCast(&uart);
}

fn print(text: [:0]const u8) void {
    _ = io.abi.ra8_io_stream_puts(uartStream(), text.ptr);
}

fn mediumRead(offset: u32, dst: [*]u8, len: u32) u16 {
    if (offset > medium_bytes or len > (medium_bytes - offset)) {
        return core.err.invalid_size;
    }
    @memcpy(dst[0..len], medium[offset .. offset + len]);
    return core.err.ok;
}

fn mediumWrite(offset: u32, src: [*]const u8, len: u32) u16 {
    if (offset > medium_bytes or len > (medium_bytes - offset)) {
        return core.err.invalid_size;
    }
    @memcpy(medium[offset .. offset + len], src[0..len]);
    return core.err.ok;
}

const ram_store = devcfg.Store{
    .read = mediumRead,
    .write = mediumWrite,
};

fn makeRecord() devcfg.Record {
    var rec = devcfg.Record{};
    const serial = "RA8D2-DEMO-0001";
    const panel = "PANEL-0001";
    const lut = "M641";
    @memcpy(rec.body.serial[0..serial.len], serial);
    @memcpy(rec.body.panel_serial[0..panel.len], panel);
    @memcpy(rec.body.panel_lut_id[0..lut.len], lut);
    for (&rec.body.touch_cal, 0..) |*slot, i| {
        slot.* = @truncate(cal_seed + (@as(u32, @intCast(i)) * cal_step));
    }
    rec.body.mfg_date = mfg_date_val;
    rec.body.device_key_id = key_id;
    rec.body.hw_rev = hw_rev_val;
    rec.body.fixture_id = fixture_id_val;
    rec.body.panel_vcom_mv = vcom_mv_val;
    rec.flags = devcfg.flag_provisioned | devcfg.flag_vcom_valid | devcfg.flag_touch_valid;
    rec.schema_version = schema_ver;
    return rec;
}

const demo_seed: [64]u8 = @as([32]u8, @splat(0x24)) ++ @as([32]u8, @splat(0));
const demo_pubkey = [32]u8{
    0x58, 0x93, 0x66, 0x04, 0xab, 0xda, 0x11, 0x2b,
    0xc9, 0x49, 0x33, 0x56, 0x9c, 0x82, 0xf8, 0xd0,
    0xcc, 0x0d, 0xdf, 0x92, 0xa3, 0xf8, 0x32, 0x9f,
    0x2f, 0x44, 0x8f, 0x7f, 0x48, 0x4a, 0x59, 0x4c,
};

var demo_prng_state: u64 = 0x9E37_79B9_7F4A_7C15;

fn demoEntropy(out: [*]u8, len: u32) devcfg.RawErr {
    var i: usize = 0;
    while (i < len) : (i += 1) {
        demo_prng_state +%= 0x9E37_79B9_7F4A_7C15;
        var z = demo_prng_state;
        z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9;
        z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB;
        z ^= z >> 31;
        out[i] = @truncate(z);
    }
    return core.err.ok;
}

fn roundTrip() u16 {
    devcfg.devcfg.setEntropyFn(demoEntropy);
    defer devcfg.devcfg.setEntropyFn(null);
    @memset(&medium, blank_byte);
    devcfg.abi.ra8_devcfg_reset();
    _ = devcfg.abi.ra8_devcfg_load(&ram_store);
    if (!devcfg.abi.ra8_devcfg_is_blank()) return core.err.invalid_state;

    var refused_mv: u16 = 0;
    if (devcfg.abi.ra8_devcfg_get_vcom_mv(&refused_mv) == core.err.ok) return core.err.invalid_state;

    const rec = makeRecord();
    var nonce: [16]u8 = @splat(0);
    if (devcfg.abi.ra8_devcfg_get_provision_challenge(&nonce) != core.err.ok) return core.err.invalid_state;

    devcfg.ra8_devcfg_set_token_pubkey_for_test(&demo_pubkey);

    var tok = devcfg.FactoryToken{};
    if (devcfg.ra8_devcfg_build_token(&rec, &nonce, &demo_seed, &tok) != core.err.ok) {
        return core.err.invalid_state;
    }
    const prov_err = devcfg.abi.ra8_devcfg_provision(&ram_store, &rec, &tok);
    if (prov_err != core.err.ok) return prov_err;

    if (devcfg.abi.ra8_devcfg_provision(&ram_store, &rec, &tok) == core.err.ok) return core.err.invalid_state;
    if (devcfg.abi.ra8_devcfg_get_provision_challenge(&nonce) == core.err.ok) return core.err.invalid_state;

    devcfg.abi.ra8_devcfg_reset();
    const load_err = devcfg.abi.ra8_devcfg_load(&ram_store);
    if (load_err != core.err.ok) return load_err;
    if (devcfg.abi.ra8_devcfg_is_blank()) return core.err.invalid_state;

    var vcom_mv: u16 = 0;
    const vcom_err = devcfg.abi.ra8_devcfg_get_vcom_mv(&vcom_mv);
    if (vcom_err != core.err.ok) return vcom_err;

    var body_ptr: ?*const devcfg.Body = null;
    const body_err = devcfg.abi.ra8_devcfg_get_body(&body_ptr);
    if (body_err != core.err.ok) return body_err;
    const body = body_ptr orelse return core.err.invalid_state;

    if (vcom_mv != vcom_mv_val or
        !std.mem.eql(u8, &body.touch_cal, &rec.body.touch_cal) or
        !std.mem.eql(u8, &body.serial, &rec.body.serial) or
        body.device_key_id != key_id)
    {
        return core.err.invalid_state;
    }
    return core.err.ok;
}

fn probeUnit() void {
    devcfg.abi.ra8_devcfg_reset();
    const store = devcfg.abi.ra8_devcfg_default_store();
    _ = devcfg.abi.ra8_devcfg_load(store);
    if (devcfg.abi.ra8_devcfg_is_blank()) {
        print("devcfg_record_demo: unit UNPROVISIONED (read-only probe)\r\n");
        return;
    }
    var unit_mv: u16 = 0;
    if (devcfg.abi.ra8_devcfg_get_vcom_mv(&unit_mv) == core.err.ok) {
        print("devcfg_record_demo: unit provisioned, vcom ");
        _ = io.abi.ra8_io_stream_put_u32(uartStream(), unit_mv);
        print(" mV\r\n");
        return;
    }
    print("devcfg_record_demo: unit provisioned, vcom not valid\r\n");
}

pub fn main() void {
    core.log.init();
    const bringup_cfg = board.bringup.Cfg{ .console_baud = console_baud_val };
    var bringup_out = board.bringup.Rates{};
    const bringup_err = board.bringup.run(&bringup_cfg, &bringup_out);
    _ = board.console_stream.open(&uart);
    _ = io.abi.ra8_io_log_attach(uartStream());
    print("devcfg_record_demo: boot\r\n");
    if (bringup_err != core.err.ok) {
        print("devcfg_record_demo: bringup FAIL\r\n");
        _ = hal.abi.ra8_sci_flush(uart_chan);
        while (true) {}
    }

    if (roundTrip() == core.err.ok) {
        print("devcfg_record_demo: record round trip PASS\r\n");
    } else {
        print("devcfg_record_demo: record round trip FAIL\r\n");
    }
    probeUnit();

    _ = hal.abi.ra8_sci_flush(uart_chan);
    while (true) {}
}
