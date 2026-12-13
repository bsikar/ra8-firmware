//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPIO activity diagnostic for the J35 parallel DVP camera signals.
//! [Ring 6 / APP] {World: S}

const k_ra8_ok: u16 = 0;
const k_ra8_err_null_ptr: u16 = 0x0504;
const k_ra8_err_hw_error: u16 = 0x0204;
const k_ra8_err_gpio_conflict: u16 = 0x0205;

const k_ra8_port0_base_addr: usize = 0x40400000;
const k_ra8_port_stride: usize = 0x20;
const k_port_pcntr2_off: usize = 0x04;

const k_ra8_pull_none: u8 = 0;

const k_cam_sync_samples: u32 = 2000000;
const k_cam_data_d2_pin_bit: u5 = 5;
const k_cam_data_d5_out_bit: u5 = 5;
const k_cam_data_d7_out_bit: u5 = 7;
const k_cam_long_line_pclk: u32 = 1024;
const k_u32_max: u32 = 0xFFFFFFFF;
const k_u8_max: u8 = 0xFF;

pub const CamCeuSyncProbe = extern struct {
    vsync_edges: u32 = 0,
    hsync_edges: u32 = 0,
    hsync_high_min: u32 = 0,
    hsync_high_max: u32 = 0,
    hsync_low_min: u32 = 0,
    hsync_low_max: u32 = 0,
    hsync_high_cycles_min: u32 = 0,
    hsync_high_cycles_max: u32 = 0,
    pclk_edges: u32 = 0,
    pclk_half_cycles_min: u32 = 0,
    data_samples: u32 = 0,
    data_changes: u32 = 0,
    measured_lines: u32 = 0,
    line_pclk_min: u32 = 0,
    line_pclk_max: u32 = 0,
    line_pclk_mean: u32 = 0,
    line_pclk_long: u32 = 0,
    data_min: u8 = 0,
    data_max: u8 = 0,
    data_and: u8 = 0,
    data_or: u8 = 0,
};

const Ra8PinInterface = extern struct {
    output_init: ?*const fn (?*anyopaque, u16, u8) callconv(.c) u16,
    input_init: ?*const fn (?*anyopaque, u16, u8) callconv(.c) u16,
    write: ?*const fn (?*anyopaque, u16, u8) callconv(.c) u16,
    read: ?*const fn (?*anyopaque, u16, ?*u8) callconv(.c) u16,
    toggle: ?*const fn (?*anyopaque, u16) callconv(.c) u16,
    release: ?*const fn (?*anyopaque, u16) callconv(.c) u16,
    ctx: ?*anyopaque,
};

comptime {
    if (@sizeOf(Ra8PinInterface) != 28 or @offsetOf(Ra8PinInterface, "ctx") != 24) @compileError("Ra8PinInterface");
}

const CamCeuPin = struct {
    port: u8,
    pin: u8,
};

const CamProbePorts = struct {
    port4: *volatile u32,
    port7: *volatile u32,
    port9: *volatile u32,
    port11: *volatile u32,
};

const CamSyncState = struct {
    prior: u32 = 0,
    run_samples: u32 = 0,
    run_start_cycles: u32 = 0,
    prior_pclk_cycles: u32 = 0,
    high_min: u32 = 0,
    high_max: u32 = 0,
    low_min: u32 = 0,
    low_max: u32 = 0,
    high_cycles_min: u32 = 0,
    high_cycles_max: u32 = 0,
    data_min: u8 = 0,
    data_max: u8 = 0,
    data_and: u8 = 0,
    data_or: u8 = 0,
    prior_data: u8 = 0,
};

const s_ceu_pins = [_]CamCeuPin{
    .{ .port = 4, .pin = 0 },
    .{ .port = 9, .pin = 2 },
    .{ .port = 4, .pin = 5 },
    .{ .port = 4, .pin = 6 },
    .{ .port = 7, .pin = 0 },
    .{ .port = 7, .pin = 1 },
    .{ .port = 7, .pin = 2 },
    .{ .port = 7, .pin = 3 },
    .{ .port = 11, .pin = 2 },
    .{ .port = 11, .pin = 3 },
    .{ .port = 11, .pin = 4 },
};

extern fn ra8_pin_interface_default() callconv(.c) *const Ra8PinInterface;
extern fn ra8_dwt_cyccnt_read() callconv(.c) u32;

inline fn ra8Pin(port: u8, pin: u8) u16 {
    return (@as(u16, port) << 8) | @as(u16, pin);
}

