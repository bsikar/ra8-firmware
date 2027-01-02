//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Board-independent NOR flash driver backed by the RA8 `ra8_xspi` HAL.
//! Board-specific pin routing, IO-expander muxing, XSPI instance, JEDEC ID,
//! and NOR flash geometry are injected via `BoardHooks` and `Config` rather
//! than importing any board package.

const builtin = @import("builtin");
const std = @import("std");
const fw_core = @import("fw_core");
const ra8_hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const wl = @import("ra8_wear_level");
const wl_nor = @import("ra8_wear_level_nor");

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
        next.block_bytes < 4 or
        (next.block_bytes % 4) != 0)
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

/// Reset cached bus readiness so the next `init()` call re-runs board hooks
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

const tag = "XSPI_NOR";

const ra8_xspi_reset_form_1s: u8 = 1;
const ra8_xspi_reset_form_8d: u8 = 2;

const pin_unobserved: u8 = 0xFF;
const pfs_psel_mask: u32 = 0x1F;
const ra8_xspi_rdid_magic: u32 = 0x4449_4452; // 'R','D','I','D'

pub const Stage = enum(u32) {
    none = 0,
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
    stage: u32 = 0,
    reset_8d_err: u32 = 0,
    reset_1s_err: u32 = 0,
    rid_err: u32 = 0,
    jedec_id: u32 = 0,
};

pub const PinObservation = extern struct {
    port: u8 = pin_unobserved,
    pin: u8 = pin_unobserved,
    psel_observed: u8 = pin_unobserved,
    pmr_observed: u8 = pin_unobserved,
    pfs_raw: u32 = 0,
};

pub var rdid_observed: Observation = .{};
pub var pin_observed: [ra8_xspi_pin_count]PinObservation = @splat(.{});

var verify_scratch: [wl_nor.sector_bytes]u8 = @splat(0);
var xspi_bus_ready: bool = false;

fn totalFlashBytes() u64 {
    return @as(u64, driver_cfg.total_blocks) * @as(u64, driver_cfg.block_bytes);
}

fn norRead(_: ?*anyopaque, byte_offset: u64, dst: []u8) wl.Error!void {
    if (dst.len == 0) return wl.Error.OutOfRange;
    const end = std.math.add(u64, byte_offset, @as(u64, dst.len)) catch return wl.Error.OutOfRange;
    if (end > totalFlashBytes()) return wl.Error.OutOfRange;
    const offset = std.math.cast(u32, byte_offset) orelse return wl.Error.OutOfRange;
    const bytes = std.math.cast(u32, dst.len) orelse return wl.Error.OutOfRange;
    const err = hal_hooks.xspi_flash_read(driver_cfg.xspi_instance, offset, dst.ptr, bytes);
    if (err != fw_core.err.ok) return wl.Error.DriverError;
}

fn norProgram(_: ?*anyopaque, byte_offset: u64, src: []const u8) wl.Error!void {
    if (src.len == 0) return wl.Error.OutOfRange;
    const end = std.math.add(u64, byte_offset, @as(u64, src.len)) catch return wl.Error.OutOfRange;
    if (end > totalFlashBytes()) return wl.Error.OutOfRange;
    const offset = std.math.cast(u32, byte_offset) orelse return wl.Error.OutOfRange;
    const bytes = std.math.cast(u32, src.len) orelse return wl.Error.OutOfRange;
    const err = hal_hooks.xspi_flash_program(driver_cfg.xspi_instance, offset, src.ptr, bytes);
    if (err != fw_core.err.ok) return wl.Error.DriverError;
}

fn norBlockErase(_: ?*anyopaque, block: u32) wl.Error!void {
    if (block >= driver_cfg.total_blocks) return wl.Error.OutOfRange;
    const offset: u32 = block * driver_cfg.block_bytes;
    const err = hal_hooks.xspi_flash_erase_sector(driver_cfg.xspi_instance, offset);
    if (err != fw_core.err.ok) return wl.Error.DriverError;
}

