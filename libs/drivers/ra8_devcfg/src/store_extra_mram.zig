//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Production `ra8_devcfg_store_t` binding over the reserved top 4 KiB Code-MRAM
//! page (`0x020F_F000..0x020F_FFFF`, HUM Ch 59.1 p 3543).
//!
//! Previously this store pointed at extra-MRAM `0x02E0_7600`, which placed
//! copy 0 (`+0x40`) across the measurement report / GPOTP / DFU `enc_key` area
//! (`0x02E0_7610..0x02E0_76FF`, HUM Rev. 1.30 Table 59.10 p 3584 / Table 59.15
//! p 3592-3593) and placed copy 1 (`+0x100 = 0x02E0_7700`) inside the 64 KiB
//! unmapped address hole (`0x02E0_7700..0x02E1_76FF`), raising a precise
//! BusFault (`PRECISERR`) on EK-RA8D2 silicon during `probeUnit()` (RA8FW-1891).
//! Because GPOTP is only 96 bytes total (`0x02E0_76A0..0x02E0_76FF`, with 64 B
//! claimed by `ra8_rot` `enc_key`), two 192-byte devcfg slots (384 B) cannot
//! reside in extra-MRAM.
//!
//! Reads dereference the memory-mapped Code-MRAM window at
//! `store_base + offset`; writes fence the MRAM driver to
//! `[store_base, store_base + region_size)` and program in `page_bytes` chunks
//! via `ra8_flash_write_block` (same pattern as `libs/security/ra8_dfu/src/mram_port.zig`).
//! The region sits strictly above `dfu_bootloader` Slot B (`0x0208_F000..0x020F_DFFF`),
//! DFU `boot_state` (`0x020F_E000..0x020F_E03F`), and `ra8_ftl_demo`
//! (`0x020F_C000..0x020F_EFFF`), and strictly inside the 1 MiB Code-MRAM array
//! (`0x0200_0000..0x020F_FFFF`).
//!
//! The host build addresses a RAM shadow instead so unit tests exercise the
//! identical read / page-loop / offset control flow without MMIO. The
//! `off-target` build option defaults to "on" for hosted targets and "off" for
//! freestanding.

const abi = @import("devcfg.zig");
const build_config = @import("build_config");

/// Reserved top 4 KiB of EK-RA8D2 1 MiB Code MRAM (`0x020F_F000..0x020F_FFFF`).
pub const store_base: u32 = 0x020F_F000;
/// Size of the reserved Code-MRAM devcfg region (4 KiB).
pub const region_size: u32 = 0x0000_1000;
/// Copy 0 offset inside the devcfg region .
pub const copy0_off: u32 = 0x0000_0040;
/// Copy 1 offset inside the devcfg region .
pub const copy1_off: u32 = 0x0000_0100;
/// Reserved slot pitch per copy .
pub const slot_bytes: u32 = 192;
/// Code-MRAM program page .
pub const page_bytes: u32 = 32;
/// One past the last devcfg region byte : copy 1 plus
/// one reserved slot. Both the RAM shadow size and the bounds guard derive
/// from it, so the two cannot disagree about the region extent.
pub const span: u32 = copy1_off + slot_bytes;
/// Value an unprogrammed/erased byte reads back as.
pub const blank: u8 = 0xFF;

const code_mram_end: u32 = 0x0210_0000;
const dfu_boot_state_end: u32 = 0x020F_F000;
const world_secure: u8 = 1;

const FlashCfg = extern struct {
    mrcfreq_mhz: u16,
    mrefreq_mhz: u8,
    prefetch_en: bool,
    ecc_encoder_enable: bool,
    ecc_decoder_enable: bool,
};

const default_flash_cfg = FlashCfg{
    .mrcfreq_mhz = 250,
    .mrefreq_mhz = 125,
    .prefetch_en = true,
    .ecc_encoder_enable = true,
    .ecc_decoder_enable = true,
};

comptime {
    if (store_base < dfu_boot_state_end) @compileError("devcfg store overlaps DFU boot_state");
    if (store_base + region_size != code_mram_end) @compileError("devcfg store must end at Code-MRAM ceiling");
    if (span > region_size) @compileError("devcfg span exceeds reserved region");
    if (store_base & (page_bytes - 1) != 0) @compileError("devcfg store_base must be page-aligned");
}

