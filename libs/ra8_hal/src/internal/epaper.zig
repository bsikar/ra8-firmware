//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! IT8951 I80-over-SPI e-paper controller logic (INV-VCOM-1, busy/LUT polls).
//! Parameterized over `hw`; C ABI exports live in `epaper_abi.zig`.

const common = struct {
    pub const k_ra8_ok: u16 = 0;
    pub const k_ra8_err_invalid_arg: u16 = 0x103;
    pub const k_ra8_err_invalid_state: u16 = 0x104;
    pub const k_ra8_err_invalid_size: u16 = 0x105;
    pub const k_ra8_err_not_supported: u16 = 0x107;
    pub const k_ra8_err_hw_timeout: u16 = 0x203;
    pub const k_ra8_err_validation_failed: u16 = 0x501;
    pub const k_ra8_err_null_ptr: u16 = 0x504;
};
pub const geom = @import("epaper_geom.zig");
pub const devinfo = @import("epaper_devinfo.zig");

pub const preamble_cmd: u16 = 0x6000;
pub const preamble_wr: u16 = 0x0000;
pub const preamble_rd: u16 = 0x1000;

pub const cmd_sys_run: u16 = 0x0001;
pub const cmd_sleep: u16 = 0x0003;
pub const cmd_reg_rd: u16 = 0x0010;
pub const cmd_reg_wr: u16 = 0x0011;
pub const cmd_ld_img_area: u16 = 0x0021;
pub const cmd_ld_img_end: u16 = 0x0022;
pub const cmd_dpy_area: u16 = 0x0034;
pub const cmd_vcom: u16 = 0x0039;
pub const cmd_get_dev_info: u16 = 0x0302;

pub const vcom_get: u16 = 0x0000;
pub const vcom_set: u16 = 0x0001;

pub const reg_lisar_lo: u16 = 0x0208;
pub const reg_lisar_hi: u16 = 0x020A;
pub const reg_lutafsr: u16 = 0x1224;

pub const busy_poll_max: u32 = 200_000;
pub const lut_poll_max: u32 = 200_000;
pub const reset_pulse_ms: u32 = 10;
pub const status_unset: u16 = 0xFFFF;
pub const dummy_tx: u8 = 0xFF;
pub const white_pad: u16 = 0x00FF;

pub const port0_base: usize = 0x4040_0000;
pub const port_stride: usize = 0x20;
pub const off_pcntr2: usize = 0x04;

pub const PanelState = enum(u8) { uninit = 0, ready = 1 };

pub const Panel = struct {
    cfg: geom.Cfg = .{
        .bus = .{ .xfer8 = null, .ctx = null },
        .waveform = .{ .init = 0, .du = 0, .gc16 = 0, .a2 = 0 },
        .reset_pin = 0,
        .busy_pin = 0,
        .panel_width = 0,
        .panel_height = 0,
    },
    info: devinfo.DevInfo = .{},
    state: PanelState = .uninit,
    vcom_mv: u16 = 0,
    vcom_verified: bool = false,
};

fn send16(hw: anytype, p: *const Panel, word: u16) u16 {
    const hi: u8 = @truncate(word >> 8);
    const lo: u8 = @truncate(word);
    const err = hw.xfer8(p.cfg.bus, hi, null);
    if (err != common.k_ra8_ok) return err;
    return hw.xfer8(p.cfg.bus, lo, null);
}

fn recv16(hw: anytype, p: *const Panel, out_word: *u16) u16 {
    var hi: u8 = 0;
    var lo: u8 = 0;
    var err = hw.xfer8(p.cfg.bus, dummy_tx, &hi);
    if (err != common.k_ra8_ok) return err;
    err = hw.xfer8(p.cfg.bus, dummy_tx, &lo);
    if (err != common.k_ra8_ok) return err;
    out_word.* = (@as(u16, hi) << 8) | lo;
    return common.k_ra8_ok;
}

fn waitReady(hw: anytype, p: *const Panel) u16 {
    var i: u32 = 0;
    while (i < busy_poll_max) : (i += 1) {
        var level: u8 = 0;
        const ready = (hw.gpioRead(p.cfg.busy_pin, &level) == common.k_ra8_ok) and (level == 1);
        if (hw.pollBusy(p.cfg.busy_pin, i, ready)) return common.k_ra8_ok;
    }
    hw.logErr("HRDY poll timeout");
    return common.k_ra8_err_hw_timeout;
}

fn writeCmd(hw: anytype, p: *const Panel, cmd: u16) u16 {
    var err = waitReady(hw, p);
    if (err != common.k_ra8_ok) return err;
    err = send16(hw, p, preamble_cmd);
    if (err != common.k_ra8_ok) return err;
    err = waitReady(hw, p);
    if (err != common.k_ra8_ok) return err;
    return send16(hw, p, cmd);
}

fn writeData16(hw: anytype, p: *const Panel, word: u16) u16 {
    var err = waitReady(hw, p);
    if (err != common.k_ra8_ok) return err;
    err = send16(hw, p, preamble_wr);
    if (err != common.k_ra8_ok) return err;
    err = waitReady(hw, p);
    if (err != common.k_ra8_ok) return err;
    return send16(hw, p, word);
}

