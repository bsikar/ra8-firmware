//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for the ra8_sdcard driver over fake SDHI MMIO.
//!
//! Deterministic SD command servicing via the ra8_fake_mmio poll-hook -- no
//! wall-clock timer, no servicer thread. The hook decodes each command from the
//! driver's SD_CMD write on its OWN poll thread and gates each response behind
//! a sentinel so a command is served exactly once: after responding it writes
//! SD_CMD = k_sdcard_srv_cmd_done (> the max valid SD command index), so it does
//! nothing until ra8_sdhi_send_command writes the next real command. It also
//! holds SD_INFO2.BRE/BWE asserted every poll for the block read/write FIFO
//! drains.

const std = @import("std");
const c = @import("storage_api");

const k_t_cmd9_send_csd: u32 = 9;
const k_t_acmd41_op_cond: u32 = 41;
const k_t_cmd55_app: u32 = 55;
const k_t_block_len: usize = 512;

const k_ra8_sdcard_test_inst: u8 = 0;
const k_ra8_sdcard_test_bad_inst: u8 = 9;
const k_ra8_sdcard_test_cmd8_echo: u32 = 0x000001AA;
const k_ra8_sdcard_test_ocr_ready: u32 = 0xC0FF8000;
const k_ra8_sdcard_test_rca: u32 = 0xABCD;
const k_ra8_sdcard_test_csd_w0: u32 = 0x00000000;
const k_ra8_sdcard_test_csd_w1: u32 = 0xF0000000;
const k_ra8_sdcard_test_csd_w2: u32 = 0x00000000;
const k_ra8_sdcard_test_csd_w3: u32 = 0x40000000;
/// (C_SIZE + 1) * 1024
const k_ra8_sdcard_test_expected_blocks: u32 = (0xF000 + 1) * 1024;

/// SD_INFO1.RSPEND (bit 0).
const k_sdcard_srv_rspend: u32 = 0x00000001;
/// SD_INFO2.BRE | BWE (bits 9:8).
const k_sdcard_srv_brebwe: u32 = 0x00000300;
/// Highest valid SD command index.
const k_sdcard_srv_cmd_max: u32 = 63;
/// Sentinel: command already served.
const k_sdcard_srv_cmd_done: u32 = 0xFFFFFFFF;

/// When true the CMD55 mock withholds APP_CMD, forcing a 4-bit decline.
var s_decline_4bit: bool = false;
/// SDHI instance the poll-hook operates on.
var s_srv_inst: u8 = 0;

/// Load SD_RSP10..76 with the per-command response the driver expects.
fn sdcardSrvRespond(reg: anytype, cmd: u32) void {
    switch (cmd) {
        // CMD8 R7: echoes the low 12 bits of the argument.
        8 => {
            reg.?.*.SD_RSP10 = k_ra8_sdcard_test_cmd8_echo;
            reg.?.*.SD_RSP32 = 0;
            reg.?.*.SD_RSP54 = 0;
            reg.?.*.SD_RSP76 = 0;
        },
        // ACMD41 R3: OCR with busy-done + CCS bits set.
        k_t_acmd41_op_cond => reg.?.*.SD_RSP10 = k_ra8_sdcard_test_ocr_ready,
        // CMD3 R6: RCA in upper 16 bits.
        3 => reg.?.*.SD_RSP10 = k_ra8_sdcard_test_rca << 16,
        // CMD9 R2: 128-bit CSD; rsp[3][31:30] is CSD_STRUCTURE.
        k_t_cmd9_send_csd => {
            reg.?.*.SD_RSP10 = k_ra8_sdcard_test_csd_w0;
            reg.?.*.SD_RSP32 = k_ra8_sdcard_test_csd_w1;
            reg.?.*.SD_RSP54 = k_ra8_sdcard_test_csd_w2;
            reg.?.*.SD_RSP76 = k_ra8_sdcard_test_csd_w3;
        },
        // ACMD6 SET_BUS_WIDTH R1: clean (no error bits).
        6 => reg.?.*.SD_RSP10 = 0,
        // CMD55 APP_CMD R1: echo APP_CMD unless a test forces a decline.
        k_t_cmd55_app => reg.?.*.SD_RSP10 = if (s_decline_4bit) 0 else c.k_ra8_sdhi_r1_app_cmd_mask,
        // CMD0/2/7 and block CMD17/24: response content unused.
        else => reg.?.*.SD_RSP10 = 0,
    }
}

/// Poll-hook body: respond to each SD command exactly once.
fn sdcardHook() callconv(.c) void {
    const reg = c.ra8_sdhi(s_srv_inst);
    if (reg == null) return;
    reg.?.*.SD_INFO2 = reg.?.*.SD_INFO2 | k_sdcard_srv_brebwe;
    const cmd: u32 = reg.?.*.SD_CMD;
    if (cmd <= k_sdcard_srv_cmd_max) {
        sdcardSrvRespond(reg, cmd);
        reg.?.*.SD_INFO1 = reg.?.*.SD_INFO1 | k_sdcard_srv_rspend;
        reg.?.*.SD_CMD = k_sdcard_srv_cmd_done;
    }
}

/// Install the SD command poll-hook for `inst`.
fn sdcardHookArm(inst: u8) void {
    s_srv_inst = inst;
    c.ra8_fake_mmio_set_poll_hook(sdcardHook);
}