/// Whether the backends address the RAM shadow rather than silicon.
pub const off_target: bool = build_config.off_target;

const tag = "DEVCFG_XM";

const err_ok: abi.RawErr = 0;
const err_out_of_range: abi.RawErr = 0x208;
const err_null_ptr: abi.RawErr = 0x504;

const log = @import("fw_core").log;
const ra8_log_emit_error = log.emitError;
const ra8_log_emit_error_val = log.emitErrorVal;
const hal_abi = @import("ra8_hal").abi;

/// Host-test RAM shadow of the devcfg region, blank-filled on first access so
/// an unwritten read is indistinguishable from virgin silicon.
var shadow: [span]u8 = @splat(0);
var shadow_ready: bool = false;

/// Return the RAM shadow, blank-filling it on the first call.
fn shadowBytes() *[span]u8 {
    if (!shadow_ready) {
        @memset(&shadow, blank);
        shadow_ready = true;
    }
    return &shadow;
}

/// Whether `offset .. offset + len` stays inside the devcfg region.
///
/// Widened to `u64` so a caller-supplied length near `0xFFFFFFFF` is refused
/// rather than wrapping past the guard, which the C's `uint32_t` addition
/// would have done.
pub fn inRegion(offset: u32, len: u32) bool {
    return (@as(u64, offset) + @as(u64, len)) <= @as(u64, span);
}

/// Bytes the next program command may take: the remainder, capped at one page.
///
/// The loop this drives is bounded by `len / page_bytes` (at most
/// `record_len / page_bytes` = 4) chunks, and every chunk stays inside one
/// 32-byte program page because both the offsets devcfg commits at and the
/// page size are powers of two.
pub fn chunkBytes(len: u32, done: u32) u32 {
    if (done >= len) return 0;
    const remaining = len - done;
    return if (remaining > page_bytes) page_bytes else remaining;
}

/// Code-MRAM read backend (`ra8_devcfg_read_fn_t`).
fn read(offset: u32, dst: ?[*]u8, len: u32) abi.RawErr {
    const out = dst orelse {
        ra8_log_emit_error(tag, "xm read: dst null");
        return err_null_ptr;
    };
    if (!inRegion(offset, len)) return err_out_of_range;

    if (off_target) {
        @memcpy(out[0..len], shadowBytes()[offset..][0..len]);
    } else {
        // HUM Ch 59.1 p 3543: Code MRAM (`0x0200_0000..0x020F_FFFF`) is
        // directly memory-mapped for CPU reads; erased bytes read back 0xFF
        // with valid ECC and no BusFault.
        const src: [*]const volatile u8 = @ptrFromInt(store_base + offset);
        var i: u32 = 0;
        while (i < len) : (i += 1) out[i] = src[i];
    }
    return err_ok;
}

/// Code-MRAM write backend (`ra8_devcfg_write_fn_t`).
fn write(offset: u32, src: ?[*]const u8, len: u32) abi.RawErr {
    const in = src orelse {
        ra8_log_emit_error(tag, "xm write: src null");
        return err_null_ptr;
    };
    if (!inRegion(offset, len)) return err_out_of_range;

    if (off_target) {
        @memcpy(shadowBytes()[offset..][0..len], in[0..len]);
        return err_ok;
    }

    const open_err = hal_abi.ra8_flash_open(&default_flash_cfg);
    if (open_err != err_ok) {
        ra8_log_emit_error(tag, "xm write: flash open failed");
        ra8_log_emit_error_val(tag, "Error", open_err);
        return open_err;
    }
    const win_err = hal_abi.ra8_flash_set_window(store_base, store_base + region_size);
    if (win_err != err_ok) {
        ra8_log_emit_error(tag, "xm write: set window failed");
        ra8_log_emit_error_val(tag, "Error", win_err);
        return win_err;
    }

    var done: u32 = 0;
    while (done < len) {
        const chunk = chunkBytes(len, done);
        const err = hal_abi.ra8_flash_write_block(store_base + offset + done, in + done, chunk, world_secure);
        if (err != err_ok) {
            ra8_log_emit_error(tag, "xm write: page program failed");
            ra8_log_emit_error_val(tag, "Error", err);
            return err;
        }
        done += chunk;
    }
    return err_ok;
}

