//! SPDX-License-Identifier: MIT
//! Coverage-extension host tests for ra8_sdcard driver over fake SDHI MMIO.

const std = @import("std");
const c = @import("storage_test_compat");

const k_t_cmd7_select: u32 = 7;
const k_t_cmd9_send_csd: u32 = 9;
const k_t_acmd41_op_cond: u32 = 41;
const k_t_cmd55_app: u32 = 55;
const k_t_block_len: usize = 512;
const k_t_info2_ready: u32 = 0x300;

const k_cov_test_inst: u8 = 0;
const k_cov_sd_cmd_max_valid: u32 = 63;
const k_cov_sd_cmd_sentinel: u32 = 0xFF;

const k_cov_ocr_sdsc_ready: u32 = 0x80FF8000;
const k_cov_ocr_sdhc_ready: u32 = 0xC0FF8000;
const k_cov_ocr_not_ready: u32 = 0x00000000;

const k_cov_cmd8_good_echo: u32 = 0x000001AA;
const k_cov_cmd8_bad_echo: u32 = 0x00000000;
const k_cov_rca_rsp10_shifted: u32 = 0xABCD0000;

const k_cov_csd_v1_rsp76: u32 = 0x00000000;
const k_cov_csd_v1_rsp54: u32 = 0x00090000;
const k_cov_csd_v1_rsp32: u32 = 0x1FC00080;
const k_cov_csd_v1_rsp10: u32 = 0x00000000;
const k_cov_csd_v1_expected_blocks: u32 = 1024;

const k_cov_csd_v2_sdxc_rsp76: u32 = 0x40000000;
const k_cov_csd_v2_sdxc_rsp54: u32 = 0x00000001;
const k_cov_csd_v2_sdxc_rsp32: u32 = 0x00000000;
const k_cov_csd_v2_sdxc_rsp10: u32 = 0x00000000;

const k_cov_csd_bad_rsp76: u32 = 0x80000000;
const k_cov_csd_bad_rsp54: u32 = 0x00000000;
const k_cov_csd_bad_rsp32: u32 = 0x00000000;
const k_cov_csd_bad_rsp10: u32 = 0x00000000;

const CovHookMode = enum {
    cmd8_bad_echo,
    fail_cmd55,
    fail_acmd41,
    acmd41_ocr_busy,
    sdsc_v1,
    sdxc_v2,
    csd_bad_struct,
};

var s_cov_inst: u8 = k_cov_test_inst;
var s_cov_mode: CovHookMode = .sdxc_v2;

fn covOcrForMode(mode: CovHookMode) u32 {
    return switch (mode) {
        .sdsc_v1 => k_cov_ocr_sdsc_ready,
        .acmd41_ocr_busy => k_cov_ocr_not_ready,
        else => k_cov_ocr_sdhc_ready,
    };
}

fn covSetCsd(reg: [*c]volatile c.r_sdhi_regs_t, mode: CovHookMode) void {
    switch (mode) {
        .sdsc_v1 => {
            reg.*.SD_RSP10 = k_cov_csd_v1_rsp10;
            reg.*.SD_RSP32 = k_cov_csd_v1_rsp32;
            reg.*.SD_RSP54 = k_cov_csd_v1_rsp54;
            reg.*.SD_RSP76 = k_cov_csd_v1_rsp76;
        },
        .csd_bad_struct => {
            reg.*.SD_RSP10 = k_cov_csd_bad_rsp10;
            reg.*.SD_RSP32 = k_cov_csd_bad_rsp32;
            reg.*.SD_RSP54 = k_cov_csd_bad_rsp54;
            reg.*.SD_RSP76 = k_cov_csd_bad_rsp76;
        },
        else => {
            reg.*.SD_RSP10 = k_cov_csd_v2_sdxc_rsp10;
            reg.*.SD_RSP32 = k_cov_csd_v2_sdxc_rsp32;
            reg.*.SD_RSP54 = k_cov_csd_v2_sdxc_rsp54;
            reg.*.SD_RSP76 = k_cov_csd_v2_sdxc_rsp76;
        },
    }
}

fn covClearRsp(reg: [*c]volatile c.r_sdhi_regs_t) void {
    reg.*.SD_RSP10 = 0;
    reg.*.SD_RSP32 = 0;
    reg.*.SD_RSP54 = 0;
    reg.*.SD_RSP76 = 0;
}

fn covDispatchCmd(reg: [*c]volatile c.r_sdhi_regs_t, cmd: u32) bool {
    switch (cmd) {
        0 => covClearRsp(reg),
        8 => {
            reg.*.SD_RSP10 = if (s_cov_mode == .cmd8_bad_echo) k_cov_cmd8_bad_echo else k_cov_cmd8_good_echo;
            reg.*.SD_RSP32 = 0;
            reg.*.SD_RSP54 = 0;
            reg.*.SD_RSP76 = 0;
        },
        k_t_cmd55_app => {
            if (s_cov_mode == .fail_cmd55) return false;
            reg.*.SD_RSP10 = 0;
        },
        k_t_acmd41_op_cond => {
            if (s_cov_mode == .fail_acmd41) return false;
            reg.*.SD_RSP10 = covOcrForMode(s_cov_mode);
        },
        2 => covClearRsp(reg),
        3 => reg.*.SD_RSP10 = k_cov_rca_rsp10_shifted,
        k_t_cmd9_send_csd => covSetCsd(reg, s_cov_mode),
        k_t_cmd7_select => reg.*.SD_RSP10 = 0,
        else => reg.*.SD_RSP10 = 0,
    }
    return true;
}

