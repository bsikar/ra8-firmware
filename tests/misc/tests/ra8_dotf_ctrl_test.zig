// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_dotf_ctrl.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_dotf_ctrl_lit_99: u32 = 99;
const k_dotf_ctrl_lit_xdeadbeef: u32 = 0xDEADBEEF;

const k_dotf_test_ch0: u8 = 0;
const k_dotf_test_ch1: u8 = 1;
const k_dotf_test_bad: u8 = 2;
const k_dotf_test_slot0: u8 = 0;

const k_dotf_test_start_ok: u32 = 0x80000000;
const k_dotf_test_end_ok: u32 = 0x80FFF000;
const k_dotf_test_start_bad: u32 = 0x80000400;
const k_dotf_test_d1_start: u32 = 0x70000000;
const k_dotf_test_d1_end: u32 = 0x70FFF000;

const k_dotf_test_key_idx_a: u8 = 7;

const k_dotf_test_iv0: u32 = 0xDEADBEEF;
const k_dotf_test_iv1: u32 = 0xCAFEBABE;
const k_dotf_test_iv2: u32 = 0x12345678;
const k_dotf_test_iv3: u32 = 0x9ABCDEF0;

const k_dotf_test_keyword_a: u32 = 0x01020304;
const k_dotf_test_keyword_b: u32 = 0x05060708;

const k_dotf_test_bad_sca: u8 = 99;

var s_cb_count: u32 = 0;
var s_cb_last_ch: u8 = 0;

fn stubDotfCb(ctx: ?*anyopaque, ch: u8) callconv(.c) void {
    _ = ctx;
    s_cb_count += 1;
    s_cb_last_ch = ch;
}

fn dotfRegs(channel: u8) ?*volatile soc.dotf.ra8_dotf_regs_t {
    const p = soc.dotf.ra8_dotf_regs(channel);
    if (p == null) return null;
    return @ptrCast(p);
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    s_cb_count = 0;
    s_cb_last_ch = 0;
}

fn makeRegion(channel: u8, slot: u8) hal.dotf.Region {
    if (channel == k_dotf_test_ch1) {
        return .{
            .start_addr = k_dotf_test_d1_start,
            .end_addr = k_dotf_test_d1_end,
            .key_index = k_dotf_test_key_idx_a,
            .region_id = slot,
        };
    }
    return .{
        .start_addr = k_dotf_test_start_ok,
        .end_addr = k_dotf_test_end_ok,
        .key_index = k_dotf_test_key_idx_a,
        .region_id = slot,
    };
}

fn makeKeyHandle(size: u32, key_index: u8) hal.dotf.KeyHandle {
    return .{
        .size = size,
        .key_index = key_index,
        .valid = 1,
        .words = .{
            k_dotf_test_keyword_a,
            k_dotf_test_keyword_b,
            k_dotf_test_keyword_a,
            k_dotf_test_keyword_b,
            k_dotf_test_keyword_a,
            k_dotf_test_keyword_b,
            k_dotf_test_keyword_a,
            k_dotf_test_keyword_b,
        },
    };
}

fn makeOpenCfg(channel: u8, enable_after: bool) hal.dotf.OpenCfg {
    return .{
        .channel = channel,
        .key = makeKeyHandle(hal.dotf.key_size_128, k_dotf_test_key_idx_a),
        .iv_words = .{ k_dotf_test_iv0, k_dotf_test_iv1, k_dotf_test_iv2, k_dotf_test_iv3 },
        .region = makeRegion(channel, k_dotf_test_slot0),
        .sca_level = hal.dotf.sca_standard,
        .enable_after = enable_after,
    };
}

