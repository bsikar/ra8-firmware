//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported entry points for `ra8_tz_secure_boot`.
//!
//! Every symbol `inc/` declares is exported here and nowhere else. The
//! decisions live in `src/internal/`; what this file adds is the register
//! stores, the driver calls and the protection-gate discipline that a host
//! test cannot exercise. Each export is the C prototype's shape exactly:
//! `ra8_err` is `u16` (`enum : u16`), and a pointer the caller may pass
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

const rot_abi = if (root_of_trust) @import("ra8_rot").abi else struct {};

const rot_trailer_bytes: usize = 116;

fn nsRegionEnd(addr: usize) ?usize {
    inline for ([_]sau.Region{ .ns_mram, .ns_sram }) |r| {
        const w = sau.window(r);
        const end = w.base + @as(usize, w.size);
        if (addr >= w.base and addr < end) return end;
    }
    return null;
}

fn validateNsVectorTable(table: [*]const u32) regs.ErrCode {
    if (comptime !mmio.on_target) boot.host.validate_count +|= 1;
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
    if (comptime !mmio.on_target) boot.host.rot_verify_count +|= 1;
    if (comptime !root_of_trust) return regs.Err.ok;
    const base = @intFromPtr(table);
    const region_len: usize = if (comptime mmio.on_target) blk: {
        const end = nsRegionEnd(base) orelse return regs.Err.validation_failed;
        break :blk end - base;
    } else nsimage.min_header_span;

    const body_len = nsimage.signedBodyLenBounded(@as([*]const u8, @ptrCast(table))[0..region_len]);
    if (body_len == 0) return regs.Err.validation_failed;
    if (comptime mmio.on_target) {
        const total = std.math.add(usize, @as(usize, body_len), rot_trailer_bytes) catch {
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
    const arb_store = rot_abi.ra8_rot_antirollback_default_store();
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

// TrustZone secure boot

/// Read the signed body length out of the NS image's root-of-trust header.
pub fn ra8_tz_ns_signed_body_len(ns_vector_table: ?[*]const u32) u32 {
    const table = ns_vector_table orelse return 0;
    return nsimage.signedBodyLen(@ptrCast(table));
}

/// Program the canonical five-region partition.
pub fn ra8_tz_secure_boot_sau_init() regs.ErrCode {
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
    mmio.barrier();

    boot.step = .sau_done;
    return regs.Err.ok;
}

/// Write the two IPC attribution words behind the protection gate.
pub fn ra8_tz_secure_boot_security_init(ipcsar_value: u32, ipcpar_value: u32) regs.ErrCode {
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
pub fn ra8_tz_secure_boot_security_init_map(cfg: ?*const ipc.Attribution) regs.ErrCode {
    const map = cfg orelse return regs.Err.null_ptr;
    if (!ipc.valid(map.*)) return regs.Err.invalid_arg;
    const words = ipc.encode(map.*);
    return ra8_tz_secure_boot_security_init(words.ipcsar, words.ipcpar);
}

/// Commit VTOR_NS / MSP_NS, synchronize barriers, scrub Secure registers, and
/// branch into an already-validated and RoT-verified NS image.
fn jumpNsVerified(table: [*]const u32) regs.ErrCode {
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
        //
        // Per Armv8.1-M Security Extension requirements:
        // - Synchronize SAU/MPU/VTOR_NS/MSP_NS writes with DSB SY + ISB.
        // - Scrub Secure FP/MVE registers (s0-s31, VPR) and integer
        //   caller/callee-saved registers (r1-r12, APSR) before BLXNS so no
        //   Secure pointers or RoT crypto intermediates leak across worlds.
        //   r0 carries only the public Non-Secure reset entry address.
        const ns_entry = reset_entry & ~@as(u32, 1);
        asm volatile (
            \\msr msp_ns, r1
            \\dsb sy
            \\isb
            \\vscclrm {s0-s15, VPR}
            \\vscclrm {s16-s31, VPR}
            \\clrm {r1, r2, r3, r4, r5, r6, r7, r8, r9, r10, r11, r12, APSR}
            \\blxns r0
            :
            : [entry] "{r0}" (ns_entry),
              [sp] "{r1}" (initial_sp),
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

/// Point VTOR_NS at the NS image and branch into it.
pub fn ra8_tz_secure_boot_jump_ns(ns_vector_table: ?[*]const u32) regs.ErrCode {
    const table = ns_vector_table orelse return regs.Err.null_ptr;
    const vt_err = validateNsVectorTable(table);
    if (vt_err != regs.Err.ok) return vt_err;

    const rot_err = verifyNsRootOfTrust(table);
    if (rot_err != regs.Err.ok) return rot_err;

    return jumpNsVerified(table);
}

/// The whole secure boot, in order.
pub fn ra8_tz_secure_boot_run(
    ipcsar_value: u32,
    ipcpar_value: u32,
    ns_vector_table: ?[*]const u32,
) regs.ErrCode {
    const table = ns_vector_table orelse return regs.Err.null_ptr;
    const vt_err = validateNsVectorTable(table);
    if (vt_err != regs.Err.ok) return vt_err;
    const rot_err = verifyNsRootOfTrust(table);
    if (rot_err != regs.Err.ok) return rot_err;

    const sau_err = ra8_tz_secure_boot_sau_init();
    if (sau_err != regs.Err.ok) return sau_err;

    const init_err = ra8_tz_secure_boot_security_init(ipcsar_value, ipcpar_value);
    if (init_err != regs.Err.ok) return init_err;

    return jumpNsVerified(table);
}

/// How far the boot got, for a bench probe.
pub fn ra8_tz_secure_boot_get_step() u8 {
    return @backingInt(boot.step);
}

/// Return the host fixtures to their power-on state (off-target export only).
pub fn ra8_tz_secure_boot_host_reset() void {
    boot.reset();
    hal.reset();
}

/// What the off-target build would have branched to (off-target export only).
pub fn ra8_tz_secure_boot_host_blxns_target() u32 {
    return boot.host.blxns_target;
}

// TrustZone IPC attribution

/// Encode a whole-device attribution map into its two register words.
pub fn ra8_tz_ipc_attribution_encode(
    cfg: ?*const ipc.Attribution,
    out_ipcsar: ?*u32,
    out_ipcpar: ?*u32,
) regs.ErrCode {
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
pub fn ra8_tz_ipc_attribution_cpu1_pingpong(out_cfg: ?*ipc.Attribution) regs.ErrCode {
    const out = out_cfg orelse return regs.Err.null_ptr;
    out.* = ipc.cpu1Pingpong();
    return regs.Err.ok;
}

// TrustZone partition

/// Check a descriptor without applying it.
pub fn ra8_tz_partition_validate(cfg: ?*const partition.Partition) regs.ErrCode {
    const map = cfg orelse return regs.Err.null_ptr;
    return partition.validate(map, hal.regionCount());
}

/// Validate a descriptor, then program the SAU and the SRAM boundaries.
pub fn ra8_tz_partition_apply(cfg: ?*const partition.Partition) regs.ErrCode {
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
    mmio.barrier();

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
pub fn ra8_tz_partition_board_map() *const partition.Partition {
    return &partition.board_map;
}

// TrustZone PSAR

/// Hand peripheral bits to the Non-Secure world, and report what stuck.
pub fn ra8_tz_psar_set_ns(psar_addr: usize, ns_mask: u32, out_seen: ?*u32) regs.ErrCode {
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

/// Read the live CPSCU `IPCSAR` security attribution word.
pub fn ra8_tz_read_ipcsar() u32 {
    return mmio.read32(regs.Addr.ipcsar);
}

/// Read the live PSCU `PSARB` peripheral security attribution word.
pub fn ra8_tz_read_psarb() u32 {
    return mmio.read32(regs.Addr.psarb);
}

/// Read the live PSCU `PPARB` peripheral privilege attribution word.
pub fn ra8_tz_read_pparb() u32 {
    return mmio.read32(regs.Addr.pparb);
}

/// Unlock `PRCR_S` (`PRC1 | PRC4`) and program CPSCU bus/master security
/// attribution registers prior to releasing CPU1; caller must follow with
/// `ra8_tz_prcr_lock()` once CPU1 is released.
pub fn ra8_tz_cpscu_unlock_cpu1_bus() void {
    mmio.write16(regs.Addr.prcr_s, regs.Prcr.open_lpm_sar);
    mmio.write32(regs.Addr.bussara, 0x0000_0001);
    mmio.write32(regs.Addr.bussarb, 0x0000_0001);
    mmio.write32(regs.Addr.bussarc, 0x0000_0001);
    mmio.write32(regs.Addr.cpusar, 0x0000_0000);
    mmio.write32(regs.Addr.mmpusara, 0xFFFF_FFFF);
    mmio.write32(regs.Addr.mmpusarb, 0xFFFF_FFFF);
}

/// Restore `PRCR_S` write protection (`0xA500`).
pub fn ra8_tz_prcr_lock() void {
    mmio.write16(regs.Addr.prcr_s, regs.Prcr.close);
}

test "sau_init refuses silicon short of the five published regions" {
    fresh();
    hal.fake.implemented = 4;
    try std.testing.expectEqual(regs.Err.not_supported, abi.ra8_tz_secure_boot_sau_init());
    // Refused before the driver was called at all.
    try std.testing.expectEqual(@as(u8, 0), hal.fake.configure_count);
    try std.testing.expectEqual(boot.Step.idle, boot.step);
}

test "sau_init hands the driver the five-region partition and stamps the step" {
    fresh();
    hal.fake.implemented = 8;
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_secure_boot_sau_init());
    try std.testing.expectEqual(@as(u8, 1), hal.fake.configure_count);
    try std.testing.expectEqual(@as(u8, sau.Region.count), hal.fake.last_region_count);
    try std.testing.expect(!hal.fake.last_all_ns);
    try std.testing.expectEqual(boot.Step.sau_done, boot.step);
}

test "a driver refusal is passed through and does not claim the step" {
    fresh();
    hal.fake.configure_result = regs.Err.invalid_arg;
    try std.testing.expectEqual(regs.Err.invalid_arg, abi.ra8_tz_secure_boot_sau_init());
    try std.testing.expectEqual(boot.Step.idle, boot.step);
}

test "security_init writes both words inside a balanced gate" {
    fresh();
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_secure_boot_security_init(0x50000, 0x3));
    try std.testing.expectEqual(@as(u32, 0x50000), boot.host.ipcsar_value);
    try std.testing.expectEqual(@as(u32, 0x3), boot.host.ipcpar_value);
    try std.testing.expectEqual(@as(u8, 1), boot.host.prcr_unlock_count);
    try std.testing.expect(boot.host.balanced());
    // The gate is left closed, not merely balanced.
    try std.testing.expectEqual(regs.Prcr.close, boot.host.prcr_s_last);
    try std.testing.expectEqual(boot.Step.prcr_relocked, boot.step);
}

test "security_init_map refuses a bad descriptor before the gate opens" {
    fresh();
    var cfg = ipc.cpu1Pingpong();
    cfg.target[0].world = @fromBackingInt(@intCast(7));
    try std.testing.expectEqual(
        regs.Err.invalid_arg,
        abi.ra8_tz_secure_boot_security_init_map(&cfg),
    );
    try std.testing.expectEqual(@as(u8, 0), boot.host.prcr_unlock_count);
    try std.testing.expectEqual(@as(u32, 0), boot.host.ipcsar_value);
}

test "security_init_map applies the cpu1_pingpong map" {
    fresh();
    const cfg = ipc.cpu1Pingpong();
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_secure_boot_security_init_map(&cfg));
    try std.testing.expectEqual(@as(u32, 0x50000), boot.host.ipcsar_value);
    try std.testing.expect(boot.host.balanced());
}

test "every pointer the C ABI may pass as NULL is refused, not dereferenced" {
    fresh();
    try std.testing.expectEqual(regs.Err.null_ptr, abi.ra8_tz_secure_boot_security_init_map(null));
    try std.testing.expectEqual(regs.Err.null_ptr, abi.ra8_tz_secure_boot_jump_ns(null));
    try std.testing.expectEqual(regs.Err.null_ptr, abi.ra8_tz_secure_boot_run(0, 0, null));
    try std.testing.expectEqual(regs.Err.null_ptr, abi.ra8_tz_partition_validate(null));
    try std.testing.expectEqual(regs.Err.null_ptr, abi.ra8_tz_partition_apply(null));
    try std.testing.expectEqual(regs.Err.null_ptr, abi.ra8_tz_ipc_attribution_cpu1_pingpong(null));
    try std.testing.expectEqual(@as(u32, 0), abi.ra8_tz_ns_signed_body_len(null));
}

test "encode refuses on a null output without writing the other one" {
    fresh();
    const cfg = ipc.cpu1Pingpong();
    var sar: u32 = 0xAAAA;
    try std.testing.expectEqual(
        regs.Err.null_ptr,
        abi.ra8_tz_ipc_attribution_encode(&cfg, &sar, null),
    );
    try std.testing.expectEqual(@as(u32, 0xAAAA), sar);
}

test "encode writes both words for a good descriptor" {
    fresh();
    const cfg = ipc.cpu1Pingpong();
    var sar: u32 = 0;
    var par: u32 = 0;
    try std.testing.expectEqual(
        regs.Err.ok,
        abi.ra8_tz_ipc_attribution_encode(&cfg, &sar, &par),
    );
    try std.testing.expectEqual(@as(u32, 0x50000), sar);
    try std.testing.expectEqual(@as(u32, 0), par);
}

test "jump_ns rejects the two vectors that mean no image" {
    fresh();
    const zeroed = nsTable(0x2000_0000, 0);
    try std.testing.expectEqual(regs.Err.invalid_arg, abi.ra8_tz_secure_boot_jump_ns(&zeroed));
    const erased = nsTable(0x2000_0000, 0xFFFF_FFFF);
    try std.testing.expectEqual(regs.Err.invalid_arg, abi.ra8_tz_secure_boot_jump_ns(&erased));
    try std.testing.expectEqual(@as(u32, 0), boot.host.vtor_ns);
}

test "jump_ns arms VTOR and captures what it would have branched to" {
    fresh();
    const table = nsTable(0x2010_0000, 0x0208_0401);
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_secure_boot_jump_ns(&table));
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&table))), boot.host.vtor_ns);
    try std.testing.expectEqual(@as(u32, 0x0208_0401), abi.ra8_tz_secure_boot_host_blxns_target());
    try std.testing.expectEqual(@as(u32, 0x2010_0000), boot.host.blxns_msp_ns);
    try std.testing.expectEqual(@as(u8, @backingInt(boot.Step.branched)), abi.ra8_tz_secure_boot_get_step());
}

test "run walks sau, security and jump in that order without double-verifying RoT" {
    fresh();
    const table = nsTable(0x2010_0000, 0x0208_0401);
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_secure_boot_run(0x50000, 0, &table));
    try std.testing.expectEqual(@as(u8, 1), hal.fake.configure_count);
    try std.testing.expectEqual(@as(u32, 0x50000), boot.host.ipcsar_value);
    try std.testing.expectEqual(@as(u32, 0x0208_0401), boot.host.blxns_target);
    try std.testing.expectEqual(@as(u8, 1), boot.host.validate_count);
    try std.testing.expectEqual(@as(u8, 1), boot.host.rot_verify_count);
    try std.testing.expect(boot.host.balanced());
}

