//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! LevelX NOR driver implementation backed by the RA8 `ra8_xspi` HAL
//! (`port/levelx/inc/lx_nor_driver_ra8_xspi.h`).

const std = @import("std");
const c = @import("c");

const tag: [*:0]const u8 = "LX_XSPI";

const k_ra8_lx_jedec_expected: u32 = 0x009D_5A1A;
const k_ra8_lx_xspi_instance: u8 = 0;
const k_ra8_lx_nor_total_blocks: u32 = 64;
const k_ra8_lx_nor_block_bytes: u32 = 4096;
const k_ra8_lx_nor_words_per_block: u32 = 1024;
const k_ra8_lx_nor_word_bytes: u32 = 4;
const k_ra8_lx_nor_base_addr: usize = 0x1000_0000;

const k_ra8_xspi_reset_settle_ms: u32 = 1;
const k_ra8_xspi_reset_form_1s: u8 = 1;
const k_ra8_xspi_reset_form_8d: u8 = 2;

const k_ra8_xspi_pin_count: usize = 12;
const k_ra8_lx_pin_unobserved: u8 = 0xFF;
const k_ra8_lx_pfs_psel_mask: u32 = 0x1F;
const k_ra8_xspi_rdid_magic: u32 = 0x4449_4452; // 'R','D','I','D'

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

const s_ra8_xspi_pin_refs = [k_ra8_xspi_pin_count]PinRef{
    .{ .port = c.k_ra8_port_1, .pin = c.k_ra8_pin_4 }, // CS,  P104
    .{ .port = c.k_ra8_port_8, .pin = c.k_ra8_pin_8 }, // CK,  P808
    .{ .port = c.k_ra8_port_8, .pin = c.k_ra8_pin_1 }, // DQS, P801
    .{ .port = c.k_ra8_port_1, .pin = c.k_ra8_pin_0 }, // DQ0, P100
    .{ .port = c.k_ra8_port_8, .pin = c.k_ra8_pin_3 }, // DQ1, P803
    .{ .port = c.k_ra8_port_1, .pin = c.k_ra8_pin_3 }, // DQ2, P103
    .{ .port = c.k_ra8_port_1, .pin = c.k_ra8_pin_1 }, // DQ3, P101
    .{ .port = c.k_ra8_port_1, .pin = c.k_ra8_pin_2 }, // DQ4, P102
    .{ .port = c.k_ra8_port_8, .pin = c.k_ra8_pin_0 }, // DQ5, P800
    .{ .port = c.k_ra8_port_8, .pin = c.k_ra8_pin_2 }, // DQ6, P802
    .{ .port = c.k_ra8_port_8, .pin = c.k_ra8_pin_4 }, // DQ7, P804
    .{ .port = 0xFF, .pin = 0xFF }, // Reserved sentinel
};

pub export var g_ra8_xspi_rdid_observed: Observation = .{};
pub export var g_ra8_xspi_pin_observed: [k_ra8_xspi_pin_count]PinObservation = @splat(.{});

var s_ra8_lx_nor_sector_buffer: [c.LX_NOR_SECTOR_SIZE]c.ULONG = @splat(0);
var s_xspi_bus_ready: bool = false;

fn internalFlashOffsetBytes(flash_address: [*c]c.ULONG) u32 {
    const addr: usize = @intFromPtr(flash_address);
    return @intCast(addr - k_ra8_lx_nor_base_addr);
}

fn internalNorRead(
    flash_address: [*c]c.ULONG,
    destination: [*c]c.ULONG,
    words: c.ULONG,
) callconv(.c) c.UINT {
    if (flash_address == null or destination == null or words == 0) {
        return @intCast(c.LX_ERROR);
    }
    const offset = internalFlashOffsetBytes(flash_address);
    const bytes: u32 = @as(u32, @intCast(words)) * k_ra8_lx_nor_word_bytes;
    const err = c.ra8_xspi_flash_read(
        k_ra8_lx_xspi_instance,
        offset,
        @ptrCast(destination),
        bytes,
    );
    return if (err == c.k_ra8_ok) @intCast(c.LX_SUCCESS) else @intCast(c.LX_ERROR);
}

fn internalNorWrite(
    flash_address: [*c]c.ULONG,
    source: [*c]c.ULONG,
    words: c.ULONG,
) callconv(.c) c.UINT {
    if (flash_address == null or source == null or words == 0) {
        return @intCast(c.LX_ERROR);
    }
    const offset = internalFlashOffsetBytes(flash_address);
    const bytes: u32 = @as(u32, @intCast(words)) * k_ra8_lx_nor_word_bytes;
    const err = c.ra8_xspi_flash_program(
        k_ra8_lx_xspi_instance,
        offset,
        @ptrCast(source),
        bytes,
    );
    return if (err == c.k_ra8_ok) @intCast(c.LX_SUCCESS) else @intCast(c.LX_ERROR);
}

