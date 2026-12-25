//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-truth counter collection, DWARF symbolicated backtrace extraction,
//! `device_metrics` readout, `CountRule` evaluation, and `hardware_truth.json`
//! serialization for `ra8_eil` (RFC 0002 Rev 2 §2.2 & §4).

const std = @import("std");
const ra8 = @import("ra8");
const manifest_loader = @import("manifest_loader.zig");
const reports = @import("reports.zig");

const scb_cfsr_addr: u32 = 0xE000_ED28;
const scb_hfsr_addr: u32 = 0xE000_ED2C;
const scb_mmfar_addr: u32 = 0xE000_ED34;
const scb_bfar_addr: u32 = 0xE000_ED38;
const sau_sfsr_addr: u32 = 0xE000_EDE4;

pub const BacktraceFrame = struct {
    pc: u32,
    exact: bool,
    symbol: []const u8,
    offset: u32,
};

pub const Counters = struct {
    mpu_violations: u64 = 0,
    sau_secure_faults: u64 = 0,
    bus_faults: u64 = 0,
    ecc_single_bit: u64 = 0,
    ecc_double_bit: u64 = 0,
    poeg_trips: u64 = 0,
    wdt_underflows: u64 = 0,
    iwdt_underflows: u64 = 0,
    mipi_phy_errors: u64 = 0,
    bkpt_hits: u64 = 0,
    unmapped_accesses: u64 = 0,
};

pub const CrashRegs = struct {
    pc: u32 = 0,
    lr: u32 = 0,
    sp: u32 = 0,
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    sfsr: u32 = 0,
    stop_reason: []const u8 = "clean",
};

pub const MetricsSummary = struct {
    msp_used_bytes: ?u64 = null,
    irq_latency_max_cycles: ?u64 = null,
    dma_transfers: u64 = 0,
    npu_inferences: u64 = 0,
    retired_instructions: u64 = 0,
    virtual_ns: u64 = 0,
};

pub const HardwareTruthSnapshot = struct {
    counters: Counters = .{},
    crash: CrashRegs = .{},
    metrics: MetricsSummary = .{},
    backtrace: []const BacktraceFrame = &.{},
    rtos_active: bool = false,
};

fn readWordOrZero(session: *ra8.session.api.Session, addr: u32) u32 {
    var buf: [4]u8 = .{ 0, 0, 0, 0 };
    session.read(.cpu0, addr, &buf) catch return 0;
    return std.mem.readInt(u32, &buf, .little);
}