test "run stops at the first failure and never reaches the branch" {
    fresh();
    hal.fake.implemented = 4;
    const table = nsTable(0x2010_0000, 0x0208_0401);
    try std.testing.expectEqual(
        regs.Err.not_supported,
        abi.ra8_tz_secure_boot_run(0x50000, 0, &table),
    );
    try std.testing.expectEqual(@as(u32, 0), boot.host.blxns_target);
    try std.testing.expectEqual(@as(u32, 0), boot.host.ipcsar_value);
}

test "the board map the ABI hands out is the one the validator accepts" {
    fresh();
    const map = abi.ra8_tz_partition_board_map();
    try std.testing.expectEqual(@as(u8, 5), map.sau_region_count);
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_partition_validate(map));
}

test "apply programs the SAU and leaves the boundary alone when none is named" {
    fresh();
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_partition_apply(&partition.board_map));
    try std.testing.expectEqual(@as(u8, 1), hal.fake.configure_count);
    try std.testing.expectEqual(@as(u8, 0), hal.fake.boundary_count);
    // No boundary work means the gate was never opened.
    try std.testing.expectEqual(@as(u8, 0), boot.host.prcr_unlock_count);
}

test "apply writes every bank behind a gate it closes again" {
    fresh();
    const boundary = [_]u32{ 0, 0x2000, 0x4000, 0x6000 };
    var map = partition.board_map;
    map.sram_boundary = &boundary;
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_partition_apply(&map));
    try std.testing.expectEqual(@as(u8, 4), hal.fake.boundary_count);
    try std.testing.expectEqual(@as(u32, 0x6000), hal.fake.last_offset);
    try std.testing.expect(boot.host.balanced());
    try std.testing.expectEqual(regs.Prcr.close, boot.host.prcr_s_last);
}

