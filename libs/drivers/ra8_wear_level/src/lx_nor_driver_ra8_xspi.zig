//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! LevelX NOR driver implementation backed by the RA8 `ra8_xspi` HAL.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const lx_types = @import("ra8_wear_level").lx_abi_types;

const wl_opts = @import("wear_level_options");

pub const BoardHooks = struct {
    io_expander_set_octospi_active: ?*const fn () u16 = null,
    xspi_pins_init: ?*const fn () u16 = null,
};

var board_hooks: BoardHooks = .{};

pub fn setBoardHooks(next: BoardHooks) void {
    board_hooks = next;
}

pub fn resetBoardHooks() void {
    board_hooks = .{};
}

fn ioExpanderSetOctospiActive() u16 {
    if (board_hooks.io_expander_set_octospi_active) |f| return f();
    if (comptime wl_opts.has_board) {
        return @import("ra8_board_ek_ra8d2").abi.ra8_board_io_expander_set_octospi_active();
    }
    return fw_core.err.ok;
}

fn xspiPinsInit() u16 {
    if (board_hooks.xspi_pins_init) |f| return f();
    if (comptime wl_opts.has_board) {
        return @import("ra8_board_ek_ra8d2").abi.ra8_board_xspi_pins_init();
    }
    return fw_core.err.ok;
}

const tag = "LX_XSPI";

const ra8_lx_jedec_expected: u32 = 0x009D_5A1A;
const ra8_lx_xspi_instance: u8 = 0;
const ra8_lx_nor_total_blocks: u32 = 64;
const ra8_lx_nor_block_bytes: u32 = 4096;
const ra8_lx_nor_words_per_block: u32 = 1024;
const ra8_lx_nor_word_bytes: u32 = 4;
const ra8_lx_nor_base_addr: usize = 0x1000_0000;

const ra8_xspi_reset_settle_ms: u32 = 1;
const ra8_xspi_reset_form_1s: u8 = 1;
const ra8_xspi_reset_form_8d: u8 = 2;

const ra8_xspi_pin_count: usize = 12;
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

const PinRef = struct {
    port: u8,
    pin: u8,
};

