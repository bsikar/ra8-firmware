//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Board-independent LevelX NOR driver implementation backed by the RA8
//! `ra8_xspi` HAL. Board-specific pin routing, IO-expander muxing, XSPI
//! instance, JEDEC ID, and NOR flash geometry are injected via `BoardHooks`
//! and `Config` rather than importing any board package.

const builtin = @import("builtin");
const std = @import("std");
const fw_core = @import("fw_core");
const ra8_hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const lx_types = @import("ra8_wear_level").lx_abi_types;

pub const ra8_xspi_pin_count: usize = 12;

pub const BoardHooks = struct {
    io_expander_set_octospi_active: ?*const fn () u16 = null,
    xspi_pins_init: ?*const fn () u16 = null,
};

pub const PinRef = struct {
    port: u8 = 0xFF,
    pin: u8 = 0xFF,
};

pub const default_pin_refs = [ra8_xspi_pin_count]PinRef{
    .{ .port = soc.common.ra8_port_1, .pin = soc.common.ra8_pin_4 }, // CS,  P104
    .{ .port = soc.common.ra8_port_8, .pin = soc.common.ra8_pin_8 }, // CK,  P808
    .{ .port = soc.common.ra8_port_8, .pin = soc.common.ra8_pin_1 }, // DQS, P801
    .{ .port = soc.common.ra8_port_1, .pin = soc.common.ra8_pin_0 }, // DQ0, P100
    .{ .port = soc.common.ra8_port_8, .pin = soc.common.ra8_pin_3 }, // DQ1, P803
    .{ .port = soc.common.ra8_port_1, .pin = soc.common.ra8_pin_3 }, // DQ2, P103
    .{ .port = soc.common.ra8_port_1, .pin = soc.common.ra8_pin_1 }, // DQ3, P101
    .{ .port = soc.common.ra8_port_1, .pin = soc.common.ra8_pin_2 }, // DQ4, P102
    .{ .port = soc.common.ra8_port_8, .pin = soc.common.ra8_pin_0 }, // DQ5, P800
    .{ .port = soc.common.ra8_port_8, .pin = soc.common.ra8_pin_2 }, // DQ6, P802
    .{ .port = soc.common.ra8_port_8, .pin = soc.common.ra8_pin_4 }, // DQ7, P804
    .{ .port = 0xFF, .pin = 0xFF }, // Reserved sentinel
};

/// Parameterized XSPI NOR geometry and probe configuration. Defaults match the
/// 64-block x 4 KiB OSPI NOR partition used on EK-RA8D2 (`IS25LX256` JEDEC ID
/// `0x009D_5A1A` on XSPI0 at `0x1000_0000`), and can be overridden for any
/// RA8 board or external NOR flash via `setConfig`.
pub const Config = struct {
    xspi_instance: u8 = 0,
    /// Expected 24-bit JEDEC ID returned by RDID. Set to `0` to accept any
    /// valid non-zero / non-`0x00FF_FFFF` flash response.
    jedec_expected: u32 = 0x009D_5A1A,
    total_blocks: u32 = 64,
    block_bytes: u32 = 4096,
    base_addr: usize = 0x1000_0000,
    reset_settle_ms: u32 = 1,
    pin_refs: [ra8_xspi_pin_count]PinRef = default_pin_refs,

    pub fn wordsPerBlock(self: Config) u32 {
        return self.block_bytes / ra8_lx_nor_word_bytes;
    }
};