fn internalNorBlockErase(block: c.ULONG, erase_count: c.ULONG) callconv(.c) c.UINT {
    _ = erase_count;
    if (block >= @as(c.ULONG, k_ra8_lx_nor_total_blocks)) {
        return @intCast(c.LX_ERROR);
    }
    const offset: u32 = @as(u32, @intCast(block)) * k_ra8_lx_nor_block_bytes;
    const err = c.ra8_xspi_flash_erase_sector(k_ra8_lx_xspi_instance, offset);
    return if (err == c.k_ra8_ok) @intCast(c.LX_SUCCESS) else @intCast(c.LX_ERROR);
}

fn internalNorBlockErasedVerify(block: c.ULONG) callconv(.c) c.UINT {
    if (block >= @as(c.ULONG, k_ra8_lx_nor_total_blocks)) {
        return @intCast(c.LX_ERROR);
    }
    var offset: u32 = @as(u32, @intCast(block)) * k_ra8_lx_nor_block_bytes;
    var remain_words: u32 = k_ra8_lx_nor_words_per_block;
    while (remain_words > 0) {
        const chunk_words = @min(remain_words, @as(u32, c.LX_NOR_SECTOR_SIZE));
        const chunk_bytes = chunk_words * k_ra8_lx_nor_word_bytes;
        const err = c.ra8_xspi_flash_read(
            k_ra8_lx_xspi_instance,
            offset,
            @ptrCast(&s_ra8_lx_nor_sector_buffer[0]),
            chunk_bytes,
        );
        if (err != c.k_ra8_ok) {
            return @intCast(c.LX_ERROR);
        }
        var i: u32 = 0;
        while (i < chunk_words) : (i += 1) {
            if (s_ra8_lx_nor_sector_buffer[i] != @as(c.ULONG, c.LX_ALL_ONES)) {
                return @intCast(c.LX_ERROR);
            }
        }
        offset += chunk_bytes;
        remain_words -= chunk_words;
    }
    return @intCast(c.LX_SUCCESS);
}

fn internalCaptureXspiPinState() void {
    for (s_ra8_xspi_pin_refs, 0..) |ref, idx| {
        g_ra8_xspi_pin_observed[idx] = .{
            .port = ref.port,
            .pin = ref.pin,
            .psel_observed = k_ra8_lx_pin_unobserved,
            .pmr_observed = k_ra8_lx_pin_unobserved,
            .pfs_raw = 0,
        };
        if (ref.port > c.k_ra8_port_max or ref.pin > c.k_ra8_pin_max) continue;
        const pfs = c.ra8_pfs_pmn(ref.port, ref.pin) orelse continue;
        const raw: u32 = pfs.*;
        g_ra8_xspi_pin_observed[idx].pfs_raw = raw;
        g_ra8_xspi_pin_observed[idx].psel_observed =
            @intCast((raw >> @as(u5, @intCast(c.k_ra8_pfs_bit_psel0))) & k_ra8_lx_pfs_psel_mask);
        g_ra8_xspi_pin_observed[idx].pmr_observed =
            if ((raw & @as(u32, c.k_ra8_pfs_mask_pmr)) != 0) 1 else 0;
    }
}

fn internalStampObservedStart() void {
    g_ra8_xspi_rdid_observed.magic = k_ra8_xspi_rdid_magic;
    g_ra8_xspi_rdid_observed.call_count += 1;
    g_ra8_xspi_rdid_observed.rid_err = c.k_ra8_ok;
    g_ra8_xspi_rdid_observed.jedec_id = 0;
    g_ra8_xspi_rdid_observed.reset_8d_err = c.k_ra8_ok;
    g_ra8_xspi_rdid_observed.reset_1s_err = c.k_ra8_ok;
    g_ra8_xspi_rdid_observed.stage = @backingInt(Stage.pins);
}

fn internalResetPhase8d() c.UINT {
    g_ra8_xspi_rdid_observed.stage = @backingInt(Stage.init_8d);
    if (c.ra8_xspi_init(k_ra8_lx_xspi_instance, c.k_ra8_xspi_lio_8d8d8d) != c.k_ra8_ok) {
        c.ra8_log_emit_error(tag, "ra8_xspi_init 8d failed");
        return @intCast(c.LX_ERROR);
    }
    g_ra8_xspi_rdid_observed.stage = @backingInt(Stage.reset_8d);
    const reset_8d = c.ra8_xspi_software_reset(k_ra8_lx_xspi_instance, k_ra8_xspi_reset_form_8d);
    g_ra8_xspi_rdid_observed.reset_8d_err = @intCast(reset_8d);
    c.ra8_delay_ms(k_ra8_xspi_reset_settle_ms);
    return @intCast(c.LX_SUCCESS);
}