fn readData16(hw: anytype, p: *const Panel, out_word: *u16) u16 {
    var err = waitReady(hw, p);
    if (err != common.k_ra8_ok) return err;
    err = send16(hw, p, preamble_rd);
    if (err != common.k_ra8_ok) return err;
    err = waitReady(hw, p);
    if (err != common.k_ra8_ok) return err;
    var dummy: u16 = 0;
    err = recv16(hw, p, &dummy);
    if (err != common.k_ra8_ok) return err;
    return recv16(hw, p, out_word);
}

fn regWrite(hw: anytype, p: *const Panel, reg: u16, value: u16) u16 {
    var err = writeCmd(hw, p, cmd_reg_wr);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, reg);
    if (err != common.k_ra8_ok) return err;
    return writeData16(hw, p, value);
}

fn regRead(hw: anytype, p: *const Panel, reg: u16, value: *u16) u16 {
    var err = writeCmd(hw, p, cmd_reg_rd);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, reg);
    if (err != common.k_ra8_ok) return err;
    return readData16(hw, p, value);
}

fn pulseReset(hw: anytype, pin: u16) void {
    hw.gpioWrite(pin, 1);
    hw.delayMs(reset_pulse_ms);
    hw.gpioWrite(pin, 0);
    hw.delayMs(reset_pulse_ms);
    hw.gpioWrite(pin, 1);
    hw.delayMs(reset_pulse_ms);
}

fn readDevInfo(hw: anytype, p: *const Panel, out: *devinfo.DevInfo) u16 {
    var words: [devinfo.word_count]u16 = @splat(0);
    var err = writeCmd(hw, p, cmd_get_dev_info);
    if (err != common.k_ra8_ok) return err;
    for (&words) |*w| {
        err = readData16(hw, p, w);
        if (err != common.k_ra8_ok) return err;
    }
    out.* = devinfo.decode(&words);
    return common.k_ra8_ok;
}

fn wirePf(pf: u8) u16 {
    return switch (pf) {
        geom.pf_2bpp => 0,
        geom.pf_4bpp => 2,
        else => 3,
    };
}

fn sendLoadArgs(hw: anytype, p: *const Panel, area: *const geom.Area, pf: u8, endian: u8) u16 {
    const arg0: u16 = (@as(u16, endian) << 8) | (wirePf(pf) << 4);
    var err = writeData16(hw, p, arg0);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, area.x);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, area.y);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, area.width);
    if (err != common.k_ra8_ok) return err;
    return writeData16(hw, p, area.height);
}

fn streamPixels(hw: anytype, p: *const Panel, buf: [*]const u8, buf_len: usize) u16 {
    var i: usize = 0;
    while (i + 1 < buf_len) : (i += 2) {
        const word: u16 = (@as(u16, buf[i]) << 8) | buf[i + 1];
        const err = writeData16(hw, p, word);
        if (err != common.k_ra8_ok) return err;
    }
    if ((buf_len & 1) != 0) {
        const word: u16 = (@as(u16, buf[buf_len - 1]) << 8) | white_pad;
        return writeData16(hw, p, word);
    }
    return common.k_ra8_ok;
}

fn resolveWaveform(p: *const Panel, waveform: u8) ?u16 {
    return switch (waveform) {
        0 => p.cfg.waveform.init,
        1 => p.cfg.waveform.du,
        2 => p.cfg.waveform.gc16,
        3 => p.cfg.waveform.a2,
        else => null,
    };
}

fn waitLutIdle(hw: anytype, p: *const Panel) u16 {
    var i: u32 = 0;
    while (i < lut_poll_max) : (i += 1) {
        var status: u16 = status_unset;
        const err = regRead(hw, p, reg_lutafsr, &status);
        if (err != common.k_ra8_ok) return err;
        if (hw.pollLut(p.cfg.bus.ctx, i, status == 0)) return common.k_ra8_ok;
    }
    return common.k_ra8_err_hw_timeout;
}

pub fn init(hw: anytype, p: *Panel, cfg_opt: ?*const geom.Cfg) u16 {
    const cfg = cfg_opt orelse {
        hw.logErr("epaper_init: cfg null");
        return common.k_ra8_err_null_ptr;
    };
    if (p.state != .uninit) {
        hw.logErr("epaper_init: already initialized");
        return common.k_ra8_err_invalid_state;
    }
    geom.validateCfg(cfg) catch {
        hw.logErr("epaper_init: cfg field out of range");
        return common.k_ra8_err_invalid_arg;
    };
    p.cfg = cfg.*;
    p.vcom_verified = false;
    p.vcom_mv = 0;
    pulseReset(hw, p.cfg.reset_pin);
    var err = waitReady(hw, p);
    if (err != common.k_ra8_ok) return err;
    err = writeCmd(hw, p, cmd_sys_run);
    if (err != common.k_ra8_ok) return err;
    err = readDevInfo(hw, p, &p.info);
    if (err != common.k_ra8_ok) return err;
    if (p.info.panel_width != cfg.panel_width or p.info.panel_height != cfg.panel_height) {
        hw.logWarn("epaper_init: GET_DEV_INFO geometry differs from cfg");
    }
    p.state = .ready;
    hw.logInfo("epaper_init ok");
    return common.k_ra8_ok;
}

