//! SPDX-License-Identifier: MIT
//! Coverage-extension host tests for ra8_sdcard driver over fake SDHI MMIO.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

const Ra8SdhiBusWidth = u8;
const ra8_sdhi_bus_width_4bit: Ra8SdhiBusWidth = 4;
const Ra8SdcardCardType = u8;
const ra8_sdcard_type_unknown: Ra8SdcardCardType = 0;
const ra8_sdcard_type_sdsc: Ra8SdcardCardType = 1;
const ra8_sdcard_type_sdhc: Ra8SdcardCardType = 2;
const ra8_sdcard_type_sdxc: Ra8SdcardCardType = 3;

const Ra8SdcardCfg = extern struct {
    instance: u8 = 0,
    bus_width: Ra8SdhiBusWidth = 0,
};

const t_cmd7_select: u32 = 7;
const t_cmd9_send_csd: u32 = 9;
const t_acmd41_op_cond: u32 = 41;
const t_cmd55_app: u32 = 55;
const t_block_len: usize = 512;
const t_info2_ready: u32 = 0x300;

const cov_test_inst: u8 = 0;
const cov_sd_cmd_max_valid: u32 = 63;
const cov_sd_cmd_sentinel: u32 = 0xFF;

const cov_ocr_sdsc_ready: u32 = 0x80FF8000;
const cov_ocr_sdhc_ready: u32 = 0xC0FF8000;
const cov_ocr_not_ready: u32 = 0x00000000;

const cov_cmd8_good_echo: u32 = 0x000001AA;
const cov_cmd8_bad_echo: u32 = 0x00000000;
const cov_rca_rsp10_shifted: u32 = 0xABCD0000;

const cov_csd_v1_rsp76: u32 = 0x00000000;
const cov_csd_v1_rsp54: u32 = 0x00090000;
const cov_csd_v1_rsp32: u32 = 0x1FC00080;
const cov_csd_v1_rsp10: u32 = 0x00000000;
const cov_csd_v1_expected_blocks: u32 = 1024;

const cov_csd_v2_sdxc_rsp76: u32 = 0x40000000;
const cov_csd_v2_sdxc_rsp54: u32 = 0x00000001;
const cov_csd_v2_sdxc_rsp32: u32 = 0x00000000;
const cov_csd_v2_sdxc_rsp10: u32 = 0x00000000;

const cov_csd_bad_rsp76: u32 = 0x80000000;
const cov_csd_bad_rsp54: u32 = 0x00000000;
const cov_csd_bad_rsp32: u32 = 0x00000000;
const cov_csd_bad_rsp10: u32 = 0x00000000;

const CovHookMode = enum {
    cmd8_bad_echo,
    fail_cmd55,
    fail_acmd41,
    acmd41_ocr_busy,
    sdsc_v1,
    sdxc_v2,
    csd_bad_struct,
};

var cov_inst: u8 = cov_test_inst;
var cov_mode: CovHookMode = .sdxc_v2;

fn covOcrForMode(mode: CovHookMode) u32 {
    return switch (mode) {
        .sdsc_v1 => cov_ocr_sdsc_ready,
        .acmd41_ocr_busy => cov_ocr_not_ready,
        else => cov_ocr_sdhc_ready,
    };
}

fn covSetCsd(reg: ?*volatile soc.sdhi.RSdhiRegs, mode: CovHookMode) void {
    switch (mode) {
        .sdsc_v1 => {
            reg.?.*.SD_RSP10 = cov_csd_v1_rsp10;
            reg.?.*.SD_RSP32 = cov_csd_v1_rsp32;
            reg.?.*.SD_RSP54 = cov_csd_v1_rsp54;
            reg.?.*.SD_RSP76 = cov_csd_v1_rsp76;
        },
        .csd_bad_struct => {
            reg.?.*.SD_RSP10 = cov_csd_bad_rsp10;
            reg.?.*.SD_RSP32 = cov_csd_bad_rsp32;
            reg.?.*.SD_RSP54 = cov_csd_bad_rsp54;
            reg.?.*.SD_RSP76 = cov_csd_bad_rsp76;
        },
        else => {
            reg.?.*.SD_RSP10 = cov_csd_v2_sdxc_rsp10;
            reg.?.*.SD_RSP32 = cov_csd_v2_sdxc_rsp32;
            reg.?.*.SD_RSP54 = cov_csd_v2_sdxc_rsp54;
            reg.?.*.SD_RSP76 = cov_csd_v2_sdxc_rsp76;
        },
    }
}