fn covSdcardStep() callconv(.c) void {
    const reg = c.ra8_sdhi(s_cov_inst);
    if (reg == null) return;

    const cmd = reg.*.SD_CMD;
    if (cmd > k_cov_sd_cmd_max_valid) return;
    if (!covDispatchCmd(reg, cmd)) return;

    reg.*.SD_INFO1 = reg.*.SD_INFO1 | 1;
    reg.*.SD_INFO2 = reg.*.SD_INFO2 | k_t_info2_ready;
    reg.*.SD_CMD = k_cov_sd_cmd_sentinel;
}

fn covHookArm(inst: u8, mode: CovHookMode) void {
    s_cov_inst = inst;
    s_cov_mode = mode;
    c.ra8_fake_mmio_set_poll_hook(covSdcardStep);
}

fn covHookDisarm() void {
    c.ra8_fake_mmio_set_poll_hook(null);
}

fn covPrep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_sdcard_deinit();
}

test "sdcard cov cmd8 echo mismatch" {
    covPrep();
    covHookArm(k_cov_test_inst, .cmd8_bad_echo);
    defer {
        covHookDisarm();
        _ = c.ra8_sdcard_deinit();
    }

    const cfg: c.ra8_sdcard_cfg_t = .{ .instance = k_cov_test_inst };
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_sdcard_init(&cfg));
}

test "sdcard cov acmd41 cmd55 fails" {
    covPrep();
    covHookArm(k_cov_test_inst, .fail_cmd55);
    defer {
        covHookDisarm();
        _ = c.ra8_sdcard_deinit();
    }

    const cfg: c.ra8_sdcard_cfg_t = .{ .instance = k_cov_test_inst };
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdcard_init(&cfg));
}

test "sdcard cov acmd41 fails" {
    covPrep();
    covHookArm(k_cov_test_inst, .fail_acmd41);
    defer {
        covHookDisarm();
        _ = c.ra8_sdcard_deinit();
    }

    const cfg: c.ra8_sdcard_cfg_t = .{ .instance = k_cov_test_inst };
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdcard_init(&cfg));
}

test "sdcard cov acmd41 busy exhausted" {
    covPrep();
    covHookArm(k_cov_test_inst, .acmd41_ocr_busy);
    defer {
        covHookDisarm();
        _ = c.ra8_sdcard_deinit();
    }

    const cfg: c.ra8_sdcard_cfg_t = .{ .instance = k_cov_test_inst };
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_sdcard_init(&cfg));
}

test "sdcard cov csd v1 sdsc card" {
    covPrep();
    covHookArm(k_cov_test_inst, .sdsc_v1);
    defer {
        covHookDisarm();
        _ = c.ra8_sdcard_deinit();
    }

    const cfg: c.ra8_sdcard_cfg_t = .{ .instance = k_cov_test_inst };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_init(&cfg));

    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_get_capacity(&cap));
    try std.testing.expectEqual(k_cov_csd_v1_expected_blocks, cap);

    var card_type: c.ra8_sdcard_card_type_t = c.k_ra8_sdcard_type_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_get_type(&card_type));
    try std.testing.expectEqual(c.k_ra8_sdcard_type_sdsc, card_type);

    var buf: [k_t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_read_blocks(0, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
}

test "sdcard cov csd v2 sdxc card" {
    covPrep();
    covHookArm(k_cov_test_inst, .sdxc_v2);
    defer {
        covHookDisarm();
        _ = c.ra8_sdcard_deinit();
    }

    const cfg: c.ra8_sdcard_cfg_t = .{ .instance = k_cov_test_inst };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_init(&cfg));

    var card_type: c.ra8_sdcard_card_type_t = c.k_ra8_sdcard_type_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_get_type(&card_type));
    try std.testing.expectEqual(c.k_ra8_sdcard_type_sdxc, card_type);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
}

test "sdcard cov deinit mstp timeout" {
    covPrep();
    covHookArm(k_cov_test_inst, .sdxc_v2);
    defer {
        covHookDisarm();
        c.ra8_fake_mmio_reset();
        _ = c.ra8_mstp_init();
        _ = c.ra8_sdcard_deinit();
    }

    const cfg: c.ra8_sdcard_cfg_t = .{ .instance = k_cov_test_inst };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdcard_deinit());

    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdcard_get_capacity(&cap));
}

test "sdcard cov csd unknown structure" {
    covPrep();
    covHookArm(k_cov_test_inst, .csd_bad_struct);
    defer {
        covHookDisarm();
        _ = c.ra8_sdcard_deinit();
    }

    const cfg: c.ra8_sdcard_cfg_t = .{ .instance = k_cov_test_inst };
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_sdcard_init(&cfg));

    var cap: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdcard_get_capacity(&cap));
}