pub fn collect(
    arena: std.mem.Allocator,
    harness: *ra8.session.harness.Harness,
    stop_reason: []const u8,
    bkpt_hits: u64,
    collect_backtrace: bool,
) !HardwareTruthSnapshot {
    const sess = harness.session();
    const board = harness.board();
    const state = harness.state;

    var poeg_trips: u64 = 0;
    for (board.shutoff.groups) |g| {
        poeg_trips += g.asserts;
    }

    // SRAMESR stores 2 bits per SRAM bank (bit 2*b = 1-bit ECC, bit 2*b+1 = 2-bit ECC).
    var ecc_1b: u64 = 0;
    var ecc_2b: u64 = 0;
    const esr = board.ecc.esr;
    for (0..4) |bank| {
        const shift_1: u4 = @intCast(bank * 2);
        const shift_2: u4 = @intCast(bank * 2 + 1);
        if ((esr & (@as(u16, 1) << shift_1)) != 0) ecc_1b += 1;
        if ((esr & (@as(u16, 1) << shift_2)) != 0) ecc_2b += 1;
    }

    const cfsr = readWordOrZero(sess, scb_cfsr_addr);
    const hfsr = readWordOrZero(sess, scb_hfsr_addr);
    const mmfar = readWordOrZero(sess, scb_mmfar_addr);
    const bfar = readWordOrZero(sess, scb_bfar_addr);
    const sfsr = readWordOrZero(sess, sau_sfsr_addr);

    const sau_faults: u64 = @as(u64, board.partitions.refused) + (if (sfsr != 0) @as(u64, 1) else @as(u64, 0));
    const bus_faults: u64 = @as(u64, state.bus_tally.raised) + @as(u64, state.bus_tally.escalated);

    const counters: Counters = .{
        .mpu_violations = board.guard.latch.violations,
        .sau_secure_faults = sau_faults,
        .bus_faults = bus_faults,
        .ecc_single_bit = ecc_1b,
        .ecc_double_bit = ecc_2b,
        .poeg_trips = poeg_trips,
        .wdt_underflows = board.watchdog.underflows,
        .iwdt_underflows = board.heartbeat.underflows,
        .mipi_phy_errors = 0,
        .bkpt_hits = bkpt_hits,
        .unmapped_accesses = if (state.bus_miss != 0) @as(u64, 1) else 0,
    };

    const pc = sess.register(.cpu0, .pc) catch 0;
    const lr = sess.register(.cpu0, .lr) catch 0;
    const sp = sess.register(.cpu0, .sp) catch 0;

    const dm = ra8.session.device_metrics.read(sess, .cpu0);
    const msp_used: ?u64 = if (dm.msp.known()) dm.msp.used() else null;
    const irq_max: ?u64 = if (dm.irq_latency.irq_count > 0) dm.irq_latency.irq_max_latency_cycles else null;

    var frames_list: std.ArrayList(BacktraceFrame) = .empty;
    if (collect_backtrace) {
        const img = harness.image();
        if (sess.view(.cpu0)) |view| {
            if (ra8.session.unwind.registersOf(view)) |regs| {
                const psp = sess.register(.cpu0, .psp) catch sp;
                const UnwindMem = struct {
                    v: ra8.session.core_view.View,
                    pub fn readWord(self: @This(), addr: u32) !u32 {
                        var b: [4]u8 = undefined;
                        try self.v.read(addr, &b);
                        return std.mem.readInt(u32, &b, .little);
                    }
                };
                const mem: UnwindMem = .{ .v = view };
                const frame_sec = ra8.session.dwarf.line.section(img, ".debug_frame");
                var raw_frames: [32]ra8.session.unwind.Frame = undefined;
                const count = ra8.session.unwind.walk(frame_sec, regs, psp, mem, &raw_frames);
                for (raw_frames[0..count]) |rf| {
                    var sym_name: []const u8 = "<unknown>";
                    var off: u32 = 0;
                    if (ra8.session.symbols.inside(img, rf.pc)) |in| {
                        sym_name = in.name;
                        off = in.offset;
                    }
                    try frames_list.append(arena, .{
                        .pc = rf.pc,
                        .exact = rf.exact,
                        .symbol = sym_name,
                        .offset = off,
                    });
                }
            } else |_| {}
        } else |_| {}
    }

    return .{
        .counters = counters,
        .crash = .{
            .pc = pc,
            .lr = lr,
            .sp = sp,
            .cfsr = cfsr,
            .hfsr = hfsr,
            .mmfar = mmfar,
            .bfar = bfar,
            .sfsr = sfsr,
            .stop_reason = stop_reason,
        },
        .metrics = .{
            .msp_used_bytes = msp_used,
            .irq_latency_max_cycles = irq_max,
            .dma_transfers = dm.dma.dma_transfers,
            .npu_inferences = dm.npu.npu_active_cycles,
            .retired_instructions = state.cpu.retired,
            .virtual_ns = sess.now() catch 0,
        },
        .backtrace = try frames_list.toOwnedSlice(arena),
        .rtos_active = state.tracer != null,
    };
}

/// Evaluate all hardware-truth rules and return a human-readable violation string
/// (or `null` when every rule passes).
pub fn evaluateRules(
    arena: std.mem.Allocator,
    rules: manifest_loader.HardwareTruthRules,
    budgets: manifest_loader.Budgets,
    snap: HardwareTruthSnapshot,
) !?[]const u8 {
    const c = snap.counters;
    if (!rules.mpu_violations.matches(c.mpu_violations))
        return try std.fmt.allocPrint(arena, "hardware_truth: mpu_violations={d} failed rule", .{c.mpu_violations});
    if (!rules.sau_secure_faults.matches(c.sau_secure_faults))
        return try std.fmt.allocPrint(arena, "hardware_truth: sau_secure_faults={d} failed rule", .{c.sau_secure_faults});
    if (!rules.bus_faults.matches(c.bus_faults))
        return try std.fmt.allocPrint(arena, "hardware_truth: bus_faults={d} failed rule", .{c.bus_faults});
    if (!rules.ecc_single_bit.matches(c.ecc_single_bit))
        return try std.fmt.allocPrint(arena, "hardware_truth: ecc_single_bit={d} failed rule", .{c.ecc_single_bit});
    if (!rules.ecc_double_bit.matches(c.ecc_double_bit))
        return try std.fmt.allocPrint(arena, "hardware_truth: ecc_double_bit={d} failed rule", .{c.ecc_double_bit});
    if (!rules.poeg_trips.matches(c.poeg_trips))
        return try std.fmt.allocPrint(arena, "hardware_truth: poeg_trips={d} failed rule", .{c.poeg_trips});
    if (!rules.wdt_underflows.matches(c.wdt_underflows))
        return try std.fmt.allocPrint(arena, "hardware_truth: wdt_underflows={d} failed rule", .{c.wdt_underflows});
    if (!rules.iwdt_underflows.matches(c.iwdt_underflows))
        return try std.fmt.allocPrint(arena, "hardware_truth: iwdt_underflows={d} failed rule", .{c.iwdt_underflows});
    if (!rules.mipi_phy_errors.matches(c.mipi_phy_errors))
        return try std.fmt.allocPrint(arena, "hardware_truth: mipi_phy_errors={d} failed rule", .{c.mipi_phy_errors});
    if (!rules.allow_bkpt and c.bkpt_hits > 0)
        return try std.fmt.allocPrint(arena, "hardware_truth: unexpected BKPT halt ({d} hit(s))", .{c.bkpt_hits});
    if (!rules.allow_unmapped_access and c.unmapped_accesses > 0)
        return try std.fmt.allocPrint(arena, "hardware_truth: unexpected unmapped access ({d})", .{c.unmapped_accesses});

    if (budgets.max_msp_used_bytes) |max_msp| {
        if (snap.metrics.msp_used_bytes) |used| {
            if (used > max_msp)
                return try std.fmt.allocPrint(arena, "budget: msp_used_bytes={d} exceeded max_msp_used_bytes={d}", .{ used, max_msp });
        }
    }
    if (budgets.max_irq_latency_cycles) |max_irq| {
        if (snap.metrics.irq_latency_max_cycles) |obs| {
            if (obs > max_irq)
                return try std.fmt.allocPrint(arena, "budget: irq_latency_cycles={d} exceeded max={d}", .{ obs, max_irq });
        }
    }
    return null;
}