test "dotf set_sca_level" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_sca_level(k_dotf_test_ch0, hal.dotf.sca_max));
    const reg = dotfRegs(k_dotf_test_ch0).?;
    try std.testing.expectEqual(@as(u32, 0), reg.REG00);

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_enable(k_dotf_test_ch0));
    try std.testing.expect((reg.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_sca_en)) != 0);
    try std.testing.expect((reg.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_sca_mode)) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_sca_level(k_dotf_test_ch0, hal.dotf.sca_off));
    try std.testing.expectEqual(
        @as(u32, 0),
        reg.REG00 & (@as(u32, soc.dotf.k_ra8_dotf_reg00_sca_en) | @as(u32, soc.dotf.k_ra8_dotf_reg00_sca_mode)),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_sca_level(k_dotf_test_ch0, hal.dotf.sca_standard));
    try std.testing.expect((reg.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_sca_en)) != 0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_sca_level(k_dotf_test_bad, hal.dotf.sca_off));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.dotf.ra8_dotf_set_sca_level(k_dotf_test_ch0, @as(u8, k_dotf_test_bad_sca)),
    );
}

test "dotf set_key_size" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_key_size(k_dotf_test_ch0, hal.dotf.key_size_192));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_enable(k_dotf_test_ch0));
    const reg = dotfRegs(k_dotf_test_ch0).?;
    try std.testing.expectEqual(
        @as(u32, soc.dotf.k_ra8_dotf_reg00_key_size_192),
        reg.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_key_size_mask),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_key_size(k_dotf_test_ch0, hal.dotf.key_size_256));
    try std.testing.expectEqual(
        @as(u32, soc.dotf.k_ra8_dotf_reg00_key_size_256),
        reg.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_key_size_mask),
    );

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_key_size(k_dotf_test_bad, hal.dotf.key_size_128));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.dotf.ra8_dotf_set_key_size(k_dotf_test_ch0, @as(u32, @intCast(k_dotf_ctrl_lit_xdeadbeef))),
    );
}

test "dotf run_self_test" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    var snap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_run_self_test(k_dotf_test_ch0, &snap));
    const reg = dotfRegs(k_dotf_test_ch0).?;
    try std.testing.expectEqual(@as(u32, 0), reg.REG00);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.REG00));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.dotf.ra8_dotf_run_self_test(k_dotf_test_ch0, &snap));
    try std.testing.expectEqual(@as(u32, 0), reg.REG00);
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.dotf.ra8_dotf_run_self_test(k_dotf_test_ch0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_run_self_test(k_dotf_test_bad, &snap));
}

test "dotf attach + dispatch" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_attach_handler(stubDotfCb, @ptrFromInt(0xCAFE)));

    hal.dotf.ra8_dotf_dispatch(k_dotf_test_ch1);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(k_dotf_test_ch1, s_cb_last_ch);

    hal.dotf.ra8_dotf_dispatch(k_dotf_test_bad);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_attach_handler(null, null));
    hal.dotf.ra8_dotf_dispatch(k_dotf_test_ch0);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
}

test "dotf power transition" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_enter_stop());
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_exit_stop());
}

test "dotf both channels active simultaneously" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    const r0 = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch0, k_dotf_test_slot0));

    const r1 = makeRegion(k_dotf_test_ch1, k_dotf_test_slot0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch1, &r1));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch1, k_dotf_test_slot0));

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_enable(k_dotf_test_ch0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_enable(k_dotf_test_ch1));

    const reg0 = dotfRegs(k_dotf_test_ch0).?;
    const reg1 = dotfRegs(k_dotf_test_ch1).?;
    try std.testing.expect((reg0.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_aes_enable)) != 0);
    try std.testing.expect((reg1.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_aes_enable)) != 0);
}

test "dotf open drives full bring-up" {
    prep();
    const cfg = makeOpenCfg(k_dotf_test_ch0, true);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_open(&cfg));
    const reg = dotfRegs(k_dotf_test_ch0);
    try std.testing.expect(reg != null);
    try std.testing.expect((reg.?.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_aes_enable)) != 0);
}

test "dotf open rejects null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.dotf.ra8_dotf_open(null));
}