fn covClearRsp(reg: ?*volatile soc.sdhi.RSdhiRegs) void {
    reg.?.*.SD_RSP10 = 0;
    reg.?.*.SD_RSP32 = 0;
    reg.?.*.SD_RSP54 = 0;
    reg.?.*.SD_RSP76 = 0;
}

fn covDispatchCmd(reg: ?*volatile soc.sdhi.RSdhiRegs, cmd: u32) bool {
    switch (cmd) {
        0 => covClearRsp(reg),
        8 => {
            reg.?.*.SD_RSP10 = if (cov_mode == .cmd8_bad_echo) cov_cmd8_bad_echo else cov_cmd8_good_echo;
            reg.?.*.SD_RSP32 = 0;
            reg.?.*.SD_RSP54 = 0;
            reg.?.*.SD_RSP76 = 0;
        },
        t_cmd55_app => {
            if (cov_mode == .fail_cmd55) return false;
            reg.?.*.SD_RSP10 = 0;
        },
        t_acmd41_op_cond => {
            if (cov_mode == .fail_acmd41) return false;
            reg.?.*.SD_RSP10 = covOcrForMode(cov_mode);
        },
        2 => covClearRsp(reg),
        3 => reg.?.*.SD_RSP10 = cov_rca_rsp10_shifted,
        t_cmd9_send_csd => covSetCsd(reg, cov_mode),
        t_cmd7_select => reg.?.*.SD_RSP10 = 0,
        else => reg.?.*.SD_RSP10 = 0,
    }
    return true;
}

fn covSdcardStep() void {
    const reg = soc.sdhi.ra8_sdhi(cov_inst);
    if (reg == null) return;
    // SD_INFO2.SD_CLK_CTRLEN (bit 13) is a hardware RO status bit asserted when idle.
    reg.?.*.SD_INFO2 = reg.?.*.SD_INFO2 | (1 << 13);

    const cmd = reg.?.*.SD_CMD;
    if (cmd > cov_sd_cmd_max_valid) return;
    if (!covDispatchCmd(reg, cmd)) return;

    reg.?.*.SD_INFO1 = reg.?.*.SD_INFO1 | 1;
    reg.?.*.SD_INFO2 = reg.?.*.SD_INFO2 | t_info2_ready;
    reg.?.*.SD_CMD = cov_sd_cmd_sentinel;
}

fn covHookArm(inst: u8, mode: CovHookMode) void {
    cov_inst = inst;
    cov_mode = mode;
    mocks.ra8_fake_mmio_set_poll_hook(covSdcardStep);
}

fn covHookDisarm() void {
    mocks.ra8_fake_mmio_set_poll_hook(null);
}

fn covPrep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = ext_ic.abi.ra8_sdcard_deinit();
}

test "sdcard cov cmd8 echo mismatch" {
    covPrep();
    covHookArm(cov_test_inst, .cmd8_bad_echo);
    defer {
        covHookDisarm();
        _ = ext_ic.abi.ra8_sdcard_deinit();
    }

    const cfg: Ra8SdcardCfg = .{ .instance = cov_test_inst };
    try std.testing.expectEqual(fw_core.err.hw_init_failed, ext_ic.abi.ra8_sdcard_init(&cfg));
}

