//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_blockdev_xspi` (RA8FW-1085): the OSPI NOR block-device
//! backend over the ra8_xspi HAL. Reads and programs are chunked to the
//! controller's per-transfer limit; an arbitrary write runs a whole-sector
//! read-modify-write through a module-static 4 KiB scratch buffer (read the
//! sector, overlay the touched blocks, erase, program back). Replaces
//! ra8_io_blockdev_xspi, which is deleted.
const io_hooks = @import("io_hooks.zig");
const io_err = @import("err.zig");
const io_log = @import("log.zig");
const std = @import("std");

const blockdev = @import("ra8_io_blockdev.zig");
const sdhi = @import("ra8_io_types.zig").blockdev;

const tag = "ra8_io_blockdev_xspi";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok = blockdev.ok;
pub const err_invalid_arg: u16 = io_err.invalid_arg;
pub const err_not_supported: u16 = io_err.not_supported;
pub const err_out_of_range: u16 = io_err.out_of_range;
pub const err_null_ptr = blockdev.err_null_ptr;

pub const Caps = blockdev.Caps;
pub const Iface = blockdev.Iface;
pub const Device = blockdev.Device;

/// Mirror of ra8_io_block_size_bytes (ra8_io_blockdev).
pub const block_bytes: u32 = sdhi.block_bytes;

/// OSPI NOR backend layout constants (xspi_* in the replaced unit).
pub const sector_bytes: u32 = 4096;
pub const blocks_per_sector: u32 = 8;
pub const program_bytes: u32 = 256;
pub const max_xfer: u32 = 4096;
pub const instance_count: u8 = 2;

/// Mirror of ra8_io_erase_value_ones (ra8_io_blockdev).
pub const erase_value_ones: u8 = sdhi.erase_value_ones;

/// Mirror of ra8_io_blockdev_xspi_state_t.
pub const State = extern struct {
    instance: u8,
    base_off: u32,
    block_count: u32,
    read_only: bool,
};

comptime {
    if (@offsetOf(State, "base_off") != 4) @compileError("xspi state layout drifted");
    if (@offsetOf(State, "block_count") != 8) @compileError("xspi state layout drifted");
    if (@offsetOf(State, "read_only") != 12) @compileError("xspi state layout drifted");
    if (@sizeOf(State) != 16) @compileError("xspi state layout drifted");
    if (sector_bytes != blocks_per_sector * block_bytes) @compileError("xspi sector geometry drifted");
}

fn ra8_xspi_flash_read(inst: u8, addr: u32, buf: ?[*]u8, len: u32) u16 {
    return io_hooks.xspi.read(inst, addr, buf, len);
}
fn ra8_xspi_flash_program(inst: u8, addr: u32, data: ?[*]const u8, len: u32) u16 {
    return io_hooks.xspi.program(inst, addr, data, len);
}
fn ra8_xspi_flash_erase_sector(inst: u8, addr: u32) u16 {
    return io_hooks.xspi.erase_sector(inst, addr);
}

/// Reject an out-of-range [lba, lba+count) block range. Split into two
/// single-condition checks (no compound decision) so the bounds test needs no
/// MC/DC vectors and never underflows block_count - count.
fn bounds(st: *const State, lba: u32, count: u32) u16 {
    if (count > st.block_count) return err_out_of_range;
    if (lba > st.block_count - count) return err_out_of_range;
    return ok;
}

/// Whole-sector read-modify-write scratch (zero-malloc, NASA Rule 3). Shared
/// across devices, matching the module static in the replaced C unit.
var sector: [sector_bytes]u8 = undefined;

/// Read len flash bytes at flash_addr, chunked to the HAL per-transfer limit;
/// stops at the first non-ok HAL status.
fn readChunked(instance: u8, flash_addr: u32, dst: []u8) u16 {
    var done: u32 = 0;
    const total: u32 = @intCast(dst.len);
    while (done < total) {
        const chunk = @min(total - done, max_xfer);
        const e = ra8_xspi_flash_read(instance, flash_addr + done, dst[done..].ptr, chunk);
        if (e != ok) return e;
        done += chunk;
    }
    return ok;
}