/// Injectable HAL seam for host unit tests; defaults bind directly to
/// `ra8_hal.abi` and `fw_core.time`.
pub const HalHooks = struct {
    xspi_init: *const fn (u8, u32) u16 = defaultXspiInit,
    xspi_software_reset: *const fn (u8, u8) u16 = defaultXspiSoftwareReset,
    xspi_flash_read_id: *const fn (u8, *u32) u16 = defaultXspiFlashReadId,
    xspi_flash_read: *const fn (u8, u32, [*]u8, u32) u16 = defaultXspiFlashRead,
    xspi_flash_program: *const fn (u8, u32, [*]const u8, u32) u16 = defaultXspiFlashProgram,
    xspi_flash_erase_sector: *const fn (u8, u32) u16 = defaultXspiFlashEraseSector,
    delay_ms: *const fn (u32) void = defaultDelayMs,
    read_pfs: *const fn (u8, u8) ?u32 = defaultReadPfs,

    fn defaultXspiInit(inst: u8, proto: u32) u16 {
        return ra8_hal.abi.ra8_xspi_init(inst, proto);
    }
    fn defaultXspiSoftwareReset(inst: u8, form: u8) u16 {
        return ra8_hal.abi.ra8_xspi_software_reset(inst, form);
    }
    fn defaultXspiFlashReadId(inst: u8, out_id: *u32) u16 {
        return ra8_hal.abi.ra8_xspi_flash_read_id(inst, out_id);
    }
    fn defaultXspiFlashRead(inst: u8, offset: u32, dst: [*]u8, len: u32) u16 {
        return ra8_hal.abi.ra8_xspi_flash_read(inst, offset, dst, len);
    }
    fn defaultXspiFlashProgram(inst: u8, offset: u32, src: [*]const u8, len: u32) u16 {
        return ra8_hal.abi.ra8_xspi_flash_program(inst, offset, src, len);
    }
    fn defaultXspiFlashEraseSector(inst: u8, offset: u32) u16 {
        return ra8_hal.abi.ra8_xspi_flash_erase_sector(inst, offset);
    }
    fn defaultDelayMs(ms: u32) void {
        fw_core.time.delayMs(ms);
    }
    fn defaultReadPfs(port: u8, pin: u8) ?u32 {
        if (comptime builtin.os.tag != .freestanding) return null;
        const pfs = soc.pfs.ra8_pfs_pmn(port, pin) orelse return null;
        return pfs.*;
    }
};

var board_hooks: BoardHooks = .{};
var driver_cfg: Config = .{};
var hal_hooks: HalHooks = .{};

pub fn setBoardHooks(next: BoardHooks) void {
    board_hooks = next;
}

pub fn getBoardHooks() BoardHooks {
    return board_hooks;
}

pub fn resetBoardHooks() void {
    board_hooks = .{};
}

pub fn setConfig(next: Config) u16 {
    if (next.total_blocks == 0 or
        next.block_bytes < ra8_lx_nor_word_bytes or
        (next.block_bytes % ra8_lx_nor_word_bytes) != 0)
    {
        return fw_core.err.invalid_arg;
    }
    driver_cfg = next;
    xspi_bus_ready = false;
    return fw_core.err.ok;
}

pub fn getConfig() Config {
    return driver_cfg;
}

pub fn resetConfig() void {
    driver_cfg = .{};
    xspi_bus_ready = false;
}

pub fn setHalHooks(next: HalHooks) void {
    hal_hooks = next;
}

pub fn resetHalHooks() void {
    hal_hooks = .{};
}

/// Reset cached bus readiness so the next initialize call re-runs board hooks
/// and XSPI RDID bring-up (useful after power-cycling flash or in tests).
pub fn resetBusState() void {
    xspi_bus_ready = false;
    rdid_observed = .{};
    pin_observed = @splat(.{});
}

fn ioExpanderSetOctospiActive() u16 {
    if (board_hooks.io_expander_set_octospi_active) |f| return f();
    return fw_core.err.ok;
}

fn xspiPinsInit() u16 {
    if (board_hooks.xspi_pins_init) |f| return f();
    return fw_core.err.ok;
}

const tag = "LX_XSPI";

const ra8_lx_nor_word_bytes: u32 = @sizeOf(lx_types.ULONG);
const ra8_xspi_reset_form_1s: u8 = 1;
const ra8_xspi_reset_form_8d: u8 = 2;

const ra8_lx_pin_unobserved: u8 = 0xFF;
const ra8_lx_pfs_psel_mask: u32 = 0x1F;
const ra8_xspi_rdid_magic: u32 = 0x4449_4452; // 'R','D','I','D'