inline fn pcntr2Ptr(port: u8) *volatile u32 {
    return @ptrFromInt(k_ra8_port0_base_addr + @as(usize, port) * k_ra8_port_stride + k_port_pcntr2_off);
}

fn releaseProbePins(count: usize) void {
    const bounded = @min(count, s_ceu_pins.len);
    const pins = ra8_pin_interface_default();
    const rel = pins.release orelse return;
    for (0..bounded) |i| {
        _ = rel(pins.ctx, ra8Pin(s_ceu_pins[i].port, s_ceu_pins[i].pin));
    }
}

fn claimProbePins() u16 {
    const pins = ra8_pin_interface_default();
    const init_fn = pins.input_init orelse return k_ra8_err_hw_error;
    for (0..s_ceu_pins.len) |i| {
        const pin = ra8Pin(s_ceu_pins[i].port, s_ceu_pins[i].pin);
        if (init_fn(pins.ctx, pin, k_ra8_pull_none) != k_ra8_ok) {
            releaseProbePins(i);
            return k_ra8_err_gpio_conflict;
        }
    }
    return k_ra8_ok;
}

fn getProbePorts() CamProbePorts {
    return .{
        .port4 = pcntr2Ptr(4),
        .port7 = pcntr2Ptr(7),
        .port9 = pcntr2Ptr(9),
        .port11 = pcntr2Ptr(11),
    };
}

inline fn readProbeData(ports: *const CamProbePorts) u8 {
    const p4 = ports.port4.*;
    const p7 = ports.port7.*;
    const p9 = ports.port9.*;
    const b0 = (p4 >> 0) & 1;
    const b1 = ((p9 >> 2) & 1) << 1;
    const b2 = ((p4 >> k_cam_data_d2_pin_bit) & 1) << 2;
    const b3 = ((p4 >> 6) & 1) << 3;
    const b4 = ((p7 >> 0) & 1) << 4;
    const b5 = ((p7 >> 1) & 1) << k_cam_data_d5_out_bit;
    const b6 = ((p7 >> 2) & 1) << 6;
    const b7 = ((p7 >> 3) & 1) << k_cam_data_d7_out_bit;
    return @truncate(b0 | b1 | b2 | b3 | b4 | b5 | b6 | b7);
}

inline fn readProbeSync(ports: *const CamProbePorts, sync_mask: u32) u32 {
    return ports.port11.* & sync_mask;
}

fn syncStateInit(prior: u32) CamSyncState {
    const now = ra8_dwt_cyccnt_read();
    return .{
        .prior = prior,
        .run_samples = 1,
        .run_start_cycles = now,
        .prior_pclk_cycles = now,
        .high_min = k_u32_max,
        .low_min = k_u32_max,
        .high_cycles_min = k_u32_max,
        .data_min = k_u8_max,
        .data_and = k_u8_max,
    };
}

inline fn recordProbeData(state: *CamSyncState, probe: *CamCeuSyncProbe, data: u8) void {
    if (probe.data_samples != 0 and data != state.prior_data) {
        probe.data_changes +%= 1;
    }
    state.data_min = @min(data, state.data_min);
    state.data_max = @max(data, state.data_max);
    state.data_and &= data;
    state.data_or |= data;
    state.prior_data = data;
    probe.data_samples +%= 1;
}

inline fn recordSyncSample(ports: *const CamProbePorts, current: u32, state: *CamSyncState, probe: *CamCeuSyncProbe) void {
    const changed = current ^ state.prior;
    if ((changed & (@as(u32, 1) << 2)) != 0) probe.vsync_edges +%= 1;
    if ((changed & (@as(u32, 1) << 3)) != 0) probe.hsync_edges +%= 1;
    if ((changed & (@as(u32, 1) << 4)) != 0) {
        const now = ra8_dwt_cyccnt_read();
        const half_period = now -% state.prior_pclk_cycles;
        probe.pclk_edges +%= 1;
        probe.pclk_half_cycles_min = @min(half_period, probe.pclk_half_cycles_min);
        state.prior_pclk_cycles = now;
        if ((current & (@as(u32, 1) << 4)) != 0 and (current & (@as(u32, 1) << 3)) != 0) {
            recordProbeData(state, probe, readProbeData(ports));
        }
    }
    if ((current & (@as(u32, 1) << 3)) == (state.prior & (@as(u32, 1) << 3))) {
        state.run_samples +%= 1;
    } else if ((state.prior & (@as(u32, 1) << 3)) != 0) {
        const run_cycles = ra8_dwt_cyccnt_read() -% state.run_start_cycles;
        state.high_min = @min(state.run_samples, state.high_min);
        state.high_max = @max(state.run_samples, state.high_max);
        state.high_cycles_min = @min(run_cycles, state.high_cycles_min);
        state.high_cycles_max = @max(run_cycles, state.high_cycles_max);
        state.run_samples = 1;
        state.run_start_cycles = ra8_dwt_cyccnt_read();
    } else {
        state.low_min = @min(state.run_samples, state.low_min);
        state.low_max = @max(state.run_samples, state.low_max);
        state.run_samples = 1;
        state.run_start_cycles = ra8_dwt_cyccnt_read();
    }
    state.prior = current;
}