pub fn formatJson(alloc: std.mem.Allocator, snap: HardwareTruthSnapshot) ![]u8 {
    var aw: std.Io.Writer.Allocating = .init(alloc);
    errdefer aw.deinit();
    const w = &aw.writer;

    try w.print(
        "{{\n  \"crash\": {{\"pc\":\"0x{x:0>8}\",\"lr\":\"0x{x:0>8}\",\"sp\":\"0x{x:0>8}\",\"cfsr\":\"0x{x:0>8}\",\"hfsr\":\"0x{x:0>8}\",\"mmfar\":\"0x{x:0>8}\",\"bfar\":\"0x{x:0>8}\",\"sfsr\":\"0x{x:0>8}\",\"stop_reason\":",
        .{
            snap.crash.pc,
            snap.crash.lr,
            snap.crash.sp,
            snap.crash.cfsr,
            snap.crash.hfsr,
            snap.crash.mmfar,
            snap.crash.bfar,
            snap.crash.sfsr,
        },
    );
    try reports.writeJsonString(w, snap.crash.stop_reason);
    try w.print(
        "}},\n  \"counters\": {{\"mpu_violations\":{d},\"sau_secure_faults\":{d},\"bus_faults\":{d},\"ecc_single_bit\":{d},\"ecc_double_bit\":{d},\"poeg_trips\":{d},\"wdt_underflows\":{d},\"iwdt_underflows\":{d},\"mipi_phy_errors\":{d},\"bkpt_hits\":{d},\"unmapped_accesses\":{d}}},\n  \"device_metrics\": {{\"msp_used_bytes\":",
        .{
            snap.counters.mpu_violations,
            snap.counters.sau_secure_faults,
            snap.counters.bus_faults,
            snap.counters.ecc_single_bit,
            snap.counters.ecc_double_bit,
            snap.counters.poeg_trips,
            snap.counters.wdt_underflows,
            snap.counters.iwdt_underflows,
            snap.counters.mipi_phy_errors,
            snap.counters.bkpt_hits,
            snap.counters.unmapped_accesses,
        },
    );
    if (snap.metrics.msp_used_bytes) |v| try w.print("{d}", .{v}) else try w.writeAll("null");
    try w.writeAll(",\"irq_latency_max_cycles\":");
    if (snap.metrics.irq_latency_max_cycles) |v| try w.print("{d}", .{v}) else try w.writeAll("null");
    try w.print(",\"dma_transfers\":{d},\"npu_inferences\":{d},\"retired_instructions\":{d},\"virtual_ns\":{d},\"rtos_active\":{}}},\n  \"backtrace\": [", .{
        snap.metrics.dma_transfers,
        snap.metrics.npu_inferences,
        snap.metrics.retired_instructions,
        snap.metrics.virtual_ns,
        snap.rtos_active,
    });
    for (snap.backtrace, 0..) |f, i| {
        if (i > 0) try w.writeByte(',');
        try w.print("{{\"pc\":\"0x{x:0>8}\",\"exact\":{},\"symbol\":", .{ f.pc, f.exact });
        try reports.writeJsonString(w, f.symbol);
        try w.print(",\"offset\":{d}}}", .{f.offset});
    }
    try w.writeAll("]\n}\n");
    return aw.toOwnedSlice();
}