/// Remove the SD command poll-hook.
fn sdcardHookDisarm() void {
    c.ra8_fake_mmio_set_poll_hook(null);
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    s_decline_4bit = false;
    // Force the driver back to clean state in case a prior test left it
    // initialized.
    _ = c.ra8_sdcard_deinit();
}

fn defaultCfg() c.Ra8SdcardCfg {
    return .{ .instance = k_ra8_sdcard_test_inst };
}

test "sdcard init: null cfg rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdcard_init(null));
}

test "sdcard deinit before init is a no-op" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
}

test "sdcard init: full SD init sequence succeeds" {
    prep();
    sdcardHookArm(k_ra8_sdcard_test_inst);
    const cfg = defaultCfg();
    const err = c.ra8_sdcard_init(&cfg);
    sdcardHookDisarm();
    try std.testing.expectEqual(c.k_ra8_ok, err);

    var blocks: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_get_capacity(&blocks));
    try std.testing.expectEqual(k_ra8_sdcard_test_expected_blocks, blocks);

    var card_type: c.Ra8SdcardCardType = c.k_ra8_sdcard_type_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_get_type(&card_type));
    try std.testing.expect(card_type == c.k_ra8_sdcard_type_sdhc or card_type == c.k_ra8_sdcard_type_sdxc);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
}

test "sdcard init: double init returns invalid_state" {
    prep();
    sdcardHookArm(k_ra8_sdcard_test_inst);
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdcard_init(&cfg));
    sdcardHookDisarm();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
}

test "sdcard init: bad instance" {
    prep();
    const cfg: c.Ra8SdcardCfg = .{ .instance = k_ra8_sdcard_test_bad_inst };
    // SDHI init rejects out-of-range instances with k_ra8_err_null_ptr.
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdcard_init(&cfg));
}

test "sdcard init: no RSPEND -> SDHI propagates timeout" {
    prep();
    // No poll-hook installed, so SD_INFO1.RSPEND never asserts and the SDHI
    // send_command spin budget eventually exits with hw_timeout. Proves the
    // driver propagates underlying SDHI failures rather than masking them.
    const cfg = defaultCfg();
    try std.testing.expect(c.ra8_sdcard_init(&cfg) != c.k_ra8_ok);
}

test "sdcard read/write before init rejected" {
    prep();
    var buf: [k_t_block_len]u8 = @splat(0);
    var blocks: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdcard_read_blocks(0, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdcard_write_blocks(0, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdcard_get_capacity(&blocks));
    var card_type: c.Ra8SdcardCardType = c.k_ra8_sdcard_type_unknown;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdcard_get_type(&card_type));
}

test "sdcard read/write null args rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdcard_read_blocks(0, null, 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdcard_write_blocks(0, null, 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdcard_get_capacity(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdcard_get_type(null));
}

test "sdcard read/write count=0 rejected" {
    prep();
    var buf: [1]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdcard_read_blocks(0, &buf, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdcard_write_blocks(0, &buf, 0));
}

test "sdcard read/write after init: pass through to SDHI" {
    prep();
    sdcardHookArm(k_ra8_sdcard_test_inst);
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_init(&cfg));

    // Single block read at LBA 0. The SDHI mock returns whatever SD_BUF0
    // holds; only the return code matters here.
    var buf: [k_t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_read_blocks(0, &buf, 1));

    // Single block write.
    for (&buf, 0..) |*b, i| b.* = @truncate(i);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_write_blocks(1, &buf, 1));

    sdcardHookDisarm();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
}

test "sdcard read/write past capacity rejected" {
    prep();
    sdcardHookArm(k_ra8_sdcard_test_inst);
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_init(&cfg));
    sdcardHookDisarm();

    var buf: [k_t_block_len]u8 = @splat(0);
    // Capacity is k_ra8_sdcard_test_expected_blocks. Reading from the very
    // last block with a span of 2 must overflow.
    const lba: u32 = k_ra8_sdcard_test_expected_blocks - 1;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_sdcard_read_blocks(lba, &buf, 2));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_sdcard_write_blocks(lba, &buf, 2));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
}

test "sdcard init: 4-bit config knob widens host via ACMD6" {
    prep();
    sdcardHookArm(k_ra8_sdcard_test_inst);
    const cfg: c.Ra8SdcardCfg = .{
        .instance = k_ra8_sdcard_test_inst,
        .bus_width = c.k_ra8_sdhi_bus_width_4bit,
    };
    const err = c.ra8_sdcard_init(&cfg);
    sdcardHookDisarm();
    try std.testing.expectEqual(c.k_ra8_ok, err);
    // Host SD_OPTION switched to the 4-bit encoding.
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_sdhi_option_bus_4bit),
        c.ra8_sdhi(k_ra8_sdcard_test_inst).?.*.SD_OPTION,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
}

test "sdcard init: declined 4-bit falls back to 1-bit, init ok" {
    prep();
    s_decline_4bit = true;
    sdcardHookArm(k_ra8_sdcard_test_inst);
    const cfg: c.Ra8SdcardCfg = .{
        .instance = k_ra8_sdcard_test_inst,
        .bus_width = c.k_ra8_sdhi_bus_width_4bit,
    };
    const err = c.ra8_sdcard_init(&cfg);
    sdcardHookDisarm();
    // Best-effort: init still succeeds even though the card declined.
    try std.testing.expectEqual(c.k_ra8_ok, err);
    // Host left at the 1-bit default (SD_OPTION unchanged).
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_sdhi_option_bus_1bit),
        c.ra8_sdhi(k_ra8_sdcard_test_inst).?.*.SD_OPTION,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
}