test "sdcard cov acmd41 cmd55 fails" {
    covPrep();
    covHookArm(cov_test_inst, .fail_cmd55);
    defer {
        covHookDisarm();
        _ = ext_ic.abi.ra8_sdcard_deinit();
    }

    const cfg: Ra8SdcardCfg = .{ .instance = cov_test_inst };
    try std.testing.expectEqual(fw_core.err.hw_timeout, ext_ic.abi.ra8_sdcard_init(&cfg));
}

test "sdcard cov acmd41 fails" {
    covPrep();
    covHookArm(cov_test_inst, .fail_acmd41);
    defer {
        covHookDisarm();
        _ = ext_ic.abi.ra8_sdcard_deinit();
    }

    const cfg: Ra8SdcardCfg = .{ .instance = cov_test_inst };
    try std.testing.expectEqual(fw_core.err.hw_timeout, ext_ic.abi.ra8_sdcard_init(&cfg));
}

test "sdcard cov acmd41 busy exhausted" {
    covPrep();
    covHookArm(cov_test_inst, .acmd41_ocr_busy);
    defer {
        covHookDisarm();
        _ = ext_ic.abi.ra8_sdcard_deinit();
    }

    const cfg: Ra8SdcardCfg = .{ .instance = cov_test_inst };
    try std.testing.expectEqual(fw_core.err.hw_init_failed, ext_ic.abi.ra8_sdcard_init(&cfg));
}

test "sdcard cov csd v1 sdsc card" {
    covPrep();
    covHookArm(cov_test_inst, .sdsc_v1);
    defer {
        covHookDisarm();
        _ = ext_ic.abi.ra8_sdcard_deinit();
    }

    const cfg: Ra8SdcardCfg = .{ .instance = cov_test_inst };
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_init(&cfg));

    var cap: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_get_capacity(&cap));
    try std.testing.expectEqual(cov_csd_v1_expected_blocks, cap);

    var card_type: Ra8SdcardCardType = ra8_sdcard_type_unknown;
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_get_type(&card_type));
    try std.testing.expectEqual(ra8_sdcard_type_sdsc, card_type);

    var buf: [t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_read_blocks(0, &buf, 1));
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_deinit());
}

test "sdcard cov csd v2 sdxc card" {
    covPrep();
    covHookArm(cov_test_inst, .sdxc_v2);
    defer {
        covHookDisarm();
        _ = ext_ic.abi.ra8_sdcard_deinit();
    }

    const cfg: Ra8SdcardCfg = .{ .instance = cov_test_inst };
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_init(&cfg));

    var card_type: Ra8SdcardCardType = ra8_sdcard_type_unknown;
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_get_type(&card_type));
    try std.testing.expectEqual(ra8_sdcard_type_sdxc, card_type);
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_deinit());
}

test "sdcard cov deinit mstp timeout" {
    covPrep();
    covHookArm(cov_test_inst, .sdxc_v2);
    defer {
        covHookDisarm();
        mocks.ra8_fake_mmio_reset();
        _ = hal.abi.ra8_mstp_init();
        _ = ext_ic.abi.ra8_sdcard_deinit();
    }

    const cfg: Ra8SdcardCfg = .{ .instance = cov_test_inst };
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_init(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(fw_core.err.invalid_state, ext_ic.abi.ra8_sdcard_deinit());

    var cap: u32 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_state, ext_ic.abi.ra8_sdcard_get_capacity(&cap));
}

test "sdcard cov csd unknown structure" {
    covPrep();
    covHookArm(cov_test_inst, .csd_bad_struct);
    defer {
        covHookDisarm();
        _ = ext_ic.abi.ra8_sdcard_deinit();
    }

    const cfg: Ra8SdcardCfg = .{ .instance = cov_test_inst };
    try std.testing.expectEqual(fw_core.err.hw_init_failed, ext_ic.abi.ra8_sdcard_init(&cfg));

    var cap: u32 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_state, ext_ic.abi.ra8_sdcard_get_capacity(&cap));
}