/// Program len flash bytes at flash_addr, chunked to the HAL per-transfer
/// limit. The covering sector must already be erased to all-ones.
fn programChunked(instance: u8, flash_addr: u32, src: []const u8) u16 {
    var done: u32 = 0;
    const total: u32 = @intCast(src.len);
    while (done < total) {
        const chunk = @min(total - done, max_xfer);
        const e = ra8_xspi_flash_program(instance, flash_addr + done, src[done..].ptr, chunk);
        if (e != ok) return e;
        done += chunk;
    }
    return ok;
}

/// Read-modify-write one 4 KiB sector: read it into the module scratch,
/// overlay the n_blocks touched blocks starting at first_blk from src, erase
/// the sector to all-ones, then program the 4 KiB back. Keeps NOR's
/// erase-before-program contract correct for arbitrary writes.
fn writeOneSector(st: *const State, sector_lba: u32, first_blk: u32, src: []const u8) u16 {
    const sec_addr: u32 = @intCast(@as(u64, st.base_off) + @as(u64, sector_lba) * block_bytes);
    const r = readChunked(st.instance, sec_addr, &sector);
    if (r != ok) return r;
    const dst_off: usize = first_blk * block_bytes;
    @memcpy(sector[dst_off .. dst_off + src.len], src);
    const e = ra8_xspi_flash_erase_sector(st.instance, sec_addr);
    if (e != ok) return e;
    return programChunked(st.instance, sec_addr, &sector);
}

fn read(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) u16 {
    const raw = ctx orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    const dst = buf orelse return io_log.nullPtr(tag, "buf must not be nullptr");
    const st: *const State = @ptrCast(@alignCast(raw));
    const b = bounds(st, lba, count);
    if (b != ok) return b;
    const addr: u32 = @intCast(@as(u64, st.base_off) + @as(u64, lba) * block_bytes);
    const nbytes: u32 = @intCast(@as(u64, count) * block_bytes);
    return readChunked(st.instance, addr, dst[0..nbytes]);
}

fn write(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) u16 {
    const raw = ctx orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    const src = buf orelse return io_log.nullPtr(tag, "buf must not be nullptr");
    const st: *const State = @ptrCast(@alignCast(raw));
    if (st.read_only) return err_not_supported;
    const b = bounds(st, lba, count);
    if (b != ok) return b;
    // Iterate the 4 KiB sectors the [lba, lba+count) range spans and rewrite
    // each via the whole-sector read-modify-write.
    var done: u32 = 0;
    while (done < count) {
        const blk = lba + done;
        const first_blk = blk % blocks_per_sector;
        const n_blocks = @min(count - done, blocks_per_sector - first_blk);
        const src_off: usize = @as(usize, done) * block_bytes;
        const n_bytes: usize = @as(usize, n_blocks) * block_bytes;
        const e = writeOneSector(
            st,
            blk - first_blk,
            first_blk,
            src[src_off .. src_off + n_bytes],
        );
        if (e != ok) return e;
        done += n_blocks;
    }
    return ok;
}

/// Erase sector-aligned count blocks at lba: both must be multiples of
/// blocks_per_sector; each spanned sector is erased to all-ones via the HAL.
fn erase(ctx: ?*anyopaque, lba: u32, count: u32) u16 {
    const raw = ctx orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    const st: *const State = @ptrCast(@alignCast(raw));
    if (st.read_only) return err_not_supported;
    if (lba % blocks_per_sector != 0) return err_invalid_arg;
    if (count % blocks_per_sector != 0) return err_invalid_arg;
    const b = bounds(st, lba, count);
    if (b != ok) return b;
    var done: u32 = 0;
    while (done < count) : (done += blocks_per_sector) {
        const blk = lba + done;
        const addr: u32 = @intCast(@as(u64, st.base_off) + @as(u64, blk) * block_bytes);
        const e = ra8_xspi_flash_erase_sector(st.instance, addr);
        if (e != ok) return e;
    }
    return ok;
}