test "dotf open rejects out-of-range channel" {
    prep();
    var cfg = makeOpenCfg(k_dotf_test_ch0, false);
    cfg.channel = k_dotf_test_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_open(&cfg));
}

test "dotf open propagates malformed input and MSTP failures" {
    prep();
    var cfg = makeOpenCfg(k_dotf_test_ch0, false);
    cfg.key.valid = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_open(&cfg));

    prep();
    cfg = makeOpenCfg(k_dotf_test_ch0, false);
    cfg.region.start_addr = k_dotf_test_start_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_open(&cfg));

    prep();
    cfg = makeOpenCfg(k_dotf_test_ch0, false);
    cfg.sca_level = @as(u8, k_dotf_test_bad_sca);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_open(&cfg));

    prep();
    cfg = makeOpenCfg(k_dotf_test_ch0, false);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().MSTPCRB));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.dotf.ra8_dotf_open(&cfg));
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_close());
}

test "dotf close tears down block" {
    prep();
    const cfg = makeOpenCfg(k_dotf_test_ch0, false);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_close());
}

test "dotf set_region_window rejects misalignment" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.dotf.ra8_dotf_set_region_window(k_dotf_test_ch0, k_dotf_test_start_bad, soc.dotf.k_ra8_dotf_addr_granule),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.dotf.ra8_dotf_set_region_window(k_dotf_test_ch0, k_dotf_test_start_ok, 0x123),
    );
}

test "dotf set_region_window rejects bad channel" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.dotf.ra8_dotf_set_region_window(k_dotf_test_bad, k_dotf_test_start_ok, soc.dotf.k_ra8_dotf_addr_granule),
    );
}

test "dotf MC/DC: set_sca_level + set_key_size 3-cond reject" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_sca_level(k_dotf_test_ch0, hal.dotf.sca_off));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_sca_level(k_dotf_test_ch0, hal.dotf.sca_standard));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_sca_level(k_dotf_test_ch0, hal.dotf.sca_max));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.dotf.ra8_dotf_set_sca_level(k_dotf_test_ch0, @as(u8, k_dotf_test_bad_sca)),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_key_size(k_dotf_test_ch0, hal.dotf.key_size_128));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_key_size(k_dotf_test_ch0, hal.dotf.key_size_192));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_key_size(k_dotf_test_ch0, hal.dotf.key_size_256));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.dotf.ra8_dotf_set_key_size(k_dotf_test_ch0, @as(u32, 0xFF)),
    );
}

test "dotf MC/DC: rotate_key 3-cond size AND-chain (lines 734-736)" {
    var hdl = std.mem.zeroes(hal.dotf.KeyHandle);
    hdl.valid = 1;
    hdl.size = hal.dotf.key_size_128;
    const iv = [4]u32{ 0, 0, 0, 0 };

    hdl.size = hal.dotf.key_size_128;
    try std.testing.expect(hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, &hdl, &iv) != c.k_ra8_err_invalid_arg);
    hdl.size = hal.dotf.key_size_192;
    try std.testing.expect(hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, &hdl, &iv) != c.k_ra8_err_invalid_arg);
    hdl.size = hal.dotf.key_size_256;
    try std.testing.expect(hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, &hdl, &iv) != c.k_ra8_err_invalid_arg);
    hdl.size = @as(u32, @intCast(k_dotf_ctrl_lit_99));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, &hdl, &iv));
}

test "dotf install_key MC/DC: size != 128 && != 192 && != 256" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    const h1 = makeKeyHandle(hal.dotf.key_size_128, k_dotf_test_key_idx_a);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch0, &h1));
    const h2 = makeKeyHandle(hal.dotf.key_size_192, k_dotf_test_key_idx_a);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch0, &h2));
    const h3 = makeKeyHandle(hal.dotf.key_size_256, k_dotf_test_key_idx_a);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch0, &h3));
    var h4 = h1;
    h4.size = @as(u32, @intCast(k_dotf_ctrl_lit_xdeadbeef));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch0, &h4));
}
