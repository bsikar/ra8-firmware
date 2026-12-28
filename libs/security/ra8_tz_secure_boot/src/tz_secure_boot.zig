//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported entry points for `ra8_tz_secure_boot`.
//!
//! Every symbol `inc/` declares is exported here and nowhere else. The
//! decisions live in `src/internal/`; what this file adds is the register
//! stores, the driver calls and the protection-gate discipline that a host
//! test cannot exercise. Each export is the C prototype's shape exactly:
//! `ra8_err_t` is `u16` (`enum : uint16_t`), and a pointer the caller may pass
//! as NULL is an optional so the null check cannot be forgotten.

const std = @import("std");
const build_options = @import("build_options");

// Re-exported, not merely imported: the ABI tests drive the same module
// instances these exports mutate, and a second instance would be a second set
// of globals that agrees with nothing.
pub const boot = @import("internal/boot.zig");
pub const hal = @import("internal/hal.zig");
pub const ipc = @import("internal/ipc.zig");
pub const mmio = @import("internal/mmio.zig");
pub const nsimage = @import("internal/nsimage.zig");
pub const partition = @import("internal/partition.zig");
pub const psar = @import("internal/psar.zig");
pub const regs = @import("internal/regs.zig");
pub const sau = @import("internal/sau.zig");

/// Whether the NS image must authenticate before the jump.
/// Callers enabling `-Denable-root-of-trust=true` must link `ra8_rot`.
const root_of_trust: bool = build_options.root_of_trust;

const rot_abi = if (root_of_trust) struct {
    pub extern fn ra8_rot_trailer_after(image_base: ?*const anyopaque, body_len: u32) callconv(.c) ?*const anyopaque;
    pub extern fn ra8_rot_verify_image(body: ?[*]const u8, body_len: u32, trailer: ?*const anyopaque) callconv(.c) u16;
    pub extern fn ra8_rot_trailer_image_version(trailer: ?*const anyopaque) callconv(.c) u32;
    pub extern fn ra8_rot_antirollback_default_store() callconv(.c) ?*const anyopaque;
    pub extern fn ra8_rot_antirollback_verify(store: ?*const anyopaque, image_version: u32) callconv(.c) u16;
} else struct {};

const k_rot_trailer_bytes: usize = 116;

fn nsRegionEnd(addr: usize) ?usize {
    inline for ([_]sau.Region{ .ns_mram, .ns_sram }) |r| {
        const w = sau.window(r);
        const end = w.base + @as(usize, w.size);
        if (addr >= w.base and addr < end) return end;
    }
    return null;
}

fn validateNsVectorTable(table: [*]const u32) regs.ErrCode {
    const base = @intFromPtr(table);
    if (comptime mmio.on_target) {
        if ((base & 0x7F) != 0) return regs.Err.invalid_arg;
        const end = nsRegionEnd(base) orelse return regs.Err.invalid_arg;
        if (end - base < 2 * @sizeOf(u32)) return regs.Err.invalid_arg;
    } else {
        if (base % 4 != 0) return regs.Err.invalid_arg;
    }

    const initial_sp = table[0];
    const reset_entry = table[1];
    if (reset_entry == 0 or reset_entry == std.math.maxInt(u32)) return regs.Err.invalid_arg;
    if ((initial_sp & 7) != 0 or initial_sp == 0) return regs.Err.invalid_arg;
    if ((reset_entry & 1) == 0) return regs.Err.invalid_arg;

    if (comptime mmio.on_target) {
        const exec_addr = reset_entry & ~@as(u32, 1);
        if (nsRegionEnd(exec_addr) == null) return regs.Err.invalid_arg;
        const sram_win = sau.window(.ns_sram);
        if (initial_sp <= sram_win.base or initial_sp > sram_win.base + @as(usize, sram_win.size)) {
            return regs.Err.invalid_arg;
        }
    }
    return regs.Err.ok;
}

fn verifyNsRootOfTrust(table: [*]const u32) regs.ErrCode {
    if (comptime !root_of_trust) return regs.Err.ok;
    const base = @intFromPtr(table);
    const region_len: usize = if (comptime mmio.on_target) blk: {
        const end = nsRegionEnd(base) orelse return regs.Err.validation_failed;
        break :blk end - base;
    } else nsimage.min_header_span;

    const body_len = nsimage.signedBodyLenBounded(@as([*]const u8, @ptrCast(table))[0..region_len]);
    if (body_len == 0) return regs.Err.validation_failed;
    if (comptime mmio.on_target) {
        const total = std.math.add(usize, @as(usize, body_len), k_rot_trailer_bytes) catch {
            return regs.Err.validation_failed;
        };
        if (total > region_len) return regs.Err.validation_failed;
    }
    const trailer = rot_abi.ra8_rot_trailer_after(@ptrCast(table), body_len) orelse {
        return regs.Err.validation_failed;
    };
    const verify_err = rot_abi.ra8_rot_verify_image(@ptrCast(table), body_len, trailer);
    if (verify_err != regs.Err.ok) return regs.Err.validation_failed;

    const img_ver = rot_abi.ra8_rot_trailer_image_version(trailer);
    const arb_store = rot_abi.ra8_rot_antirollback_default_store() orelse {
        return regs.Err.validation_failed;
    };
    const arb_err = rot_abi.ra8_rot_antirollback_verify(arb_store, img_ver);
    if (arb_err != regs.Err.ok) return regs.Err.validation_failed;
    return regs.Err.ok;
}