/// Report the all-ones-erase NOR medium that must be erased before
/// programming, with an 8-block (4 KiB) erase unit.
fn getCaps(ctx: ?*const anyopaque, out: ?*Caps) u16 {
    const raw = ctx orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    const caps = out orelse return io_log.nullPtr(tag, "out must not be nullptr");
    const st: *const State = @ptrCast(@alignCast(raw));
    caps.* = .{
        .block_count = st.block_count,
        .erase_unit_blocks = blocks_per_sector,
        .program_size_bytes = program_bytes,
        .logical_block_bytes = @intCast(block_bytes),
        .erase_value = erase_value_ones,
        .must_erase_before_write = true,
        .read_only = st.read_only,
    };
    return ok;
}

/// OSPI NOR backend vtable. sync is null: programs commit on return.
const iface = Iface{
    .read = read,
    .write = write,
    .erase = erase,
    .get_caps = getCaps,
    .sync = null,
};

/// Validate the window geometry: instance range, sector-aligned base offset,
/// and a non-zero whole-sector block count. Split single-condition checks (no
/// compound decision), matching the replaced C unit.
fn checkGeom(instance: u8, base_off: u32, block_count: u32) u16 {
    if (instance >= instance_count) return err_invalid_arg;
    if (base_off % sector_bytes != 0) return err_invalid_arg;
    if (block_count == 0) return err_invalid_arg;
    if (block_count % blocks_per_sector != 0) return err_invalid_arg;
    if (block_count > (std.math.maxInt(u32) - base_off) / block_bytes) return err_out_of_range;
    return ok;
}