const Stage = enum(u32) {
    pins = 1,
    init_8d = 2,
    reset_8d = 3,
    init_1s = 4,
    reset_1s = 5,
    rdid = 6,
    done = 7,
};

pub const Observation = extern struct {
    magic: u32 = 0,
    call_count: u32 = 0,
    rid_err: u32 = 0,
    jedec_id: u32 = 0,
    reset_8d_err: u32 = 0,
    reset_1s_err: u32 = 0,
    stage: u32 = 0,
    reserved: u32 = 0,
};

pub const PinObservation = extern struct {
    port: u8 = 0,
    pin: u8 = 0,
    psel_observed: u8 = 0,
    pmr_observed: u8 = 0,
    pfs_raw: u32 = 0,
};

pub var rdid_observed: Observation = .{};
pub var pin_observed: [ra8_xspi_pin_count]PinObservation = @splat(.{});

var ra8_lx_nor_sector_buffer: [lx_types.lx_nor_sector_size]lx_types.ULONG = @splat(0);
var xspi_bus_ready: bool = false;

fn flashOffsetBytes(flash_address: *const lx_types.ULONG) ?u32 {
    const addr: usize = @intFromPtr(flash_address);
    if (addr < driver_cfg.base_addr) return null;
    const diff = addr - driver_cfg.base_addr;
    const total_bytes: u64 = @as(u64, driver_cfg.total_blocks) * @as(u64, driver_cfg.block_bytes);
    if (@as(u64, diff) >= total_bytes) return null;
    return @intCast(diff);
}

fn norRead(
    flash_address: ?*lx_types.ULONG,
    destination: ?*lx_types.ULONG,
    words: lx_types.ULONG,
) lx_types.UINT {
    const faddr = flash_address orelse return lx_types.lx_error;
    const dst = destination orelse return lx_types.lx_error;
    if (words == 0) return lx_types.lx_error;
    const offset = flashOffsetBytes(faddr) orelse return lx_types.lx_error;
    const bytes: u32 = @as(u32, @intCast(words)) * ra8_lx_nor_word_bytes;
    const err = hal_hooks.xspi_flash_read(
        driver_cfg.xspi_instance,
        offset,
        @ptrCast(dst),
        bytes,
    );
    return if (err == fw_core.err.ok) lx_types.lx_success else lx_types.lx_error;
}

fn norWrite(
    flash_address: ?*lx_types.ULONG,
    source: ?*lx_types.ULONG,
    words: lx_types.ULONG,
) lx_types.UINT {
    const faddr = flash_address orelse return lx_types.lx_error;
    const src = source orelse return lx_types.lx_error;
    if (words == 0) return lx_types.lx_error;
    const offset = flashOffsetBytes(faddr) orelse return lx_types.lx_error;
    const bytes: u32 = @as(u32, @intCast(words)) * ra8_lx_nor_word_bytes;
    const err = hal_hooks.xspi_flash_program(
        driver_cfg.xspi_instance,
        offset,
        @ptrCast(src),
        bytes,
    );
    return if (err == fw_core.err.ok) lx_types.lx_success else lx_types.lx_error;
}

fn norBlockErase(block: lx_types.ULONG, erase_count: lx_types.ULONG) lx_types.UINT {
    _ = erase_count;
    if (block >= @as(lx_types.ULONG, driver_cfg.total_blocks)) {
        return lx_types.lx_error;
    }
    const offset: u32 = @as(u32, @intCast(block)) * driver_cfg.block_bytes;
    const err = hal_hooks.xspi_flash_erase_sector(driver_cfg.xspi_instance, offset);
    return if (err == fw_core.err.ok) lx_types.lx_success else lx_types.lx_error;
}