fn internalResetPhase1s() c.UINT {
    g_ra8_xspi_rdid_observed.stage = @backingInt(Stage.init_1s);
    if (c.ra8_xspi_init(k_ra8_lx_xspi_instance, c.k_ra8_xspi_lio_1s1s1s) != c.k_ra8_ok) {
        c.ra8_log_emit_error(tag, "ra8_xspi_init 1s failed");
        return @intCast(c.LX_ERROR);
    }
    g_ra8_xspi_rdid_observed.stage = @backingInt(Stage.reset_1s);
    const reset_1s = c.ra8_xspi_software_reset(k_ra8_lx_xspi_instance, k_ra8_xspi_reset_form_1s);
    g_ra8_xspi_rdid_observed.reset_1s_err = @intCast(reset_1s);
    c.ra8_delay_ms(k_ra8_xspi_reset_settle_ms);
    return @intCast(c.LX_SUCCESS);
}

fn internalProbeRdid() c.UINT {
    g_ra8_xspi_rdid_observed.stage = @backingInt(Stage.rdid);
    var jedec_id: u32 = 0;
    const rid_err = c.ra8_xspi_flash_read_id(k_ra8_lx_xspi_instance, &jedec_id);
    g_ra8_xspi_rdid_observed.rid_err = @intCast(rid_err);
    g_ra8_xspi_rdid_observed.jedec_id = jedec_id;
    if (rid_err != c.k_ra8_ok) {
        c.ra8_log_emit_error_val(tag, "RDID transfer failed err", @intCast(rid_err));
        return @intCast(c.LX_ERROR);
    }
    c.ra8_log_emit_info_val(tag, "RDID returned", jedec_id);
    if (jedec_id != k_ra8_lx_jedec_expected) {
        c.ra8_log_emit_error_val(tag, "RDID mismatch (expected 0x9D5A1A); got", jedec_id);
        return @intCast(c.LX_ERROR);
    }
    return @intCast(c.LX_SUCCESS);
}

fn internalBusInitOnce() c.UINT {
    if (s_xspi_bus_ready) {
        return @intCast(c.LX_SUCCESS);
    }

    internalStampObservedStart();
    _ = c.ra8_board_io_expander_set_octospi_active();

    if (c.ra8_board_xspi_pins_init() != c.k_ra8_ok) {
        internalCaptureXspiPinState();
        c.ra8_log_emit_error(tag, "xspi pin init failed");
        return @intCast(c.LX_ERROR);
    }
    internalCaptureXspiPinState();

    const phase_a = internalResetPhase8d();
    if (phase_a != @as(c.UINT, c.LX_SUCCESS)) return phase_a;
    const phase_b = internalResetPhase1s();
    if (phase_b != @as(c.UINT, c.LX_SUCCESS)) return phase_b;
    const probe = internalProbeRdid();
    if (probe != @as(c.UINT, c.LX_SUCCESS)) return probe;

    g_ra8_xspi_rdid_observed.stage = @backingInt(Stage.done);
    s_xspi_bus_ready = true;
    return @intCast(c.LX_SUCCESS);
}

/// LevelX NOR driver-initialise entry point bridging onto `ra8_xspi`.
pub export fn lx_nor_driver_ra8_xspi_initialize(nor_flash_opt: ?*c.LX_NOR_FLASH) callconv(.c) c.UINT {
    const nor_flash = nor_flash_opt orelse return @intCast(c.LX_ERROR);

    const bus = internalBusInitOnce();
    if (bus != @as(c.UINT, c.LX_SUCCESS)) return bus;

    nor_flash.lx_nor_flash_base_address = @ptrFromInt(k_ra8_lx_nor_base_addr);
    nor_flash.lx_nor_flash_total_blocks = @intCast(k_ra8_lx_nor_total_blocks);
    nor_flash.lx_nor_flash_words_per_block = @intCast(k_ra8_lx_nor_words_per_block);

    nor_flash.lx_nor_flash_driver_read = internalNorRead;
    nor_flash.lx_nor_flash_driver_write = internalNorWrite;
    nor_flash.lx_nor_flash_driver_block_erase = internalNorBlockErase;
    nor_flash.lx_nor_flash_driver_block_erased_verify = internalNorBlockErasedVerify;
    nor_flash.lx_nor_flash_sector_buffer = &s_ra8_lx_nor_sector_buffer[0];

    return @intCast(c.LX_SUCCESS);
}