test "a bank that refuses stops the run and STILL closes the gate" {
    fresh();
    const boundary = [_]u32{ 0, 0x2000, 0x4000, 0x6000 };
    var map = partition.board_map;
    map.sram_boundary = &boundary;
    hal.fake.boundary_result = regs.Err.invalid_arg;
    try std.testing.expectEqual(regs.Err.invalid_arg, abi.ra8_tz_partition_apply(&map));
    try std.testing.expectEqual(@as(u8, 1), hal.fake.boundary_count);
    // This is the rule the C macro enforced with a loop increment: leaving
    // the protected scope early must not skip the re-lock.
    try std.testing.expect(boot.host.balanced());
    try std.testing.expectEqual(regs.Prcr.close, boot.host.prcr_s_last);
}

test "apply refuses an invalid descriptor before the driver is called" {
    fresh();
    var map = partition.board_map;
    map.sau_region_count = 99;
    try std.testing.expectEqual(regs.Err.not_supported, abi.ra8_tz_partition_apply(&map));
    try std.testing.expectEqual(@as(u8, 0), hal.fake.configure_count);
}

test "psar refuses a null register address before the gate opens" {
    fresh();
    var seen: u32 = 0;
    try std.testing.expectEqual(regs.Err.invalid_arg, abi.ra8_tz_psar_set_ns(0, 0xF, &seen));
    try std.testing.expectEqual(@as(u8, 0), boot.host.prcr_unlock_count);
}