fn norBlockErasedVerify(block: lx_types.ULONG) lx_types.UINT {
    if (block >= @as(lx_types.ULONG, driver_cfg.total_blocks)) {
        return lx_types.lx_error;
    }
    var offset: u32 = @as(u32, @intCast(block)) * driver_cfg.block_bytes;
    var remain_words: u32 = driver_cfg.wordsPerBlock();
    while (remain_words > 0) {
        const chunk_words = @min(remain_words, @as(u32, lx_types.lx_nor_sector_size));
        const chunk_bytes = chunk_words * ra8_lx_nor_word_bytes;
        const err = hal_hooks.xspi_flash_read(
            driver_cfg.xspi_instance,
            offset,
            @ptrCast(&ra8_lx_nor_sector_buffer[0]),
            chunk_bytes,
        );
        if (err != fw_core.err.ok) {
            return lx_types.lx_error;
        }
        const raw_bytes: [*]const u8 = @ptrCast(&ra8_lx_nor_sector_buffer[0]);
        for (raw_bytes[0..chunk_bytes]) |b| {
            if (b != 0xFF) {
                return lx_types.lx_error;
            }
        }
        offset += chunk_bytes;
        remain_words -= chunk_words;
    }
    return lx_types.lx_success;
}

fn internalCaptureXspiPinState() void {
    for (driver_cfg.pin_refs, 0..) |ref, idx| {
        pin_observed[idx] = .{
            .port = ref.port,
            .pin = ref.pin,
            .psel_observed = ra8_lx_pin_unobserved,
            .pmr_observed = ra8_lx_pin_unobserved,
            .pfs_raw = 0,
        };
        if (ref.port > soc.common.ra8_port_max or ref.pin > soc.common.ra8_pin_max) continue;
        const raw = hal_hooks.read_pfs(ref.port, ref.pin) orelse continue;
        pin_observed[idx].pfs_raw = raw;
        pin_observed[idx].psel_observed =
            @intCast((raw >> @as(u5, @intCast(soc.pfs.ra8_pfs_bit_psel0))) & ra8_lx_pfs_psel_mask);
        pin_observed[idx].pmr_observed =
            if ((raw & soc.pfs.ra8_pfs_mask_pmr) != 0) 1 else 0;
    }
}

fn internalStampObservedStart() void {
    rdid_observed.magic = ra8_xspi_rdid_magic;
    rdid_observed.call_count += 1;
    rdid_observed.rid_err = fw_core.err.ok;
    rdid_observed.jedec_id = 0;
    rdid_observed.reset_8d_err = fw_core.err.ok;
    rdid_observed.reset_1s_err = fw_core.err.ok;
    rdid_observed.stage = @backingInt(Stage.pins);
}

fn internalResetPhase8d() lx_types.UINT {
    rdid_observed.stage = @backingInt(Stage.init_8d);
    if (hal_hooks.xspi_init(driver_cfg.xspi_instance, soc.ospi.ra8_xspi_lio_8d8d8d) != fw_core.err.ok) {
        fw_core.log.emitError(tag, "ra8_xspi_init 8d failed");
        return lx_types.lx_error;
    }
    rdid_observed.stage = @backingInt(Stage.reset_8d);
    const reset_8d = hal_hooks.xspi_software_reset(driver_cfg.xspi_instance, ra8_xspi_reset_form_8d);
    rdid_observed.reset_8d_err = @intCast(reset_8d);
    hal_hooks.delay_ms(driver_cfg.reset_settle_ms);
    return lx_types.lx_success;
}

fn internalResetPhase1s() lx_types.UINT {
    rdid_observed.stage = @backingInt(Stage.init_1s);
    if (hal_hooks.xspi_init(driver_cfg.xspi_instance, soc.ospi.ra8_xspi_lio_1s1s1s) != fw_core.err.ok) {
        fw_core.log.emitError(tag, "ra8_xspi_init 1s failed");
        return lx_types.lx_error;
    }
    rdid_observed.stage = @backingInt(Stage.reset_1s);
    const reset_1s = hal_hooks.xspi_software_reset(driver_cfg.xspi_instance, ra8_xspi_reset_form_1s);
    rdid_observed.reset_1s_err = @intCast(reset_1s);
    hal_hooks.delay_ms(driver_cfg.reset_settle_ms);
    return lx_types.lx_success;
}