const ra8_xspi_pin_refs = [ra8_xspi_pin_count]PinRef{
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

pub var rdid_observed: Observation = .{};
pub var pin_observed: [ra8_xspi_pin_count]PinObservation = @splat(.{});

var ra8_lx_nor_sector_buffer: [lx_types.lx_nor_sector_size]lx_types.ULONG = @splat(0);
var xspi_bus_ready: bool = false;

fn flashOffsetBytes(flash_address: *const lx_types.ULONG) u32 {
    const addr: usize = @intFromPtr(flash_address);
    return @intCast(addr - ra8_lx_nor_base_addr);
}

fn norRead(
    flash_address: ?*lx_types.ULONG,
    destination: ?*lx_types.ULONG,
    words: lx_types.ULONG,
) callconv(.c) lx_types.UINT {
    const faddr = flash_address orelse return lx_types.lx_error;
    const dst = destination orelse return lx_types.lx_error;
    if (words == 0) return lx_types.lx_error;
    const offset = flashOffsetBytes(faddr);
    const bytes: u32 = @as(u32, @intCast(words)) * ra8_lx_nor_word_bytes;
    const err = ra8_hal.abi.ra8_xspi_flash_read(
        ra8_lx_xspi_instance,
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
) callconv(.c) lx_types.UINT {
    const faddr = flash_address orelse return lx_types.lx_error;
    const src = source orelse return lx_types.lx_error;
    if (words == 0) return lx_types.lx_error;
    const offset = flashOffsetBytes(faddr);
    const bytes: u32 = @as(u32, @intCast(words)) * ra8_lx_nor_word_bytes;
    const err = ra8_hal.abi.ra8_xspi_flash_program(
        ra8_lx_xspi_instance,
        offset,
        @ptrCast(src),
        bytes,
    );
    return if (err == fw_core.err.ok) lx_types.lx_success else lx_types.lx_error;
}

fn norBlockErase(block: lx_types.ULONG, erase_count: lx_types.ULONG) callconv(.c) lx_types.UINT {
    _ = erase_count;
    if (block >= @as(lx_types.ULONG, ra8_lx_nor_total_blocks)) {
        return lx_types.lx_error;
    }
    const offset: u32 = @as(u32, @intCast(block)) * ra8_lx_nor_block_bytes;
    const err = ra8_hal.abi.ra8_xspi_flash_erase_sector(ra8_lx_xspi_instance, offset);
    return if (err == fw_core.err.ok) lx_types.lx_success else lx_types.lx_error;
}

fn norBlockErasedVerify(block: lx_types.ULONG) callconv(.c) lx_types.UINT {
    if (block >= @as(lx_types.ULONG, ra8_lx_nor_total_blocks)) {
        return lx_types.lx_error;
    }
    var offset: u32 = @as(u32, @intCast(block)) * ra8_lx_nor_block_bytes;
    var remain_words: u32 = ra8_lx_nor_words_per_block;
    while (remain_words > 0) {
        const chunk_words = @min(remain_words, @as(u32, lx_types.lx_nor_sector_size));
        const chunk_bytes = chunk_words * ra8_lx_nor_word_bytes;
        const err = ra8_hal.abi.ra8_xspi_flash_read(
            ra8_lx_xspi_instance,
            offset,
            @ptrCast(&ra8_lx_nor_sector_buffer[0]),
            chunk_bytes,
        );
        if (err != fw_core.err.ok) {
            return lx_types.lx_error;
        }
        var i: u32 = 0;
        while (i < chunk_words) : (i += 1) {
            if (ra8_lx_nor_sector_buffer[i] != lx_types.lx_all_ones) {
                return lx_types.lx_error;
            }
        }
        offset += chunk_bytes;
        remain_words -= chunk_words;
    }
    return lx_types.lx_success;
}

fn internalCaptureXspiPinState() void {
    for (ra8_xspi_pin_refs, 0..) |ref, idx| {
        pin_observed[idx] = .{
            .port = ref.port,
            .pin = ref.pin,
            .psel_observed = ra8_lx_pin_unobserved,
            .pmr_observed = ra8_lx_pin_unobserved,
            .pfs_raw = 0,
        };
        if (ref.port > soc.common.ra8_port_max or ref.pin > soc.common.ra8_pin_max) continue;
        const pfs = soc.pfs.ra8_pfs_pmn(ref.port, ref.pin) orelse continue;
        const raw: u32 = pfs.*;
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
    if (ra8_hal.abi.ra8_xspi_init(ra8_lx_xspi_instance, soc.ospi.ra8_xspi_lio_8d8d8d) != fw_core.err.ok) {
        fw_core.log.emitError(tag, "ra8_xspi_init 8d failed");
        return lx_types.lx_error;
    }
    rdid_observed.stage = @backingInt(Stage.reset_8d);
    const reset_8d = ra8_hal.abi.ra8_xspi_software_reset(ra8_lx_xspi_instance, ra8_xspi_reset_form_8d);
    rdid_observed.reset_8d_err = @intCast(reset_8d);
    fw_core.time.delayMs(ra8_xspi_reset_settle_ms);
    return lx_types.lx_success;
}

fn internalResetPhase1s() lx_types.UINT {
    rdid_observed.stage = @backingInt(Stage.init_1s);
    if (ra8_hal.abi.ra8_xspi_init(ra8_lx_xspi_instance, soc.ospi.ra8_xspi_lio_1s1s1s) != fw_core.err.ok) {
        fw_core.log.emitError(tag, "ra8_xspi_init 1s failed");
        return lx_types.lx_error;
    }
    rdid_observed.stage = @backingInt(Stage.reset_1s);
    const reset_1s = ra8_hal.abi.ra8_xspi_software_reset(ra8_lx_xspi_instance, ra8_xspi_reset_form_1s);
    rdid_observed.reset_1s_err = @intCast(reset_1s);
    fw_core.time.delayMs(ra8_xspi_reset_settle_ms);
    return lx_types.lx_success;
}

fn internalProbeRdid() lx_types.UINT {
    rdid_observed.stage = @backingInt(Stage.rdid);
    var jedec_id: u32 = 0;
    const rid_err = ra8_hal.abi.ra8_xspi_flash_read_id(ra8_lx_xspi_instance, &jedec_id);
    rdid_observed.rid_err = @intCast(rid_err);
    rdid_observed.jedec_id = jedec_id;
    if (rid_err != fw_core.err.ok) {
        fw_core.log.emitErrorVal(tag, "RDID transfer failed err", @intCast(rid_err));
        return lx_types.lx_error;
    }
    fw_core.log.emitInfoVal(tag, "RDID returned", jedec_id);
    if (jedec_id != ra8_lx_jedec_expected) {
        fw_core.log.emitErrorVal(tag, "RDID mismatch (expected 0x9D5A1A); got", jedec_id);
        return lx_types.lx_error;
    }
    return lx_types.lx_success;
}

fn internalBusInitOnce() lx_types.UINT {
    if (xspi_bus_ready) {
        return lx_types.lx_success;
    }

    internalStampObservedStart();
    _ = ioExpanderSetOctospiActive();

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

    nor_flash.lx_nor_flash_base_address = @ptrFromInt(ra8_lx_nor_base_addr);
    nor_flash.lx_nor_flash_total_blocks = @intCast(ra8_lx_nor_total_blocks);
    nor_flash.lx_nor_flash_words_per_block = @intCast(ra8_lx_nor_words_per_block);

    nor_flash.lx_nor_flash_driver_read = norRead;
    nor_flash.lx_nor_flash_driver_write = norWrite;
    nor_flash.lx_nor_flash_driver_block_erase = norBlockErase;
    nor_flash.lx_nor_flash_driver_block_erased_verify = norBlockErasedVerify;
    nor_flash.lx_nor_flash_sector_buffer = &ra8_lx_nor_sector_buffer;

    return lx_types.lx_success;
}