pub fn getDevInfo(hw: anytype, p: *const Panel, out_opt: ?*devinfo.DevInfo) u16 {
    const out = out_opt orelse {
        hw.logErr("dev_info: out null");
        return common.k_ra8_err_null_ptr;
    };
    if (p.state != .ready) return common.k_ra8_err_invalid_state;
    out.* = p.info;
    return common.k_ra8_ok;
}

pub fn getVcom(hw: anytype, p: *const Panel, out_opt: ?*u16) u16 {
    const out = out_opt orelse {
        hw.logErr("get_vcom: out null");
        return common.k_ra8_err_null_ptr;
    };
    if (p.state != .ready) return common.k_ra8_err_invalid_state;
    var err = writeCmd(hw, p, cmd_vcom);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, vcom_get);
    if (err != common.k_ra8_ok) return err;
    return readData16(hw, p, out);
}

pub fn setVcom(hw: anytype, p: *Panel, mv: u16) u16 {
    if (p.state != .ready) return common.k_ra8_err_invalid_state;
    if (mv == 0) {
        hw.logErr("set_vcom: refusing a zero VCOM");
        return common.k_ra8_err_invalid_arg;
    }
    p.vcom_verified = false;
    p.vcom_mv = 0;
    var err = writeCmd(hw, p, cmd_vcom);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, vcom_set);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, mv);
    if (err != common.k_ra8_ok) return err;
    var readback: u16 = 0;
    err = getVcom(hw, p, &readback);
    if (err != common.k_ra8_ok) return err;
    if (readback != mv) {
        hw.logErr("set_vcom: readback mismatch -- panel stays dark");
        return common.k_ra8_err_validation_failed;
    }
    p.vcom_mv = mv;
    p.vcom_verified = true;
    return common.k_ra8_ok;
}

pub fn loadImage(hw: anytype, p: *const Panel, area_opt: ?*const geom.Area, buf_opt: ?[*]const u8, buf_len: usize, pf: u8, endian: u8) u16 {
    const area = area_opt orelse {
        hw.logErr("load_image: area null");
        return common.k_ra8_err_null_ptr;
    };
    const buf = buf_opt orelse {
        hw.logErr("load_image: buf null");
        return common.k_ra8_err_null_ptr;
    };
    if (p.state != .ready) return common.k_ra8_err_invalid_state;
    const expect = geom.imageBytes(area.*, pf) catch return common.k_ra8_err_invalid_size;
    if (buf_len != expect) return common.k_ra8_err_invalid_size;
    if (!geom.isAligned(area.*, pf)) {
        hw.logErr("load_image: 1bpp area violates 32px X/width alignment");
        return common.k_ra8_err_invalid_arg;
    }
    var err = regWrite(hw, p, reg_lisar_lo, 0);
    if (err != common.k_ra8_ok) return err;
    err = regWrite(hw, p, reg_lisar_hi, 0);
    if (err != common.k_ra8_ok) return err;
    err = writeCmd(hw, p, cmd_ld_img_area);
    if (err != common.k_ra8_ok) return err;
    err = sendLoadArgs(hw, p, area, pf, endian);
    if (err != common.k_ra8_ok) return err;
    err = streamPixels(hw, p, buf, buf_len);
    if (err != common.k_ra8_ok) return err;
    return writeCmd(hw, p, cmd_ld_img_end);
}

pub fn displayArea(hw: anytype, p: *const Panel, area_opt: ?*const geom.Area, waveform: u8) u16 {
    const area = area_opt orelse {
        hw.logErr("display_area: area null");
        return common.k_ra8_err_null_ptr;
    };
    if (p.state != .ready) return common.k_ra8_err_invalid_state;
    if (!p.vcom_verified) {
        hw.logErr("display_area: no verified VCOM -- refusing (INV-VCOM-1)");
        return common.k_ra8_err_validation_failed;
    }
    const wf_mode = resolveWaveform(p, waveform) orelse {
        hw.logErr("display_area: unknown waveform selector");
        return common.k_ra8_err_invalid_arg;
    };
    var err = writeCmd(hw, p, cmd_dpy_area);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, area.x);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, area.y);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, area.width);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, area.height);
    if (err != common.k_ra8_ok) return err;
    err = writeData16(hw, p, wf_mode);
    if (err != common.k_ra8_ok) return err;
    return waitLutIdle(hw, p);
}

pub fn sleep(hw: anytype, p: *Panel) u16 {
    if (p.state != .ready) return common.k_ra8_err_invalid_state;
    const err = writeCmd(hw, p, cmd_sleep);
    p.state = .uninit;
    p.vcom_verified = false;
    p.vcom_mv = 0;
    return err;
}