fn norBlockErasedVerify(_: ?*anyopaque, block: u32) wl.Error!bool {
    if (block >= driver_cfg.total_blocks) return wl.Error.OutOfRange;
    var offset: u32 = block * driver_cfg.block_bytes;
    var remain: u32 = driver_cfg.block_bytes;
    while (remain > 0) {
        const chunk: u32 = @min(remain, @as(u32, verify_scratch.len));
        const err = hal_hooks.xspi_flash_read(
            driver_cfg.xspi_instance,
            offset,
            &verify_scratch,
            chunk,
        );
        if (err != fw_core.err.ok) return wl.Error.DriverError;
        for (verify_scratch[0..chunk]) |b| {
            if (b != 0xFF) return false;
        }
        offset += chunk;
        remain -= chunk;
    }
    return true;
}

fn internalCaptureXspiPinState() void {
    for (driver_cfg.pin_refs, 0..) |ref, idx| {
        pin_observed[idx] = .{
            .port = ref.port,
            .pin = ref.pin,
            .psel_observed = pin_unobserved,
            .pmr_observed = pin_unobserved,
            .pfs_raw = 0,
        };
        if (ref.port > soc.common.ra8_port_max or ref.pin > soc.common.ra8_pin_max) continue;
        const raw = hal_hooks.read_pfs(ref.port, ref.pin) orelse continue;
        pin_observed[idx].pfs_raw = raw;
        pin_observed[idx].psel_observed =
            @intCast((raw >> @as(u5, @intCast(soc.pfs.ra8_pfs_bit_psel0))) & pfs_psel_mask);
        pin_observed[idx].pmr_observed = if ((raw & soc.pfs.ra8_pfs_mask_pmr) != 0) 1 else 0;
    }
}

fn internalStampObservedStart() void {
    rdid_observed = .{
        .magic = ra8_xspi_rdid_magic,
        .stage = @backingInt(Stage.pins),
        .reset_8d_err = 0,
        .reset_1s_err = 0,
        .rid_err = 0,
        .jedec_id = 0,
    };
}

fn internalResetPhase8d() wl.Error!void {
    rdid_observed.stage = @backingInt(Stage.init_8d);
    if (hal_hooks.xspi_init(driver_cfg.xspi_instance, soc.ospi.ra8_xspi_lio_8d8d8d) != fw_core.err.ok) {
        fw_core.log.emitError(tag, "ra8_xspi_init 8d failed");
        return wl.Error.DriverError;
    }
    rdid_observed.stage = @backingInt(Stage.reset_8d);
    const reset_8d = hal_hooks.xspi_software_reset(driver_cfg.xspi_instance, ra8_xspi_reset_form_8d);
    rdid_observed.reset_8d_err = @intCast(reset_8d);
    hal_hooks.delay_ms(driver_cfg.reset_settle_ms);
}

fn internalResetPhase1s() wl.Error!void {
    rdid_observed.stage = @backingInt(Stage.init_1s);
    if (hal_hooks.xspi_init(driver_cfg.xspi_instance, soc.ospi.ra8_xspi_lio_1s1s1s) != fw_core.err.ok) {
        fw_core.log.emitError(tag, "ra8_xspi_init 1s failed");
        return wl.Error.DriverError;
    }
    rdid_observed.stage = @backingInt(Stage.reset_1s);
    const reset_1s = hal_hooks.xspi_software_reset(driver_cfg.xspi_instance, ra8_xspi_reset_form_1s);
    rdid_observed.reset_1s_err = @intCast(reset_1s);
    hal_hooks.delay_ms(driver_cfg.reset_settle_ms);
}

fn internalProbeRdid() wl.Error!void {
    rdid_observed.stage = @backingInt(Stage.rdid);
    var jedec_id: u32 = 0;
    const rid_err = hal_hooks.xspi_flash_read_id(driver_cfg.xspi_instance, &jedec_id);
    rdid_observed.rid_err = @intCast(rid_err);
    rdid_observed.jedec_id = jedec_id;
    if (rid_err != fw_core.err.ok) {
        fw_core.log.emitErrorVal(tag, "ra8_xspi_flash_read_id failed", rid_err);
        return wl.Error.DriverError;
    }
    fw_core.log.emitInfoVal(tag, "RDID returned", jedec_id);
    if (driver_cfg.jedec_expected != 0) {
        if (jedec_id != driver_cfg.jedec_expected) {
            fw_core.log.emitErrorVal(tag, "RDID mismatch; got", jedec_id);
            return wl.Error.DriverError;
        }
    } else if (jedec_id == 0 or (jedec_id & 0x00FF_FFFF) == 0x00FF_FFFF) {
        fw_core.log.emitErrorVal(tag, "RDID invalid response", jedec_id);
        return wl.Error.DriverError;
    }
}