test "an empty mask observes without opening the gate" {
    fresh();
    boot.host.write32(0x4020_4004, 0x30);
    var seen: u32 = 0;
    try std.testing.expectEqual(regs.Err.invalid_arg, abi.ra8_tz_psar_set_ns(0x4000_8000, 0b1, &seen));
    try std.testing.expectEqual(regs.Err.invalid_arg, abi.ra8_tz_psar_set_ns(0x4020_4005, 0b1, &seen));
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_psar_set_ns(0x4020_4004, 0, &seen));
    try std.testing.expectEqual(@as(u32, 0x30), seen);
    try std.testing.expectEqual(@as(u8, 0), boot.host.prcr_unlock_count);
}

test "psar ORs the mask in, reports what stuck and closes the gate" {
    fresh();
    boot.host.write32(0x4020_4004, 0b0100);
    var seen: u32 = 0;
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_psar_set_ns(0x4020_4004, 0b0011, &seen));
    // Bits already handed over stay handed over.
    try std.testing.expectEqual(@as(u32, 0b0111), seen);
    try std.testing.expect(boot.host.balanced());
    try std.testing.expectEqual(regs.Prcr.close, boot.host.prcr_s_last);
}

test "psar tolerates a caller that does not want the read-back" {
    fresh();
    try std.testing.expectEqual(regs.Err.ok, abi.ra8_tz_psar_set_ns(0x4020_4004, 0b1, null));
    try std.testing.expect(boot.host.balanced());
}