// The protection gate

/// Open PRC4 so the CPSCU block accepts writes.
fn gateOpen() void {
    mmio.write16(regs.Addr.prcr_s, regs.Prcr.open);
}

/// Restore write protection. Every `gateOpen` is paired with one of these on
/// every path, which is why the callers below leave their loops by breaking
/// rather than returning.
fn gateClose() void {
    mmio.write16(regs.Addr.prcr_s, regs.Prcr.close);
}

// ra8_tz_secure_boot.h

/// Read the signed body length out of the NS image's root-of-trust header.
pub export fn ra8_tz_ns_signed_body_len(ns_vector_table: ?[*]const u32) callconv(.c) u32 {
    const table = ns_vector_table orelse return 0;
    return nsimage.signedBodyLen(@ptrCast(table));
}

/// Program the canonical five-region partition.
pub export fn ra8_tz_secure_boot_sau_init() callconv(.c) regs.ErrCode {
    // Checked here rather than left to the driver so a shortfall keeps
    // reporting not_supported, which is this function's published contract.
    if (!sau.supported(hal.regionCount())) return regs.Err.not_supported;

    const cfg: hal.SauCfg = .{
        .regions = &sau.regions,
        .region_count = @intCast(sau.Region.count),
        .all_ns = sau.all_ns,
    };
    const err = hal.configure(&cfg);
    if (err != regs.Err.ok) return err;

    boot.step = .sau_done;
    return regs.Err.ok;
}

/// Write the two IPC attribution words behind the protection gate.
pub export fn ra8_tz_secure_boot_security_init(ipcsar_value: u32, ipcpar_value: u32) callconv(.c) regs.ErrCode {
    gateOpen();
    boot.step = .prcr_unlocked;

    mmio.write32(regs.Addr.ipcsar, ipcsar_value);
    mmio.write32(regs.Addr.ipcpar, ipcpar_value);
    boot.step = .ipcsar_written;

    gateClose();
    boot.step = .prcr_relocked;

    mmio.barrier();
    return regs.Err.ok;
}

/// Encode a descriptor and apply it. A bad descriptor returns before the
/// gate is ever opened.
pub export fn ra8_tz_secure_boot_security_init_map(cfg: ?*const ipc.Attribution) callconv(.c) regs.ErrCode {
    const map = cfg orelse return regs.Err.null_ptr;
    if (!ipc.valid(map.*)) return regs.Err.invalid_arg;
    const words = ipc.encode(map.*);
    return ra8_tz_secure_boot_security_init(words.ipcsar, words.ipcpar);
}

/// Point VTOR_NS at the NS image and branch into it.
pub export fn ra8_tz_secure_boot_jump_ns(ns_vector_table: ?[*]const u32) callconv(.c) regs.ErrCode {
    const table = ns_vector_table orelse return regs.Err.null_ptr;
    const vt_err = validateNsVectorTable(table);
    if (vt_err != regs.Err.ok) return vt_err;

    const rot_err = verifyNsRootOfTrust(table);
    if (rot_err != regs.Err.ok) return rot_err;

    const base = @intFromPtr(table);
    const initial_sp = table[0];
    const reset_entry = table[1];

    mmio.write32(regs.Addr.vtor_ns, @truncate(base));
    boot.step = .blxns_armed;

    if (comptime mmio.on_target) {
        // BLXNS switches world only when bit 0 of the target is clear: that
        // bit is the function-descriptor Secure marker, not the Thumb bit.
        // The NS reset vector carries the Thumb bit, so it MUST be cleared,
        // or the "NS" image runs Secure on the Secure stack and every cmse
        // check in the veneers misfires.
        const ns_entry = reset_entry & ~@as(u32, 1);
        asm volatile (
            \\msr msp_ns, %[sp]
            \\blxns %[entry]
            :
            : [sp] "r" (initial_sp),
              [entry] "r" (ns_entry),
            : .{ .memory = true });
        // Fail closed if BLXNS ever returns on silicon.
        while (true) {
            asm volatile ("wfi" ::: .{ .memory = true });
        }
    }

    boot.host.blxns_msp_ns = initial_sp;
    boot.host.blxns_target = reset_entry;
    boot.step = .branched;
    return regs.Err.ok;
}

/// The whole secure boot, in order.
pub export fn ra8_tz_secure_boot_run(
    ipcsar_value: u32,
    ipcpar_value: u32,
    ns_vector_table: ?[*]const u32,
) callconv(.c) regs.ErrCode {
    const table = ns_vector_table orelse return regs.Err.null_ptr;
    const vt_err = validateNsVectorTable(table);
    if (vt_err != regs.Err.ok) return vt_err;
    const rot_err = verifyNsRootOfTrust(table);
    if (rot_err != regs.Err.ok) return rot_err;

    const sau_err = ra8_tz_secure_boot_sau_init();
    if (sau_err != regs.Err.ok) return sau_err;

    const init_err = ra8_tz_secure_boot_security_init(ipcsar_value, ipcpar_value);
    if (init_err != regs.Err.ok) return init_err;

    return ra8_tz_secure_boot_jump_ns(table);
}