fn internalProbeRdid() lx_types.UINT {
    rdid_observed.stage = @backingInt(Stage.rdid);
    var jedec_id: u32 = 0;
    const rid_err = hal_hooks.xspi_flash_read_id(driver_cfg.xspi_instance, &jedec_id);
    rdid_observed.rid_err = @intCast(rid_err);
    rdid_observed.jedec_id = jedec_id;
    if (rid_err != fw_core.err.ok) {
        fw_core.log.emitErrorVal(tag, "RDID transfer failed err", @intCast(rid_err));
        return lx_types.lx_error;
    }
    fw_core.log.emitInfoVal(tag, "RDID returned", jedec_id);
    if (driver_cfg.jedec_expected != 0) {
        if (jedec_id != driver_cfg.jedec_expected) {
            fw_core.log.emitErrorVal(tag, "RDID mismatch; got", jedec_id);
            return lx_types.lx_error;
        }
    } else if (jedec_id == 0 or (jedec_id & 0x00FF_FFFF) == 0x00FF_FFFF) {
        fw_core.log.emitErrorVal(tag, "RDID invalid response", jedec_id);
        return lx_types.lx_error;
    }
    return lx_types.lx_success;
}

fn internalBusInitOnce() lx_types.UINT {
    if (xspi_bus_ready) {
        return lx_types.lx_success;
    }

    internalStampObservedStart();
    if (ioExpanderSetOctospiActive() != fw_core.err.ok) {
        fw_core.log.emitError(tag, "io expander octospi select failed");
        return lx_types.lx_error;
    }

    if (xspiPinsInit() != fw_core.err.ok) {
        internalCaptureXspiPinState();
        fw_core.log.emitError(tag, "xspi pin init failed");
        return lx_types.lx_error;
    }
    internalCaptureXspiPinState();

    const phase_a = internalResetPhase8d();
    if (phase_a != lx_types.lx_success) return phase_a;
    const phase_b = internalResetPhase1s();
    if (phase_b != lx_types.lx_success) return phase_b;
    const probe = internalProbeRdid();
    if (probe != lx_types.lx_success) return probe;

    rdid_observed.stage = @backingInt(Stage.done);
    xspi_bus_ready = true;
    return lx_types.lx_success;
}

