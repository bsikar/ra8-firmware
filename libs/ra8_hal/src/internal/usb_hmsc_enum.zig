//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB host Mass Storage Class polled enumeration ladder (was ra8_usb_hmsc_enum.c).

const hc = @import("usb_host_ctrl.zig");
const hmsc = @import("usb_hmsc.zig");

pub const HmscState = hmsc.HmscState;
pub const HmscDevice = hmsc.HmscDevice;

pub const ok: u16 = 0;
pub const err_invalid_state: u16 = 0x104;
pub const err_hw_timeout: u16 = 0x203;
pub const err_hw_error: u16 = 0x204;

pub const vbus_settle_ms: u32 = 200;
pub const attach_to_ms: u32 = 2000;
pub const debounce_ms: u32 = 500;
pub const reset_hold_ms: u32 = 50;
pub const recovery_ms: u32 = 20;
pub const addr_settle_ms: u32 = 5;
pub const enum_tries: u8 = 8;
pub const no_reset_tries: u8 = 4;
pub const cfg_buf_len: usize = 128;
pub const attach_spin_limit: u32 = 50_000_000;
pub const dev_desc_len: u16 = 18;
pub const cfg_desc_len: u16 = 9;
pub const assigned_address: u8 = 1;

fn readDevDesc(ops: anytype, st: *const hmsc.HmscState, desc: [*]u8) u16 {
    const setup = hc.SetupPacket{
        .bm_request_type = 0x80,
        .b_request = 0x06,
        .w_value = 0x0100,
        .w_index = 0,
        .w_length = dev_desc_len,
    };
    var rx: u16 = 0;
    const err = ops.hostControlXfer(st.speed, &setup, desc, dev_desc_len, &rx);
    if (err != ok) {
        ops.errVal("enum: dev desc", err);
        return err;
    }
    if (rx != dev_desc_len) return err_hw_error;
    return ok;
}

fn hunt(ops: anytype, st: *const hmsc.HmscState, desc: [*]u8, out_addr: *u8) u16 {
    ops.delayMs(vbus_settle_ms);
    const t0 = ops.timeMs();
    var spin: u32 = 0;
    while (spin < attach_spin_limit) : (spin += 1) {
        if (ops.lineState(st.speed) != 0) break;
        if ((ops.timeMs() -% t0) > attach_to_ms) break;
    }
    ops.delayMs(debounce_ms);

    var err: u16 = err_hw_timeout;
    var attempt: u8 = 0;
    while (attempt < enum_tries) : (attempt += 1) {
        if (attempt >= no_reset_tries) {
            _ = ops.hostBusReset(st.speed, true);
            ops.delayMs(reset_hold_ms);
            _ = ops.hostBusReset(st.speed, false);
        }
        _ = ops.hostSetUact(st.speed, true);
        ops.delayMs(recovery_ms);
        const addr: u8 = attempt & 0x03;
        _ = ops.hostSetTarget(st.speed, addr);
        err = readDevDesc(ops, st, desc);
        if (err == ok) {
            out_addr.* = addr;
            return ok;
        }
    }
    return err;
}

fn assignAddr(ops: anytype, st: *const hmsc.HmscState, dev_addr: *u8) u16 {
    if (dev_addr.* != 0) return ok;
    const setup = hc.SetupPacket{
        .bm_request_type = 0x00,
        .b_request = 0x05,
        .w_value = assigned_address,
        .w_index = 0,
        .w_length = 0,
    };
    var err = ops.hostControlXfer(st.speed, &setup, null, 0, null);
    if (err != ok) {
        ops.errVal("enum: set address", err);
        return err;
    }
    ops.delayMs(addr_settle_ms);
    err = ops.hostSetTarget(st.speed, assigned_address);
    if (err != ok) {
        ops.errVal("enum: set target", err);
        return err;
    }
    dev_addr.* = assigned_address;
    return ok;
}

fn noteEndpoint(st: *hmsc.HmscState, d: [*]const u8) void {
    if ((d[3] & 0x03) != 0x02) return;
    const ea = d[2];
    const mps: u16 = @as(u16, d[4]) | (@as(u16, d[5]) << 8);
    if ((ea & 0x80) != 0) {
        if (st.device.bulk_in_ep == 0) {
            st.device.bulk_in_ep = ea & 0x0F;
            st.device.bulk_in_max_packet = mps;
        }
    } else {
        if (st.device.bulk_out_ep == 0) {
            st.device.bulk_out_ep = ea & 0x0F;
            st.device.bulk_out_max_packet = mps;
        }
    }
}