/// How far the boot got, for a bench probe.
pub export fn ra8_tz_secure_boot_get_step() callconv(.c) u8 {
    return @backingInt(boot.step);
}

/// Return the host fixtures to their power-on state (off-target export only).
pub fn ra8_tz_secure_boot_host_reset() callconv(.c) void {
    boot.reset();
    hal.reset();
}

/// What the off-target build would have branched to (off-target export only).
pub fn ra8_tz_secure_boot_host_blxns_target() callconv(.c) u32 {
    return boot.host.blxns_target;
}

comptime {
    if (!mmio.on_target) {
        @export(&ra8_tz_secure_boot_host_reset, .{ .name = "ra8_tz_secure_boot_host_reset" });
        @export(&ra8_tz_secure_boot_host_blxns_target, .{ .name = "ra8_tz_secure_boot_host_blxns_target" });
    }
}

// ra8_tz_ipc_attr.h

/// Encode a whole-device attribution map into its two register words.
pub export fn ra8_tz_ipc_attribution_encode(
    cfg: ?*const ipc.Attribution,
    out_ipcsar: ?*u32,
    out_ipcpar: ?*u32,
) callconv(.c) regs.ErrCode {
    const map = cfg orelse return regs.Err.null_ptr;
    const sar = out_ipcsar orelse return regs.Err.null_ptr;
    const par = out_ipcpar orelse return regs.Err.null_ptr;
    // Validated before either output is touched, so a refused call leaves the
    // caller's words exactly as it found them.
    if (!ipc.valid(map.*)) return regs.Err.invalid_arg;

    const words = ipc.encode(map.*);
    sar.* = words.ipcsar;
    par.* = words.ipcpar;
    return regs.Err.ok;
}

/// The map the cpu1_pingpong app runs.
pub export fn ra8_tz_ipc_attribution_cpu1_pingpong(out_cfg: ?*ipc.Attribution) callconv(.c) regs.ErrCode {
    const out = out_cfg orelse return regs.Err.null_ptr;
    out.* = ipc.cpu1Pingpong();
    return regs.Err.ok;
}

// ra8_tz_partition.h

/// Check a descriptor without applying it.
pub export fn ra8_tz_partition_validate(cfg: ?*const partition.Partition) callconv(.c) regs.ErrCode {
    const map = cfg orelse return regs.Err.null_ptr;
    return partition.validate(map, hal.regionCount());
}

/// Validate a descriptor, then program the SAU and the SRAM boundaries.
pub export fn ra8_tz_partition_apply(cfg: ?*const partition.Partition) callconv(.c) regs.ErrCode {
    const map = cfg orelse return regs.Err.null_ptr;

    const check = partition.validate(map, hal.regionCount());
    if (check != regs.Err.ok) return check;

    const sau_cfg: hal.SauCfg = .{
        .regions = map.sau_regions,
        .region_count = map.sau_region_count,
        .all_ns = map.sau_all_ns,
    };
    const err = hal.configure(&sau_cfg);
    if (err != regs.Err.ok) return err;

    const boundary = map.sram_boundary orelse return regs.Err.ok;

    gateOpen();
    var failed: regs.ErrCode = regs.Err.ok;
    for (0..partition.Limits.sram_bank_count) |bank| {
        const bank_err = hal.setBoundary(@intCast(bank), boundary[bank]);
        if (bank_err != regs.Err.ok) {
            failed = bank_err;
            break; // Never return from inside the gate: the close below is the re-lock.
        }
    }
    gateClose();
    mmio.barrier();
    return failed;
}

/// The board's own partition.
pub export fn ra8_tz_partition_board_map() callconv(.c) *const partition.Partition {
    return &partition.board_map;
}

// ra8_tz_psar.h

/// Hand peripheral bits to the Non-Secure world, and report what stuck.
pub export fn ra8_tz_psar_set_ns(psar_addr: usize, ns_mask: u32, out_seen: ?*u32) callconv(.c) regs.ErrCode {
    switch (psar.plan(psar_addr, ns_mask)) {
        .reject => |err| return err,
        // An empty mask reports the current value without opening the gate.
        .observe => {
            if (out_seen) |seen| seen.* = mmio.read32(psar_addr);
            return regs.Err.ok;
        },
        .apply => |bits| {
            gateOpen();
            mmio.write32(psar_addr, psar.merged(mmio.read32(psar_addr), bits));

            var seen_value: u32 = 0;
            for (0..regs.Psar.readback_spins) |_| {
                seen_value = mmio.read32(psar_addr);
                if (psar.settled(seen_value, bits)) break;
            }
            gateClose();

            if (out_seen) |seen| seen.* = seen_value;
            return if (psar.settled(seen_value, bits)) regs.Err.ok else regs.Err.timeout;
        },
    }
}