/// LevelX NOR driver-initialise entry point bridging onto `ra8_xspi`.
pub fn lx_nor_driver_ra8_xspi_initialize(nor_flash_opt: ?*lx_types.LX_NOR_FLASH) lx_types.UINT {
    const nor_flash = nor_flash_opt orelse return lx_types.lx_error;

    const bus = internalBusInitOnce();
    if (bus != lx_types.lx_success) return bus;

    nor_flash.lx_nor_flash_base_address = @ptrFromInt(driver_cfg.base_addr);
    nor_flash.lx_nor_flash_total_blocks = @intCast(driver_cfg.total_blocks);
    nor_flash.lx_nor_flash_words_per_block = @intCast(driver_cfg.wordsPerBlock());

    nor_flash.lx_nor_flash_driver_read = norRead;
    nor_flash.lx_nor_flash_driver_write = norWrite;
    nor_flash.lx_nor_flash_driver_block_erase = norBlockErase;
    nor_flash.lx_nor_flash_driver_block_erased_verify = norBlockErasedVerify;
    nor_flash.lx_nor_flash_sector_buffer = &ra8_lx_nor_sector_buffer;

    return lx_types.lx_success;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const testing = std.testing;

    var seq_buf: [16]u8 = @splat(0);
    var seq_len: usize = 0;
    var mock_jedec: u32 = 0x009D_5A1A;
    var mock_pins_err: u16 = fw_core.err.ok;
    var mock_expander_err: u16 = fw_core.err.ok;
    var last_inst: u8 = 0xFF;
    var last_offset: u32 = 0;
    var last_bytes: u32 = 0;
    var fake_flash: [4096 * 4]u8 = @splat(0xFF);

    fn push(ch: u8) void {
        if (seq_len < seq_buf.len) {
            seq_buf[seq_len] = ch;
            seq_len += 1;
        }
    }

    fn resetMocks() void {
        seq_buf = @splat(0);
        seq_len = 0;
        mock_jedec = 0x009D_5A1A;
        mock_pins_err = fw_core.err.ok;
        mock_expander_err = fw_core.err.ok;
        last_inst = 0xFF;
        last_offset = 0;
        last_bytes = 0;
        @memset(&fake_flash, 0xFF);
        resetBoardHooks();
        resetConfig();
        resetBusState();
        setHalHooks(.{
            .xspi_init = mockXspiInit,
            .xspi_software_reset = mockXspiReset,
            .xspi_flash_read_id = mockXspiRdid,
            .xspi_flash_read = mockXspiRead,
            .xspi_flash_program = mockXspiProgram,
            .xspi_flash_erase_sector = mockXspiErase,
            .delay_ms = mockDelayMs,
            .read_pfs = mockReadPfs,
        });
    }

    fn mockExpander() u16 {
        push('E');
        return mock_expander_err;
    }

    fn mockPinsInit() u16 {
        push('P');
        return mock_pins_err;
    }

    fn mockXspiInit(inst: u8, _: u32) u16 {
        last_inst = inst;
        push('I');
        return fw_core.err.ok;
    }

    fn mockXspiReset(inst: u8, _: u8) u16 {
        last_inst = inst;
        push('R');
        return fw_core.err.ok;
    }

    fn mockXspiRdid(inst: u8, out_id: *u32) u16 {
        last_inst = inst;
        push('D');
        out_id.* = mock_jedec;
        return fw_core.err.ok;
    }

    fn mockXspiRead(inst: u8, offset: u32, dst: [*]u8, len: u32) u16 {
        last_inst = inst;
        last_offset = offset;
        last_bytes = len;
        if (offset + len > fake_flash.len) return fw_core.err.invalid_arg;
        @memcpy(dst[0..len], fake_flash[offset .. offset + len]);
        return fw_core.err.ok;
    }

    fn mockXspiProgram(inst: u8, offset: u32, src: [*]const u8, len: u32) u16 {
        last_inst = inst;
        last_offset = offset;
        last_bytes = len;
        if (offset + len > fake_flash.len) return fw_core.err.invalid_arg;
        @memcpy(fake_flash[offset .. offset + len], src[0..len]);
        return fw_core.err.ok;
    }

    fn mockXspiErase(inst: u8, offset: u32) u16 {
        last_inst = inst;
        last_offset = offset;
        if (offset + driver_cfg.block_bytes > fake_flash.len) return fw_core.err.invalid_arg;
        @memset(fake_flash[offset .. offset + driver_cfg.block_bytes], 0xFF);
        return fw_core.err.ok;
    }

    fn mockDelayMs(_: u32) void {}

    fn mockReadPfs(port: u8, pin: u8) ?u32 {
        _ = .{ port, pin };
        return (@as(u32, 0x1C) << @as(u5, @intCast(soc.pfs.ra8_pfs_bit_psel0))) | soc.pfs.ra8_pfs_mask_pmr;
    }

    test "custom BoardHooks and Config drive XSPI bring-up and NOR geometry without ek_ra8d2" {
        resetMocks();
        defer resetHalHooks();

        setBoardHooks(.{
            .io_expander_set_octospi_active = mockExpander,
            .xspi_pins_init = mockPinsInit,
        });
        mock_jedec = 0x00EF_4018;
        try testing.expectEqual(fw_core.err.ok, setConfig(.{
            .xspi_instance = 1,
            .jedec_expected = 0x00EF_4018,
            .total_blocks = 4,
            .block_bytes = 4096,
            .base_addr = 0x9000_0000,
            .reset_settle_ms = 2,
        }));

        var nor: lx_types.LX_NOR_FLASH = std.mem.zeroes(lx_types.LX_NOR_FLASH);
        try testing.expectEqual(lx_types.lx_success, lx_nor_driver_ra8_xspi_initialize(&nor));
        try testing.expectEqualStrings("EPIRIRD", seq_buf[0..seq_len]);
        try testing.expectEqual(@as(u8, 1), last_inst);
        try testing.expectEqual(@as(lx_types.ULONG, 4), nor.lx_nor_flash_total_blocks);
        try testing.expectEqual(@as(lx_types.ULONG, 4096 / @sizeOf(lx_types.ULONG)), nor.lx_nor_flash_words_per_block);
        try testing.expectEqual(@as(usize, 0x9000_0000), @intFromPtr(nor.lx_nor_flash_base_address));
        try testing.expectEqual(@as(u8, 0x1C), pin_observed[0].psel_observed);
        try testing.expectEqual(@as(u8, 1), pin_observed[0].pmr_observed);

        // Verify write -> read -> erased-verify fails -> erase -> erased-verify passes.
        var wr_words = [_]lx_types.ULONG{ 0x1122_3344, 0x5566_7788 };
        var rd_words = [_]lx_types.ULONG{ 0, 0 };
        const blk1_addr: *lx_types.ULONG = @ptrFromInt(0x9000_0000 + 4096);
        try testing.expectEqual(lx_types.lx_success, nor.lx_nor_flash_driver_write.?(blk1_addr, &wr_words[0], 2));
        try testing.expectEqual(@as(u32, 4096), last_offset);
        try testing.expectEqual(lx_types.lx_success, nor.lx_nor_flash_driver_read.?(blk1_addr, &rd_words[0], 2));
        try testing.expectEqualSlices(lx_types.ULONG, &wr_words, &rd_words);
        try testing.expectEqual(lx_types.lx_error, nor.lx_nor_flash_driver_block_erased_verify.?(1));
        try testing.expectEqual(lx_types.lx_success, nor.lx_nor_flash_driver_block_erase.?(1, 1));
        try testing.expectEqual(lx_types.lx_success, nor.lx_nor_flash_driver_block_erased_verify.?(1));
        // Out-of-bounds block rejected.
        try testing.expectEqual(lx_types.lx_error, nor.lx_nor_flash_driver_block_erase.?(4, 1));
    }

    test "BoardHooks failure and JEDEC mismatch abort bring-up cleanly" {
        resetMocks();
        defer resetHalHooks();

        setBoardHooks(.{
            .io_expander_set_octospi_active = mockExpander,
            .xspi_pins_init = mockPinsInit,
        });
        mock_pins_err = fw_core.err.invalid_state;
        var nor: lx_types.LX_NOR_FLASH = std.mem.zeroes(lx_types.LX_NOR_FLASH);
        try testing.expectEqual(lx_types.lx_error, lx_nor_driver_ra8_xspi_initialize(&nor));
        try testing.expectEqualStrings("EP", seq_buf[0..seq_len]);

        resetMocks();
        mock_jedec = 0x0012_3456;
        try testing.expectEqual(lx_types.lx_error, lx_nor_driver_ra8_xspi_initialize(&nor));
        try testing.expectEqual(@as(u32, 0x0012_3456), rdid_observed.jedec_id);

        // Wildcard jedec_expected = 0 accepts any valid flash ID, rejects 0 / 0xFFFFFF.
        resetMocks();
        try testing.expectEqual(fw_core.err.ok, setConfig(.{ .jedec_expected = 0 }));
        mock_jedec = 0x0012_3456;
        try testing.expectEqual(lx_types.lx_success, lx_nor_driver_ra8_xspi_initialize(&nor));

        resetMocks();
        try testing.expectEqual(fw_core.err.ok, setConfig(.{ .jedec_expected = 0 }));
        mock_jedec = 0x00FF_FFFF;
        try testing.expectEqual(lx_types.lx_error, lx_nor_driver_ra8_xspi_initialize(&nor));
    }

    test "setConfig rejects invalid NOR geometry" {
        resetMocks();
        defer resetHalHooks();

        try testing.expectEqual(fw_core.err.invalid_arg, setConfig(.{ .total_blocks = 0 }));
        try testing.expectEqual(fw_core.err.invalid_arg, setConfig(.{ .block_bytes = 0 }));
        try testing.expectEqual(fw_core.err.invalid_arg, setConfig(.{ .block_bytes = 3 }));
        try testing.expectEqual(fw_core.err.invalid_arg, setConfig(.{ .block_bytes = 4098 }));
    }
};