fn walkCfg(st: *hmsc.HmscState, cfg: [*]const u8, len: u16) u16 {
    var off: u16 = 0;
    var in_msc = false;
    while (off < len) {
        const dlen = cfg[off];
        if (dlen == 0) break;
        const dtype = cfg[off + 1];
        if (dtype == 0x04) {
            in_msc = (cfg[off + 5] == 0x08 and cfg[off + 6] == 0x06 and cfg[off + 7] == 0x50);
            if (in_msc) st.device.interface_number = cfg[off + 2];
        } else if (dtype == 0x05 and in_msc) {
            noteEndpoint(st, cfg + off);
        }
        off +%= dlen;
    }
    if (st.device.bulk_in_ep == 0 or st.device.bulk_out_ep == 0) return err_hw_error;
    return ok;
}

fn readConfig(ops: anytype, st: *hmsc.HmscState, out_cfg_value: *u8) u16 {
    var cfg: [cfg_buf_len]u8 = @splat(0);
    var rx: u16 = 0;
    var setup = hc.SetupPacket{
        .bm_request_type = 0x80,
        .b_request = 0x06,
        .w_value = 0x0200,
        .w_index = 0,
        .w_length = cfg_desc_len,
    };
    var err = ops.hostControlXfer(st.speed, &setup, &cfg, cfg_desc_len, &rx);
    if (err != ok) {
        ops.errVal("enum: cfg header", err);
        return err;
    }
    var total: u16 = @as(u16, cfg[2]) | (@as(u16, cfg[3]) << 8);
    if (total > cfg_buf_len) total = cfg_buf_len;
    out_cfg_value.* = cfg[5];
    setup.w_length = total;
    err = ops.hostControlXfer(st.speed, &setup, &cfg, total, &rx);
    if (err != ok) {
        ops.errVal("enum: cfg full", err);
        return err;
    }
    return walkCfg(st, &cfg, rx);
}

fn configure(ops: anytype, st: *hmsc.HmscState, dev_addr: u8, cfg_value: u8) u16 {
    const set_cfg = hc.SetupPacket{
        .bm_request_type = 0x00,
        .b_request = 0x09,
        .w_value = cfg_value,
        .w_index = 0,
        .w_length = 0,
    };
    var err = ops.hostControlXfer(st.speed, &set_cfg, null, 0, null);
    if (err != ok) {
        ops.errVal("enum: set config", err);
        return err;
    }
    const get_lun = hc.SetupPacket{
        .bm_request_type = 0xA1,
        .b_request = 0xFE,
        .w_value = 0,
        .w_index = st.device.interface_number,
        .w_length = 1,
    };
    var lun: [1]u8 = .{0};
    var lun_rx: u16 = 0;
    const lun_err = ops.hostControlXfer(st.speed, &get_lun, &lun, 1, &lun_rx);
    st.device.max_lun = if (lun_err == ok and lun_rx == 1) lun[0] else 0;

    err = ops.hostPipeSetup(st.speed, hmsc.pipe_bulk_in, dev_addr, st.device.bulk_in_ep, true, st.device.bulk_in_max_packet);
    if (err != ok) {
        ops.errVal("enum: pipe in", err);
        return err;
    }
    return ops.hostPipeSetup(st.speed, hmsc.pipe_bulk_out, dev_addr, st.device.bulk_out_ep, false, st.device.bulk_out_max_packet);
}

pub fn enumerate(ops: anytype, st: *hmsc.HmscState, out_device: ?*hmsc.HmscDevice) u16 {
    if (!st.initialized) return err_invalid_state;
    st.attached = false;
    st.device = .{};

    var desc: [dev_desc_len]u8 = @splat(0);
    var dev_addr: u8 = 0;
    var err = hunt(ops, st, &desc, &dev_addr);
    if (err != ok) {
        ops.errVal("enumerate: hunt", err);
        return err;
    }
    st.device.vendor_id = @as(u16, desc[8]) | (@as(u16, desc[9]) << 8);
    st.device.product_id = @as(u16, desc[10]) | (@as(u16, desc[11]) << 8);

    err = assignAddr(ops, st, &dev_addr);
    if (err != ok) {
        ops.errVal("enumerate: address", err);
        return err;
    }
    var cfg_value: u8 = 0;
    err = readConfig(ops, st, &cfg_value);
    if (err != ok) {
        ops.errVal("enumerate: config", err);
        return err;
    }
    err = configure(ops, st, dev_addr, cfg_value);
    if (err != ok) {
        ops.errVal("enumerate: configure", err);
        return err;
    }

    st.device.device_address = dev_addr;
    st.attached = true;
    if (st.attach_cb) |cb| cb(st.attach_ctx, &st.device);
    if (out_device) |out| out.* = st.device;
    return ok;
}