test "get_step tracks the sequence rather than being written by hand" {
    fresh();
    try std.testing.expectEqual(@as(u8, 0), abi.ra8_tz_secure_boot_get_step());
    _ = abi.ra8_tz_secure_boot_sau_init();
    try std.testing.expectEqual(@as(u8, 1), abi.ra8_tz_secure_boot_get_step());
    _ = abi.ra8_tz_secure_boot_security_init(0, 0);
    try std.testing.expectEqual(@as(u8, 4), abi.ra8_tz_secure_boot_get_step());
}

test "host_reset returns both the sequencer and the driver fake to power-on" {
    fresh();
    _ = abi.ra8_tz_secure_boot_sau_init();
    _ = abi.ra8_tz_secure_boot_security_init(0xDEAD, 0xBEEF);
    fresh();
    try std.testing.expectEqual(@as(u8, 0), abi.ra8_tz_secure_boot_get_step());
    try std.testing.expectEqual(@as(u32, 0), boot.host.ipcsar_value);
    try std.testing.expectEqual(@as(u8, 0), hal.fake.configure_count);
}

const abi = @This();

/// A 4-byte-aligned NS vector table: initial SP, then the reset entry.
fn nsTable(sp: u32, entry: u32) [2]u32 {
    return .{ sp, entry };
}

fn fresh() void {
    abi.ra8_tz_secure_boot_host_reset();
}

test "cpscu unlock for cpu1 release balances PRCR and reads PSARB/PPARB/IPCSAR" {
    fresh();
    abi.ra8_tz_cpscu_unlock_cpu1_bus();
    try std.testing.expectEqual(regs.Prcr.open_lpm_sar, boot.host.prcr_s_last);
    try std.testing.expectEqual(@as(u8, 1), boot.host.prcr_unlock_count);
    abi.ra8_tz_prcr_lock();
    try std.testing.expect(boot.host.balanced());
    try std.testing.expectEqual(regs.Prcr.close, boot.host.prcr_s_last);

    boot.host.write32(regs.Addr.psarb, 0x1234_5678);
    try std.testing.expectEqual(@as(u32, 0x1234_5678), abi.ra8_tz_read_psarb());
    boot.host.write32(regs.Addr.pparb, 0x8765_4321);
    try std.testing.expectEqual(@as(u32, 0x8765_4321), abi.ra8_tz_read_pparb());
    _ = abi.ra8_tz_read_ipcsar();
}