pub fn ra8_io_blockdev_xspi_init(
    bd: ?*Device,
    state: ?*State,
    instance: u8,
    base_off: u32,
    block_count: u32,
    read_only: bool,
) u16 {
    const dev = bd orelse return io_log.nullPtr(tag, "bd must not be nullptr");
    const st = state orelse return io_log.nullPtr(tag, "state must not be nullptr");
    const g = checkGeom(instance, base_off, block_count);
    if (g != ok) return g;
    st.* = .{
        .instance = instance,
        .base_off = base_off,
        .block_count = block_count,
        .read_only = read_only,
    };
    dev.* = .{ .iface = &iface, .ctx = st };
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The OSPI NOR block device (RA8FW-1085): init's geometry checks, the vtable
    // over a host buffer standing in for xSPI NOR flash with the HAL read,
    // program and erase calls captured, chunked reads and programs at the HAL
    // transfer limit, the whole-sector read-modify-write for arbitrary writes,
    // sector-aligned erase, the capability report and error propagation.

    const io = @import("test_root.zig");
    const xspi = io.blockdev_xspi;
    const log = io.log;

    const err_io: u16 = io_err.comm_error;
    const err_timeout: u16 = io_err.timeout;

    var errors_logged: u32 = 0;
    var reads: u32 = 0;
    var programs: u32 = 0;
    var erases: u32 = 0;
    var fail_read_on: u32 = 0;
    var fail_prog: bool = false;
    var fail_erase: bool = false;

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }
    const flash_sectors: u32 = 4;
    const flash_bytes: u32 = flash_sectors * xspi.sector_bytes;
    var flash: [flash_bytes]u8 = undefined;

    fn ut_ra8_xspi_flash_read(instance: u8, flash_addr: u32, buf: ?[*]u8, len: u32) u16 {
        _ = instance;
        reads += 1;
        if (fail_read_on == reads) return err_io;
        const dst = buf orelse return xspi.err_null_ptr;
        @memcpy(dst[0..len], flash[flash_addr .. flash_addr + len]);
        return xspi.ok;
    }

    fn ut_ra8_xspi_flash_program(instance: u8, flash_addr: u32, data: ?[*]const u8, len: u32) u16 {
        _ = instance;
        programs += 1;
        if (fail_prog) return err_timeout;
        const src = data orelse return xspi.err_null_ptr;
        // NOR programming can only clear bits.
        for (0..len) |i| {
            flash[flash_addr + i] &= src[i];
        }
        return xspi.ok;
    }

    fn ut_ra8_xspi_flash_erase_sector(instance: u8, flash_addr: u32) u16 {
        _ = instance;
        erases += 1;
        if (fail_erase) return err_timeout;
        @memset(flash[flash_addr .. flash_addr + xspi.sector_bytes], 0xFF);
        return xspi.ok;
    }

    const blocks: u32 = flash_sectors * xspi.blocks_per_sector;
    var device: xspi.Device = .{ .iface = null, .ctx = null };
    var state: xspi.State = .{ .instance = 0, .base_off = 0, .block_count = 0, .read_only = false };

    fn setup() !*const xspi.Iface {
        errors_logged = 0;
        reads = 0;
        programs = 0;
        erases = 0;
        fail_read_on = 0;
        fail_prog = false;
        fail_erase = false;
        @memset(&flash, 0);
        for (&flash, 0..) |*b, i| b.* = @truncate(i *% 7 +% 3);
        try std.testing.expectEqual(xspi.ok, ut_ra8_io_blockdev_xspi_init(&device, &state, 1, 0, blocks, false));
        try std.testing.expectEqual(@as(u8, 1), state.instance);
        return device.iface.?;
    }

    const ut_ra8_io_blockdev_xspi_init = io.blockdev_xspi.ra8_io_blockdev_xspi_init;

    test "init rejects null arguments with a log line each" {
        installTestHooks();
        _ = try setup();
        errors_logged = 0;
        try std.testing.expectEqual(xspi.err_null_ptr, ut_ra8_io_blockdev_xspi_init(null, &state, 1, 0, blocks, false));
        try std.testing.expectEqual(xspi.err_null_ptr, ut_ra8_io_blockdev_xspi_init(&device, null, 1, 0, blocks, false));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
    }

    test "init rejects out-of-range geometry without touching the state" {
        installTestHooks();
        _ = try setup();
        try std.testing.expectEqual(xspi.err_invalid_arg, ut_ra8_io_blockdev_xspi_init(&device, &state, xspi.instance_count, 0, blocks, false));
        try std.testing.expectEqual(xspi.err_invalid_arg, ut_ra8_io_blockdev_xspi_init(&device, &state, 0, 512, blocks, false));
        try std.testing.expectEqual(xspi.err_invalid_arg, ut_ra8_io_blockdev_xspi_init(&device, &state, 0, 0, 0, false));
        try std.testing.expectEqual(xspi.err_invalid_arg, ut_ra8_io_blockdev_xspi_init(&device, &state, 0, 0, blocks - 4, false));
        try std.testing.expectEqual(@as(u32, blocks), state.block_count);
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "init binds the state and reports the all-ones-erase medium" {
        installTestHooks();
        const bd_iface = try setup();
        try std.testing.expectEqual(@as(u8, 1), state.instance);
        try std.testing.expectEqual(@as(u32, blocks), state.block_count);
        try std.testing.expect(device.ctx == @as(?*anyopaque, &state));
        var caps: xspi.Caps = undefined;
        try std.testing.expectEqual(xspi.ok, bd_iface.get_caps.?(device.ctx, &caps));
        try std.testing.expectEqual(@as(u32, blocks), caps.block_count);
        try std.testing.expectEqual(@as(u32, xspi.blocks_per_sector), caps.erase_unit_blocks);
        try std.testing.expectEqual(@as(u32, xspi.program_bytes), caps.program_size_bytes);
        try std.testing.expectEqual(@as(u16, 512), caps.logical_block_bytes);
        try std.testing.expectEqual(@as(u8, 0xFF), caps.erase_value);
        try std.testing.expect(caps.must_erase_before_write);
        try std.testing.expect(!caps.read_only);
    }

    test "read is bounds-checked and propagates a HAL failure mid-request" {
        installTestHooks();
        const bd_iface = try setup();
        var buf: [blocks * 512]u8 = undefined;
        try std.testing.expectEqual(xspi.err_out_of_range, bd_iface.read.?(device.ctx, 0, blocks + 1, &buf));
        try std.testing.expectEqual(xspi.err_out_of_range, bd_iface.read.?(device.ctx, blocks, 1, &buf));
        try std.testing.expectEqual(xspi.ok, bd_iface.read.?(device.ctx, 0, blocks, &buf));
        try std.testing.expectEqualSlices(u8, &flash, &buf);
        fail_read_on = reads + 2; // second chunk of a two-chunk 8 KiB read
        try std.testing.expectEqual(err_io, bd_iface.read.?(device.ctx, 0, blocks, &buf));
    }

    test "read honours a sector-aligned base offset" {
        installTestHooks();
        _ = try setup();
        var shifted_state: xspi.State = .{ .instance = 0, .base_off = 0, .block_count = 0, .read_only = false };
        var shifted: xspi.Device = .{ .iface = null, .ctx = null };
        const win_blocks = blocks - xspi.blocks_per_sector;
        try std.testing.expectEqual(xspi.ok, ut_ra8_io_blockdev_xspi_init(&shifted, &shifted_state, 0, xspi.sector_bytes, win_blocks, false));
        var buf: [512]u8 = undefined;
        const err = shifted.iface.?.read.?(shifted.ctx, 0, 1, &buf);
        try std.testing.expectEqual(xspi.ok, err);
        try std.testing.expectEqualSlices(u8, flash[xspi.sector_bytes .. xspi.sector_bytes + 512], &buf);
    }

    test "write runs the whole-sector read-modify-write for a mid-sector block" {
        installTestHooks();
        const bd_iface = try setup();
        var payload: [512]u8 = undefined;
        @memset(&payload, 0xA5);
        const target: u32 = 9; // second block of the second sector
        const sec = (target / xspi.blocks_per_sector) * xspi.sector_bytes;
        const before = flash;
        erases = 0;
        programs = 0;
        try std.testing.expectEqual(xspi.ok, bd_iface.write.?(device.ctx, target, 1, &payload));
        try std.testing.expectEqual(@as(u32, 1), erases);
        // One whole-sector program at the HAL limit (4096 == max_xfer).
        try std.testing.expectEqual(@as(u32, 1), programs);
        try std.testing.expectEqualSlices(u8, &payload, flash[target * 512 .. target * 512 + 512]);
        // Every untouched byte of the sector survives the round trip.
        try std.testing.expectEqualSlices(u8, before[sec .. sec + 512], flash[sec .. sec + 512]);
        try std.testing.expectEqualSlices(u8, before[sec + 1024 .. sec + xspi.sector_bytes], flash[sec + 1024 .. sec + xspi.sector_bytes]);
        // Blocks outside the touched sector are untouched.
        try std.testing.expectEqualSlices(u8, before[xspi.sector_bytes..sec], flash[xspi.sector_bytes..sec]);
    }

    test "write spanning a sector boundary rewrites both sectors" {
        installTestHooks();
        const bd_iface = try setup();
        var payload: [4 * 512]u8 = undefined;
        @memset(&payload, 0x3C);
        const before = flash;
        erases = 0;
        try std.testing.expectEqual(xspi.ok, bd_iface.write.?(device.ctx, 6, 4, &payload));
        try std.testing.expectEqual(@as(u32, 2), erases);
        try std.testing.expectEqualSlices(u8, &payload, flash[6 * 512 .. 10 * 512]);
        // Untouched blocks on both sides of the boundary keep their prior bytes.
        try std.testing.expectEqualSlices(u8, before[5 * 512 .. 6 * 512], flash[5 * 512 .. 6 * 512]);
        try std.testing.expectEqualSlices(u8, before[10 * 512 ..], flash[10 * 512 ..]);
    }

    test "write is bounds-checked, read-only guarded and HAL-failure propagating" {
        installTestHooks();
        const bd_iface = try setup();
        var payload: [512]u8 = undefined;
        @memset(&payload, 0x11);
        try std.testing.expectEqual(xspi.err_out_of_range, bd_iface.write.?(device.ctx, 0, blocks + 1, &payload));
        fail_prog = true;
        try std.testing.expectEqual(err_timeout, bd_iface.write.?(device.ctx, 0, 1, &payload));
        fail_prog = false;
        fail_erase = true;
        try std.testing.expectEqual(err_timeout, bd_iface.write.?(device.ctx, 0, 1, &payload));
        fail_erase = false;
        var ro_state: xspi.State = .{ .instance = 0, .base_off = 0, .block_count = 0, .read_only = false };
        var ro: xspi.Device = .{ .iface = null, .ctx = null };
        try std.testing.expectEqual(xspi.ok, ut_ra8_io_blockdev_xspi_init(&ro, &ro_state, 0, 0, blocks, true));
        try std.testing.expectEqual(xspi.err_not_supported, ro.iface.?.write.?(ro.ctx, 0, 1, &payload));
        try std.testing.expectEqual(xspi.err_not_supported, ro.iface.?.erase.?(ro.ctx, 0, xspi.blocks_per_sector));
    }

    test "erase requires sector alignment and clears the span to all-ones" {
        installTestHooks();
        const bd_iface = try setup();
        try std.testing.expectEqual(xspi.err_invalid_arg, bd_iface.erase.?(device.ctx, 1, xspi.blocks_per_sector));
        try std.testing.expectEqual(xspi.err_invalid_arg, bd_iface.erase.?(device.ctx, 0, xspi.blocks_per_sector - 4));
        try std.testing.expectEqual(xspi.err_out_of_range, bd_iface.erase.?(device.ctx, 0, blocks + xspi.blocks_per_sector));
        erases = 0;
        try std.testing.expectEqual(xspi.ok, bd_iface.erase.?(device.ctx, xspi.blocks_per_sector, 2 * xspi.blocks_per_sector));
        try std.testing.expectEqual(@as(u32, 2), erases);
        var ones: [2 * xspi.sector_bytes]u8 = undefined;
        @memset(&ones, 0xFF);
        try std.testing.expectEqualSlices(u8, flash[xspi.sector_bytes .. 3 * xspi.sector_bytes], &ones);
    }

    test "null ctx and null buffer arguments are refused with a log line each" {
        installTestHooks();
        const bd_iface = try setup();
        var buf: [512]u8 = undefined;
        errors_logged = 0;
        try std.testing.expectEqual(xspi.err_null_ptr, bd_iface.read.?(null, 0, 1, &buf));
        try std.testing.expectEqual(xspi.err_null_ptr, bd_iface.read.?(device.ctx, 0, 1, null));
        try std.testing.expectEqual(xspi.err_null_ptr, bd_iface.write.?(null, 0, 1, &buf));
        try std.testing.expectEqual(xspi.err_null_ptr, bd_iface.write.?(device.ctx, 0, 1, null));
        try std.testing.expectEqual(xspi.err_null_ptr, bd_iface.erase.?(null, 0, xspi.blocks_per_sector));
        var caps: xspi.Caps = undefined;
        try std.testing.expectEqual(xspi.err_null_ptr, bd_iface.get_caps.?(null, &caps));
        try std.testing.expectEqual(xspi.err_null_ptr, bd_iface.get_caps.?(device.ctx, null));
        try std.testing.expectEqual(@as(u32, 7), errors_logged);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.xspi.read = ut_ra8_xspi_flash_read;
        io.hooks.xspi.program = ut_ra8_xspi_flash_program;
        io.hooks.xspi.erase_sector = ut_ra8_xspi_flash_erase_sector;
    }
};