fn internalBusInitOnce() wl.Error!void {
    if (xspi_bus_ready) return;

    internalStampObservedStart();
    if (ioExpanderSetOctospiActive() != fw_core.err.ok) {
        fw_core.log.emitError(tag, "io expander octospi select failed");
        return wl.Error.DriverError;
    }

    if (xspiPinsInit() != fw_core.err.ok) {
        internalCaptureXspiPinState();
        fw_core.log.emitError(tag, "xspi pins init failed");
        return wl.Error.DriverError;
    }
    internalCaptureXspiPinState();

    try internalResetPhase8d();
    try internalResetPhase1s();
    try internalProbeRdid();

    rdid_observed.stage = @backingInt(Stage.done);
    xspi_bus_ready = true;
}

/// Bring up the configured XSPI NOR flash bus (once) and return a native
/// `ra8_wear_level.NorDriver` + flash geometry.
pub fn init() wl.Error!wl_nor.DriverGeometry {
    try internalBusInitOnce();
    return .{
        .driver = .{
            .ctx = null,
            .readFn = norRead,
            .programFn = norProgram,
            .eraseBlockFn = norBlockErase,
            .verifyErasedFn = norBlockErasedVerify,
        },
        .total_blocks = driver_cfg.total_blocks,
        .block_size = driver_cfg.block_bytes,
        .verify_erased = true,
    };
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

        const geom = try init();
        try testing.expectEqualStrings("EPIRIRD", seq_buf[0..seq_len]);
        try testing.expectEqual(@as(u8, 1), last_inst);
        try testing.expectEqual(@as(u32, 4), geom.total_blocks);
        try testing.expectEqual(@as(u32, 4096), geom.block_size);
        try testing.expectEqual(@as(u8, 0x1C), pin_observed[0].psel_observed);
        try testing.expectEqual(@as(u8, 1), pin_observed[0].pmr_observed);

        // Verify program -> read -> erased-verify false -> erase -> erased-verify true.
        const wr = [_]u8{ 0x44, 0x33, 0x22, 0x11, 0x88, 0x77, 0x66, 0x55 };
        var rd: [8]u8 = @splat(0);
        try geom.driver.program(4096, &wr);
        try testing.expectEqual(@as(u32, 4096), last_offset);
        try geom.driver.read(4096, &rd);
        try testing.expectEqualSlices(u8, &wr, &rd);
        try testing.expect(!(try geom.driver.verifyErasedFn.?(geom.driver.ctx, 1)));
        try geom.driver.eraseBlock(1);
        try testing.expect(try geom.driver.verifyErasedFn.?(geom.driver.ctx, 1));

        // Out-of-bounds block and empty/overflow slices rejected.
        try testing.expectError(wl.Error.OutOfRange, geom.driver.eraseBlock(4));
        try testing.expectError(wl.Error.OutOfRange, geom.driver.read(4096, &[_]u8{}));
        try testing.expectError(wl.Error.OutOfRange, geom.driver.program(4096, &[_]u8{}));
        try testing.expectError(wl.Error.OutOfRange, geom.driver.read(4 * 4096, &rd));
    }

    test "BoardHooks failure and JEDEC mismatch abort bring-up cleanly" {
        resetMocks();
        defer resetHalHooks();

        setBoardHooks(.{
            .io_expander_set_octospi_active = mockExpander,
            .xspi_pins_init = mockPinsInit,
        });
        mock_pins_err = fw_core.err.invalid_state;
        try testing.expectError(wl.Error.DriverError, init());
        try testing.expectEqualStrings("EP", seq_buf[0..seq_len]);

        resetMocks();
        mock_jedec = 0x0012_3456;
        try testing.expectError(wl.Error.DriverError, init());
        try testing.expectEqual(@as(u32, 0x0012_3456), rdid_observed.jedec_id);

        // Wildcard jedec_expected = 0 accepts any valid flash ID, rejects 0 / 0xFFFFFF.
        resetMocks();
        try testing.expectEqual(fw_core.err.ok, setConfig(.{ .jedec_expected = 0 }));
        mock_jedec = 0x0012_3456;
        _ = try init();

        resetMocks();
        try testing.expectEqual(fw_core.err.ok, setConfig(.{ .jedec_expected = 0 }));
        mock_jedec = 0x00FF_FFFF;
        try testing.expectError(wl.Error.DriverError, init());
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
