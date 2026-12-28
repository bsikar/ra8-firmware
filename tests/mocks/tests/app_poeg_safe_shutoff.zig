// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: POEG safe-shutoff demo logic + model semantics.
//! Mirrors examples/ek_ra8d2/poeg_safe_shutoff/src/main.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");

const poeg_poison_out: u32 = 0xFFFF_FFFF;

const t_poeg_group: u8 = 0;
const t_poeg_gpt_channel: u8 = 0;
const t_poeg_group_bad: u8 = 99;

const t_poeg_gpt_prd: u32 = 0x0000_FFFF;
const t_poeg_gpt_duty: u32 = 0x0000_8000;

fn computeOk(shutoff: u8, reenabled: u8, running: u8) u8 {
    return if (shutoff != 0 and reenabled != 0 and running != 0) 1 else 0;
}

fn deriveSt(writable: u32) u32 {
    const trig: u32 = @as(u32, @intCast(defs.ra8_poeg_status_pidf)) |
        @as(u32, @intCast(defs.ra8_poeg_status_iocf)) |
        @as(u32, @intCast(defs.ra8_poeg_status_ovrf)) |
        @as(u32, @intCast(defs.ra8_poeg_status_ssf));
    const st: u32 = @intCast(defs.ra8_poeg_status_st);
    const base = writable & ~st;
    if ((base & trig) != 0) {
        return base | st;
    }
    return base;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn makeGptCfg() defs.Ra8GptCfg {
    var cfg: defs.Ra8GptCfg = .{ .mode = 0, .prescaler = 0, .period = 0, .duty_a = 0, .duty_b = 0, .auto_start = false };
    cfg.mode = defs.ra8_gpt_mode_saw_pwm;
    cfg.prescaler = defs.ra8_gpt_ps_div_4;
    cfg.period = t_poeg_gpt_prd;
    cfg.duty_a = t_poeg_gpt_duty;
    cfg.duty_b = t_poeg_gpt_duty;
    cfg.auto_start = true;
    return cfg;
}

fn makePoegCfg() defs.Ra8PoegCfg {
    var cfg: defs.Ra8PoegCfg = .{};
    cfg.enable_pin = false;
    cfg.enable_ioc = false;
    cfg.enable_osc_stop = false;
    cfg.invert_input = false;
    return cfg;
}

// MC/DC: Verdict `shutoff && reenabled && running` (3 conditions, N+1 = 4 vectors).
test "poeg_safe_shutoff: verdict MC/DC" {
    try std.testing.expectEqual(@as(u8, 1), computeOk(1, 1, 1));
    try std.testing.expectEqual(@as(u8, 0), computeOk(0, 1, 1));
    try std.testing.expectEqual(@as(u8, 0), computeOk(1, 0, 1));
    try std.testing.expectEqual(@as(u8, 0), computeOk(1, 1, 0));
}

// The ra8_emulator ST-derivation latches / clears as the STATE flag does.
test "poeg_safe_shutoff: ST derivation" {
    const ssf: u32 = @intCast(defs.ra8_poeg_status_ssf);
    const st: u32 = @intCast(defs.ra8_poeg_status_st);
    const pide: u32 = @intCast(defs.ra8_poeg_en_pide);

    try std.testing.expect((deriveSt(ssf) & st) != 0);
    try std.testing.expect((deriveSt(pide) & st) == 0);
    try std.testing.expect((deriveSt(st) & st) == 0);
}

// Driver assert / clear mechanics against the host MMIO shim.
test "poeg_safe_shutoff: driver assert + clear" {
    prep();

    const cfg = makePoegCfg();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_poeg_init(t_poeg_group, &cfg));

    try std.testing.expectEqual(err.ok, hal.direct.ra8_poeg_trigger_stop(t_poeg_group));
    var asserted: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_poeg_get_status(t_poeg_group, &asserted));
    try std.testing.expect((asserted & @as(u32, @intCast(defs.ra8_poeg_status_ssf))) != 0);

    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_poeg_clear_status(t_poeg_group, @intCast(defs.ra8_poeg_status_ssf)),
    );
    var cleared: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_poeg_get_status(t_poeg_group, &cleared));
    try std.testing.expect((cleared & @as(u32, @intCast(defs.ra8_poeg_status_ssf))) == 0);
}

// Out-of-range group is rejected by the driver the demo would call.
test "poeg_safe_shutoff: bad group rejected" {
    prep();

    const cfg = makePoegCfg();
    try std.testing.expect(hal.direct.ra8_poeg_init(t_poeg_group_bad, &cfg) != err.ok);
    try std.testing.expect(hal.direct.ra8_poeg_trigger_stop(t_poeg_group_bad) != err.ok);
}

// The GPT descriptor the demo arms is accepted; NULL cfg is rejected.
test "poeg_safe_shutoff: GPT arm + reject" {
    prep();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_gpt_init(t_poeg_gpt_channel, &cfg));
    var count: u32 = poeg_poison_out;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_gpt_read(t_poeg_gpt_channel, &count));
    try std.testing.expect(hal.abi.ra8_gpt_init(t_poeg_gpt_channel, null) != err.ok);
}