/// The process-lifetime Code-MRAM-backed store, returned by
/// `ra8_devcfg_default_store`.
const default_store: abi.Store = .{ .read = &read, .write = &write };

pub fn ra8_devcfg_default_store() *const abi.Store {
    return &default_store;
}

test {
    _ = store_tests;
}

const store_tests = struct {
    const std = @import("std");
    const store = @import("store_extra_mram.zig");

    const ok: u16 = 0;

    /// The seams as the header declares them: `uint8_t*`, which C may pass NULL
    /// through. `ra8_devcfg_store_t` spells them non-optional on the Zig side, so
    /// the null-argument cases below go through these views of the same pointers.
    const ReadNullable = *const fn (u32, ?[*]u8, u32) u16;
    const WriteNullable = *const fn (u32, ?[*]const u8, u32) u16;

    fn backends() struct { read: ReadNullable, write: WriteNullable } {
        const s = store.ra8_devcfg_default_store();
        return .{ .read = @ptrCast(s.read.?), .write = @ptrCast(s.write.?) };
    }

    test "default store exposes both seams" {
        const s = store.ra8_devcfg_default_store();
        try std.testing.expect(s.read != null);
        try std.testing.expect(s.write != null);
    }

    test "default store is process-lifetime state, not a fresh vtable per call" {
        try std.testing.expectEqual(store.ra8_devcfg_default_store(), store.ra8_devcfg_default_store());
    }

    test "a never-programmed window reads back blank" {
        const s = backends();
        var got: [16]u8 = @splat(0);
        try std.testing.expectEqual(ok, s.read(0x00, &got, got.len));
        for (got) |byte| try std.testing.expectEqual(store.blank, byte);
    }

    test "blank is what fails the record magic, so a virgin unit resolves unprovisioned" {
        try std.testing.expectEqual(@as(u8, 0xFF), store.blank);
    }

    test "a programmed byte range reads back through copy 0" {
        const s = backends();
        const payload = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x02, 0x03, 0x04 };
        try std.testing.expectEqual(ok, s.write(store.copy0_off, &payload, payload.len));
        var got: [payload.len]u8 = @splat(0);
        try std.testing.expectEqual(ok, s.read(store.copy0_off, &got, got.len));
        try std.testing.expectEqualSlices(u8, &payload, &got);
    }

    test "copy 1 is a distinct slot: programming it leaves copy 0 alone" {
        const s = backends();
        const first = [_]u8{ 0x11, 0x22, 0x33, 0x44 };
        const second = [_]u8{ 0x55, 0x66, 0x77, 0x88 };
        try std.testing.expectEqual(ok, s.write(store.copy0_off, &first, first.len));
        try std.testing.expectEqual(ok, s.write(store.copy1_off, &second, second.len));
        var got: [4]u8 = @splat(0);
        try std.testing.expectEqual(ok, s.read(store.copy0_off, &got, got.len));
        try std.testing.expectEqualSlices(u8, &first, &got);
        try std.testing.expectEqual(ok, s.read(store.copy1_off, &got, got.len));
        try std.testing.expectEqualSlices(u8, &second, &got);
    }

    test "a write longer than one program page round-trips whole" {
        const s = backends();
        var payload: [128]u8 = undefined;
        for (&payload, 0..) |*byte, i| byte.* = @truncate(i *% 7 +% 3);
        try std.testing.expectEqual(ok, s.write(store.copy1_off, &payload, payload.len));
        var got: [128]u8 = @splat(0);
        try std.testing.expectEqual(ok, s.read(store.copy1_off, &got, got.len));
        try std.testing.expectEqualSlices(u8, &payload, &got);
    }

    test "a read that starts past the region is refused" {
        const s = backends();
        var got: [8]u8 = @splat(0);
        try std.testing.expectEqual(err_out_of_range, s.read(store.span, &got, got.len));
    }

    test "a write that starts past the region is refused" {
        const s = backends();
        const payload: [8]u8 = @splat(0xA5);
        try std.testing.expectEqual(err_out_of_range, s.write(store.span, &payload, payload.len));
    }

    test "a read that runs off the end by one byte is refused" {
        const s = backends();
        var got: [8]u8 = @splat(0);
        try std.testing.expectEqual(err_out_of_range, s.read(store.span - 7, &got, got.len));
    }

    test "a read that ends exactly on the region end is allowed" {
        const s = backends();
        var got: [8]u8 = @splat(0);
        try std.testing.expectEqual(ok, s.read(store.span - 8, &got, got.len));
    }

    test "a null destination is refused before the bounds check" {
        const s = backends();
        try std.testing.expectEqual(err_null_ptr, s.read(store.span, null, 8));
    }

    test "a null source is refused before the bounds check" {
        const s = backends();
        try std.testing.expectEqual(err_null_ptr, s.write(store.span, null, 8));
    }

    test "a zero-length access at the region end is not an overrun" {
        const s = backends();
        var got: [1]u8 = @splat(0);
        try std.testing.expectEqual(ok, s.read(store.span, &got, 0));
    }

    test "a length near the 32-bit ceiling is refused rather than wrapping past the guard" {
        const s = backends();
        var got: [8]u8 = @splat(0);
        try std.testing.expectEqual(err_out_of_range, s.read(0x100, &got, 0xFFFFFF00));
    }

    test "the region spans copy 1 plus one reserved slot" {
        try std.testing.expectEqual(store.copy1_off + store.slot_bytes, store.span);
        try std.testing.expectEqual(@as(u32, 448), store.span);
    }

    test "the schema constants are the ones the C header publishes" {
        try std.testing.expectEqual(@as(u32, 0x40), store.copy0_off);
        try std.testing.expectEqual(@as(u32, 0x100), store.copy1_off);
        try std.testing.expectEqual(@as(u32, 192), store.slot_bytes);
        try std.testing.expectEqual(@as(u32, 32), store.page_bytes);
        try std.testing.expectEqual(@as(u32, 0x020F_F000), store.store_base);
        try std.testing.expectEqual(@as(u32, 0x0000_1000), store.region_size);
        try std.testing.expect(store.store_base >= 0x020F_F000);
        try std.testing.expect(store.store_base + store.span <= 0x0210_0000);
        // Must never overlap the unmapped extra-MRAM hole (0x02E0_7700..0x02E1_76FF).
        try std.testing.expect(store.store_base + store.copy1_off < 0x02E0_7600);
    }

    test "inRegion accepts what fits and rejects what does not" {
        try std.testing.expect(store.inRegion(0, store.span));
        try std.testing.expect(store.inRegion(store.span, 0));
        try std.testing.expect(!store.inRegion(0, store.span + 1));
        try std.testing.expect(!store.inRegion(store.span, 1));
        try std.testing.expect(!store.inRegion(0xFFFFFFFF, 1));
    }

    test "a program chunk never crosses a page" {
        try std.testing.expectEqual(store.page_bytes, store.chunkBytes(128, 0));
        try std.testing.expectEqual(store.page_bytes, store.chunkBytes(128, 32));
        try std.testing.expectEqual(store.page_bytes, store.chunkBytes(128, 96));
        try std.testing.expectEqual(@as(u32, 5), store.chunkBytes(37, 32));
        try std.testing.expectEqual(@as(u32, 1), store.chunkBytes(1, 0));
    }

    test "the page loop covers a whole record in four chunks and overshoots none" {
        const record_len: u32 = 128;
        var done: u32 = 0;
        var chunks: u32 = 0;
        while (done < record_len) : (chunks += 1) {
            const chunk = store.chunkBytes(record_len, done);
            try std.testing.expect(chunk > 0 and chunk <= store.page_bytes);
            done += chunk;
        }
        try std.testing.expectEqual(record_len, done);
        try std.testing.expectEqual(@as(u32, 4), chunks);
    }

    test "the page loop terminates on a length that is not a page multiple" {
        const len: u32 = 100;
        var done: u32 = 0;
        var chunks: u32 = 0;
        while (done < len) : (chunks += 1) {
            done += store.chunkBytes(len, done);
        }
        try std.testing.expectEqual(len, done);
        try std.testing.expectEqual(@as(u32, 4), chunks);
    }

    test "the host build backs the store with the RAM shadow" {
        try std.testing.expect(store.off_target);
    }

    test "chunkBytes returns zero when done reaches or exceeds len" {
        try std.testing.expectEqual(@as(u32, 0), store.chunkBytes(32, 32));
        try std.testing.expectEqual(@as(u32, 0), store.chunkBytes(32, 64));
    }
};