fn measureSync(ports: *const CamProbePorts, sync_mask: u32, probe: *CamCeuSyncProbe) void {
    var state = syncStateInit(readProbeSync(ports, sync_mask));
    probe.pclk_half_cycles_min = k_u32_max;
    var i: u32 = 0;
    while (i < k_cam_sync_samples) : (i += 1) {
        recordSyncSample(ports, readProbeSync(ports, sync_mask), &state, probe);
    }
    probe.hsync_high_min = if (state.high_min == k_u32_max) 0 else state.high_min;
    probe.hsync_high_max = state.high_max;
    probe.hsync_low_min = if (state.low_min == k_u32_max) 0 else state.low_min;
    probe.hsync_low_max = state.low_max;
    probe.hsync_high_cycles_min = if (state.high_cycles_min == k_u32_max) 0 else state.high_cycles_min;
    probe.hsync_high_cycles_max = state.high_cycles_max;
    probe.pclk_half_cycles_min = if (probe.pclk_half_cycles_min == k_u32_max) 0 else probe.pclk_half_cycles_min;
    probe.data_min = if (state.data_min == k_u8_max) 0 else state.data_min;
    probe.data_max = state.data_max;
    probe.data_and = if (probe.data_samples == 0) 0 else state.data_and;
    probe.data_or = state.data_or;
}

fn measureLines(ports: *const CamProbePorts, sync_mask: u32, probe: *CamCeuSyncProbe) void {
    var prior = readProbeSync(ports, sync_mask);
    var i: u32 = 0;
    while (i < k_cam_sync_samples and (prior & (@as(u32, 1) << 3)) != 0) : (i += 1) {
        prior = readProbeSync(ports, sync_mask);
    }
    i = 0;
    while (i < k_cam_sync_samples and (prior & (@as(u32, 1) << 3)) == 0) : (i += 1) {
        prior = readProbeSync(ports, sync_mask);
    }
    var line_pclk: u32 = 0;
    var line_sum: u32 = 0;
    var line_min: u32 = k_u32_max;
    i = 0;
    while (i < k_cam_sync_samples) : (i += 1) {
        const current = readProbeSync(ports, sync_mask);
        const changed = current ^ prior;
        if ((changed & (@as(u32, 1) << 4)) != 0 and (current & (@as(u32, 1) << 4)) != 0 and (current & (@as(u32, 1) << 3)) != 0) {
            line_pclk +%= 1;
        }
        if ((changed & (@as(u32, 1) << 3)) != 0 and (current & (@as(u32, 1) << 3)) == 0) {
            line_min = @min(line_pclk, line_min);
            probe.line_pclk_max = @max(line_pclk, probe.line_pclk_max);
            line_sum +%= line_pclk;
            if (line_pclk > k_cam_long_line_pclk) probe.line_pclk_long +%= 1;
            probe.measured_lines +%= 1;
            line_pclk = 0;
        }
        prior = current;
    }
    probe.line_pclk_min = if (line_min == k_u32_max) 0 else line_min;
    probe.line_pclk_mean = if (probe.measured_lines == 0) 0 else line_sum / probe.measured_lines;
}

pub export fn cam_probe_sync_activity(out_opt: ?*CamCeuSyncProbe) callconv(.c) u16 {
    const out_probe = out_opt orelse return k_ra8_err_null_ptr;
    out_probe.* = .{};
    const err = claimProbePins();
    if (err != k_ra8_ok) return err;
    const ports = getProbePorts();
    const sync_mask: u32 = (@as(u32, 1) << 2) | (@as(u32, 1) << 3) | (@as(u32, 1) << 4);
    measureSync(&ports, sync_mask, out_probe);
    measureLines(&ports, sync_mask, out_probe);
    releaseProbePins(s_ceu_pins.len);
    return k_ra8_ok;
}
