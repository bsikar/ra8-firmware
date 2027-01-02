//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed RA8 TrustZone Security Attribution Register (SAR) and ARMv8-M
//! `NVIC_ITNS0..3` configuration driver (`RA8FW-2682`).
//!
//! Programs:
//! - `R_PSCU`: `PSARB..PSARE`, `MSSAR`
//! - `R_CPSCU`: `ICUSARA..ICUSARL`, `DTCSAR`, `DMACSAR`, `DMACCHSAR`,
//!   `SRAMSAR`, `STBRAMSAR`, `SRAMESAR`, `SRAMSABAR0..3`, `CACHESAR`,
//!   `TCMSAR`, `TCMSABARC`, `TCMSABARS`, `BUSSARA..BUSSARC`,
//!   `MMPUSARA..MMPUSARB`, `CPUSAR`, `IPCSAR`
//! - `R_SYSTEM`: `CGFSAR`, `RSTSAR`, `LPMSAR`, `LVDSAR`, `BBFSAR`,
//!   `PGCSAR`, `DPFSAR`, `RSCSAR`, `DPFSAR1`
//! - `R_PMISC`: `PMSAR[0..14]` (16-bit per port)
//! - `R_ELC`: `ELCSARA..ELCSARC`
//! - ARMv8-M SCS: `NVIC_ITNS0..3` (`0xE000_E380..0xE000_E38C`)
//!
//! All `PSCU`, `CPSCU`, `SYSC.*SAR`, `PMISC.PMSAR`, and `ELC.ELCSAR*` writes
//! are automatically bracketed with `R_SYSTEM.PRCR.PRC4` unlock/lock when
//! `Config.manage_prcr` is `true`.

const std = @import("std");
const regs = @import("ra8_regs");
const pscu = regs.pscu;
const cpscu = regs.cpscu;
const mmio_bus = @import("mmio_bus.zig");

pub const PsarBank = pscu.PsarBank;
pub const DefaultHw = mmio_bus.AbsMmio;

pub const Error = error{
    InvalidPort,
    InvalidIrq,
};

pub const max_irq_count: u16 = @as(u16, cpscu.nvic_itns_word_count) * 32;

pub const PsarConfig = struct {
    psarb: ?u32 = null,
    psarc: ?u32 = null,
    psard: ?u32 = null,
    psare: ?u32 = null,
    mssar: ?u32 = null,
};

pub const IcuSarConfig = struct {
    a: ?u32 = null,
    b: ?u32 = null,
    c: ?u32 = null,
    d: ?u32 = null,
    e: ?u32 = null,
    f: ?u32 = null,
    g: ?u32 = null,
    h: ?u32 = null,
    i: ?u32 = null,
    j: ?u32 = null,
    k: ?u32 = null,
    l: ?u32 = null,
};

pub const SyscSarConfig = struct {
    cgfsar: ?u32 = null,
    rstsar: ?u32 = null,
    lpmsar: ?u32 = null,
    lvdsar: ?u32 = null,
    bbfsar: ?u32 = null,
    pgcsar: ?u32 = null,
    dpfsar: ?u32 = null,
    rscsar: ?u32 = null,
    dpfsar1: ?u32 = null,
};

pub const BusSarConfig = struct {
    bussara: ?u32 = null,
    bussarb: ?u32 = null,
    bussarc: ?u32 = null,
    mmpusara: ?u32 = null,
    mmpusarb: ?u32 = null,
    cpusar: ?u32 = null,
};

pub const MemSarConfig = struct {
    sramsar: ?u32 = null,
    stbramsar: ?u32 = null,
    sramesar: ?u32 = null,
    sramsabar: [4]?u32 = @splat(null),
    cachesar: ?u32 = null,
    tcmsar: ?u32 = null,
    tcmsabarc: ?u32 = null,
    tcmsabars: ?u32 = null,
};

pub const DmaElcSarConfig = struct {
    dtcsar: ?u32 = null,
    dmacsar: ?u32 = null,
    dmacchsar: ?u32 = null,
    elcsara: ?u32 = null,
    elcsarb: ?u32 = null,
    elcsarc: ?u32 = null,
    ipcsar: ?u32 = null,
};

pub const PmsarEntry = struct {
    port: u8,
    mask: u16,
};

pub const NvicItnsConfig = struct {
    words: [cpscu.nvic_itns_word_count]?u32 = @splat(null),

    /// Compute the `NVIC_ITNS` register word index (`0..3`) for an external IRQ.
    pub inline fn wordIndex(irq: u16) ?u8 {
        if (irq >= max_irq_count) return null;
        return @intCast(irq / 32);
    }

    /// Compute the single-bit mask inside `NVIC_ITNS[wordIndex(irq)]`.
    pub inline fn bitMask(irq: u16) ?u32 {
        if (irq >= max_irq_count) return null;
        return @as(u32, 1) << @intCast(irq % 32);
    }

    /// Mark an external IRQ as targeting Non-secure (`true`) or Secure (`false`)
    /// in this configuration table. Initializes the corresponding word to 0 if unset.
    pub fn setIrqNonSecure(self: *NvicItnsConfig, irq: u16, non_secure: bool) bool {
        const w = wordIndex(irq) orelse return false;
        const m = bitMask(irq) orelse return false;
        var cur = self.words[w] orelse 0;
        if (non_secure) {
            cur |= m;
        } else {
            cur &= ~m;
        }
        self.words[w] = cur;
        return true;
    }
};

pub const Config = struct {
    psar: PsarConfig = .{},
    icu: IcuSarConfig = .{},
    sysc: SyscSarConfig = .{},
    bus: BusSarConfig = .{},
    mem: MemSarConfig = .{},
    dma_elc: DmaElcSarConfig = .{},
    pmsar: []const PmsarEntry = &.{},
    nvic_itns: NvicItnsConfig = .{},
    manage_prcr: bool = true,
};

/// Deterministic Secure-by-default TrustZone SAR + `NVIC_ITNS0..3` boot baseline.
/// Explicitly initializes all primary attribution domains to Secure (`0`) before
/// Non-secure handoff so warm resets cannot inherit stale NS delegations.
pub const default_boot_config: Config = .{
    .psar = .{
        .psarb = 0,
        .psarc = 0,
        .psard = 0,
        .psare = 0,
        .mssar = 0,
    },
    .icu = .{
        .a = 0,
        .b = 0,
        .c = 0,
        .d = 0,
        .e = 0,
        .f = 0,
    },
    .sysc = .{
        .cgfsar = 0,
        .rstsar = 0,
        .lpmsar = 0,
        .bbfsar = 0,
    },
    .bus = .{
        .bussara = 0,
        .bussarb = 0,
        .bussarc = 0,
        .mmpusara = 0,
        .mmpusarb = 0,
    },
    .mem = .{
        .sramsar = 0,
        .tcmsar = 0,
    },
    .dma_elc = .{
        .dtcsar = 0,
        .dmacsar = 0,
        .elcsara = 0,
        .elcsarb = 0,
        .elcsarc = 0,
    },
    .nvic_itns = .{
        .words = .{ 0, 0, 0, 0 },
    },
    .manage_prcr = true,
};

inline fn writeOpt32(hw: anytype, addr: usize, val_opt: ?u32) void {
    if (val_opt) |v| hw.write32(addr, v);
}

inline fn unlockPrc4(hw: anytype) void {
    hw.write16(cpscu.sysc_prcr_s_addr, cpscu.prcr_unlock_sar);
}

inline fn lockPrcr(hw: anytype) void {
    hw.write16(cpscu.sysc_prcr_s_addr, cpscu.prcr_lock_all);
}

/// Validate all entries in `cfg` before writing any hardware register.
pub fn validate(cfg: *const Config) Error!void {
    for (cfg.pmsar) |entry| {
        if (entry.port >= cpscu.pmisc_pmsar_count) return error.InvalidPort;
    }
}

/// Apply all configured SAR registers and `NVIC_ITNS0..3` words in deterministic order.
pub fn apply(hw: anytype, cfg: *const Config) Error!void {
    try validate(cfg);

    if (cfg.manage_prcr) unlockPrc4(hw);
    {
        defer if (cfg.manage_prcr) lockPrcr(hw);

        // 1. R_PSCU: PSARB..PSARE, MSSAR
        writeOpt32(hw, pscu.psarb_addr, cfg.psar.psarb);
        writeOpt32(hw, pscu.psarc_addr, cfg.psar.psarc);
        writeOpt32(hw, pscu.psard_addr, cfg.psar.psard);
        writeOpt32(hw, pscu.psare_addr, cfg.psar.psare);
        writeOpt32(hw, pscu.mssar_addr, cfg.psar.mssar);

        // 2. R_CPSCU: Memory, Bus, Master MPU, CPU, DMA/DTC/IPC, ICU SARs
        writeOpt32(hw, cpscu.sramsar_addr, cfg.mem.sramsar);
        writeOpt32(hw, cpscu.stbramsar_addr, cfg.mem.stbramsar);
        writeOpt32(hw, cpscu.sramesar_addr, cfg.mem.sramesar);
        for (cfg.mem.sramsabar, 0..) |bar_opt, bank| {
            if (bar_opt) |bar| {
                if (cpscu.sramsabarAddr(@intCast(bank))) |addr| hw.write32(addr, bar);
            }
        }
        writeOpt32(hw, cpscu.cachesar_addr, cfg.mem.cachesar);
        writeOpt32(hw, cpscu.tcmsar_addr, cfg.mem.tcmsar);
        writeOpt32(hw, cpscu.tcmsabarc_addr, cfg.mem.tcmsabarc);
        writeOpt32(hw, cpscu.tcmsabars_addr, cfg.mem.tcmsabars);

        writeOpt32(hw, cpscu.bussara_addr, cfg.bus.bussara);
        writeOpt32(hw, cpscu.bussarb_addr, cfg.bus.bussarb);
        writeOpt32(hw, cpscu.bussarc_addr, cfg.bus.bussarc);
        writeOpt32(hw, cpscu.mmpusara_addr, cfg.bus.mmpusara);
        writeOpt32(hw, cpscu.mmpusarb_addr, cfg.bus.mmpusarb);
        writeOpt32(hw, cpscu.cpusar_addr, cfg.bus.cpusar);

        writeOpt32(hw, cpscu.dtcsar_addr, cfg.dma_elc.dtcsar);
        writeOpt32(hw, cpscu.dmacsar_addr, cfg.dma_elc.dmacsar);
        writeOpt32(hw, cpscu.dmacchsar_addr, cfg.dma_elc.dmacchsar);
        writeOpt32(hw, cpscu.ipcsar_addr, cfg.dma_elc.ipcsar);

        writeOpt32(hw, cpscu.icusara_addr, cfg.icu.a);
        writeOpt32(hw, cpscu.icusarb_addr, cfg.icu.b);
        writeOpt32(hw, cpscu.icusarc_addr, cfg.icu.c);
        writeOpt32(hw, cpscu.icusard_addr, cfg.icu.d);
        writeOpt32(hw, cpscu.icusare_addr, cfg.icu.e);
        writeOpt32(hw, cpscu.icusarf_addr, cfg.icu.f);
        writeOpt32(hw, cpscu.icusarg_addr, cfg.icu.g);
        writeOpt32(hw, cpscu.icusarh_addr, cfg.icu.h);
        writeOpt32(hw, cpscu.icusari_addr, cfg.icu.i);
        writeOpt32(hw, cpscu.icusarj_addr, cfg.icu.j);
        writeOpt32(hw, cpscu.icusark_addr, cfg.icu.k);
        writeOpt32(hw, cpscu.icusarl_addr, cfg.icu.l);

        // 3. R_SYSTEM SARs
        writeOpt32(hw, cpscu.sysc_cgfsar_addr, cfg.sysc.cgfsar);
        writeOpt32(hw, cpscu.sysc_rstsar_addr, cfg.sysc.rstsar);
        writeOpt32(hw, cpscu.sysc_lpmsar_addr, cfg.sysc.lpmsar);
        writeOpt32(hw, cpscu.sysc_lvdsar_addr, cfg.sysc.lvdsar);
        writeOpt32(hw, cpscu.sysc_bbfsar_addr, cfg.sysc.bbfsar);
        writeOpt32(hw, cpscu.sysc_pgcsar_addr, cfg.sysc.pgcsar);
        writeOpt32(hw, cpscu.sysc_dpfsar_addr, cfg.sysc.dpfsar);
        writeOpt32(hw, cpscu.sysc_rscsar_addr, cfg.sysc.rscsar);
        writeOpt32(hw, cpscu.sysc_dpfsar1_addr, cfg.sysc.dpfsar1);

        // 4. R_PMISC.PMSAR[0..14]
        for (cfg.pmsar) |entry| {
            const addr = cpscu.pmsarAddr(entry.port) orelse return error.InvalidPort;
            hw.write16(addr, entry.mask);
        }

        // 5. R_ELC.ELCSARA..ELCSARC
        writeOpt32(hw, cpscu.elc_elcsara_addr, cfg.dma_elc.elcsara);
        writeOpt32(hw, cpscu.elc_elcsarb_addr, cfg.dma_elc.elcsarb);
        writeOpt32(hw, cpscu.elc_elcsarc_addr, cfg.dma_elc.elcsarc);
    }

    // 6. ARMv8-M NVIC_ITNS0..3 (SCS, not PRCR-gated)
    writeNvicItns(hw, cfg.nvic_itns);
}

/// Apply `cfg` through a runtime `MmioBus` vtable.
pub fn applyBus(bus: mmio_bus.MmioBus, cfg: *const Config) Error!void {
    return apply(bus, cfg);
}

/// OR Non-secure delegation bits into `PSARB..PSARE` and return the resulting register value.
pub fn setPsarNs(hw: anytype, bank: PsarBank, ns_mask: u32, manage_prcr: bool) u32 {
    const addr = bank.addr();
    if (ns_mask == 0) return hw.read32(addr);
    if (manage_prcr) unlockPrc4(hw);
    defer if (manage_prcr) lockPrcr(hw);
    const updated = hw.read32(addr) | ns_mask;
    hw.write32(addr, updated);
    return hw.read32(addr);
}

/// Program `R_PMISC.PMSAR[port]` (1 = pin Non-secure, 0 = pin Secure).
pub fn setPmsar(hw: anytype, port: u8, ns_pin_mask: u16, manage_prcr: bool) Error!void {
    const addr = cpscu.pmsarAddr(port) orelse return error.InvalidPort;
    if (manage_prcr) unlockPrc4(hw);
    defer if (manage_prcr) lockPrcr(hw);
    hw.write16(addr, ns_pin_mask);
}

/// Program all configured `NVIC_ITNS0..3` words.
pub fn writeNvicItns(hw: anytype, itns: NvicItnsConfig) void {
    for (itns.words, 0..) |word_opt, i| {
        if (word_opt) |val| {
            if (cpscu.nvicItnsAddr(@intCast(i))) |addr| {
                hw.write32(addr, val);
            }
        }
    }
}

/// Route a single external IRQ (`0..127`) to Non-secure (`true`) or Secure (`false`) in `NVIC_ITNS0..3`.
pub fn setIrqTargetNs(hw: anytype, irq: u16, non_secure: bool) Error!void {
    const word = NvicItnsConfig.wordIndex(irq) orelse return error.InvalidIrq;
    const mask = NvicItnsConfig.bitMask(irq) orelse return error.InvalidIrq;
    const addr = cpscu.nvicItnsAddr(word) orelse return error.InvalidIrq;
    const cur = hw.read32(addr);
    hw.write32(addr, if (non_secure) (cur | mask) else (cur & ~mask));
}

/// Query whether a single external IRQ (`0..127`) targets Non-secure in `NVIC_ITNS0..3`.
pub fn getIrqTargetNs(hw: anytype, irq: u16) Error!bool {
    const word = NvicItnsConfig.wordIndex(irq) orelse return error.InvalidIrq;
    const mask = NvicItnsConfig.bitMask(irq) orelse return error.InvalidIrq;
    const addr = cpscu.nvicItnsAddr(word) orelse return error.InvalidIrq;
    return (hw.read32(addr) & mask) != 0;
}

test "tz_sar applies full PSCU, CPSCU, SYSC, PMSAR, ELC, and NVIC_ITNS table with PRCR bracketing" {
    var bank = mmio_bus.SparseBank(64){};
    const pmsar_entries = [_]PmsarEntry{
        .{ .port = 0, .mask = 0x00FF },
        .{ .port = 4, .mask = 0x0180 },
    };
    var itns: NvicItnsConfig = .{};
    try std.testing.expect(itns.setIrqNonSecure(0, true));
    try std.testing.expect(itns.setIrqNonSecure(31, true));
    try std.testing.expect(itns.setIrqNonSecure(35, true));
    try std.testing.expect(itns.setIrqNonSecure(95, true));
    try std.testing.expect(itns.setIrqNonSecure(97, true));
    try std.testing.expect(!itns.setIrqNonSecure(128, true));

    const cfg: Config = .{
        .psar = .{
            .psarb = pscu.psarb_usbfs_ns | pscu.psarb_usbhs_ns,
            .psarc = pscu.psarc_sdhi0_ns | pscu.psarc_sdhi1_ns,
            .psard = 0x0000_0001,
            .psare = 0x0000_0002,
            .mssar = pscu.mssar_all_ns,
        },
        .icu = .{
            .a = 0x0000_0001,
            .b = 0x0000_0001,
            .c = 0x0000_00FF,
            .d = 0x0000_0001,
            .g = 0x0000_000F,
            .l = 0x0000_0003,
        },
        .sysc = .{
            .cgfsar = 0x0000_0401,
            .rstsar = 0x0000_001F,
            .lpmsar = 0x0000_0001,
            .bbfsar = 0x0000_007F,
        },
        .bus = .{
            .bussara = 1,
            .bussarb = 1,
            .bussarc = 1,
            .mmpusara = 0xFFFF_FFFF,
            .mmpusarb = 0xFFFF_FFFF,
            .cpusar = 0,
        },
        .mem = .{
            .sramsar = cpscu.sramsar_sa2_mask,
            .sramsabar = .{ 0x0008_0000, 0x0010_0000, 0x0010_0000, 0x001A_0000 },
            .tcmsar = cpscu.tcmsar_tcmsa_mask,
        },
        .dma_elc = .{
            .dtcsar = cpscu.dtcsar_dtcstsa_mask,
            .dmacsar = cpscu.dmacsar_dmastsa_mask,
            .elcsara = 0x0000_00AA,
            .elcsarb = 0x0000_00BB,
            .elcsarc = 0x0000_00CC,
            .ipcsar = 0x0005_0000,
        },
        .pmsar = &pmsar_entries,
        .nvic_itns = itns,
        .manage_prcr = true,
    };

    try applyBus(bank.bus(), &cfg);

    // PRCR must be left locked after apply.
    try std.testing.expectEqual(@as(u32, cpscu.prcr_lock_all), bank.get(cpscu.sysc_prcr_s_addr));
    // PSCU words
    try std.testing.expectEqual(@as(u32, 0x0000_1800), bank.get(pscu.psarb_addr));
    try std.testing.expectEqual(@as(u32, 0x0000_1800), bank.get(pscu.psarc_addr));
    try std.testing.expectEqual(@as(u32, 0x0000_0001), bank.get(pscu.psard_addr));
    try std.testing.expectEqual(@as(u32, 0x0000_0002), bank.get(pscu.psare_addr));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), bank.get(pscu.mssar_addr));
    // CPSCU words
    try std.testing.expectEqual(@as(u32, cpscu.sramsar_sa2_mask), bank.get(cpscu.sramsar_addr));
    try std.testing.expectEqual(@as(u32, 0x0010_0000), bank.get(cpscu.sramsabarAddr(2).?));
    try std.testing.expectEqual(@as(u32, 1), bank.get(cpscu.tcmsar_addr));
    try std.testing.expectEqual(@as(u32, 1), bank.get(cpscu.dtcsar_addr));
    try std.testing.expectEqual(@as(u32, 1), bank.get(cpscu.dmacsar_addr));
    try std.testing.expectEqual(@as(u32, 0xFF), bank.get(cpscu.icusarc_addr));
    try std.testing.expectEqual(@as(u32, 0xF), bank.get(cpscu.icusarg_addr));
    try std.testing.expectEqual(@as(u32, 0x3), bank.get(cpscu.icusarl_addr));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), bank.get(cpscu.mmpusara_addr));
    try std.testing.expectEqual(@as(u32, 0x0005_0000), bank.get(cpscu.ipcsar_addr));
    // SYSC, PMSAR, ELC
    try std.testing.expectEqual(@as(u32, 0x0000_0401), bank.get(cpscu.sysc_cgfsar_addr));
    try std.testing.expectEqual(@as(u32, 0x0000_001F), bank.get(cpscu.sysc_rstsar_addr));
    try std.testing.expectEqual(@as(u32, 0x0000_0001), bank.get(cpscu.sysc_lpmsar_addr));
    try std.testing.expectEqual(@as(u32, 0x0000_007F), bank.get(cpscu.sysc_bbfsar_addr));
    try std.testing.expectEqual(@as(u32, 0x00FF), bank.get(cpscu.pmsarAddr(0).?));
    try std.testing.expectEqual(@as(u32, 0x0180), bank.get(cpscu.pmsarAddr(4).?));
    try std.testing.expectEqual(@as(u32, 0xAA), bank.get(cpscu.elc_elcsara_addr));
    try std.testing.expectEqual(@as(u32, 0xBB), bank.get(cpscu.elc_elcsarb_addr));
    try std.testing.expectEqual(@as(u32, 0xCC), bank.get(cpscu.elc_elcsarc_addr));
    // NVIC_ITNS0..3
    try std.testing.expectEqual(@as(u32, 0x8000_0001), bank.get(cpscu.nvicItnsAddr(0).?));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << 3), bank.get(cpscu.nvicItnsAddr(1).?));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << 31), bank.get(cpscu.nvicItnsAddr(2).?));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << 1), bank.get(cpscu.nvicItnsAddr(3).?));
}

test "tz_sar rejects out-of-range ports and IRQs without partial writes" {
    var bank = mmio_bus.SparseBank(16){};
    const bad_pmsar = [_]PmsarEntry{.{ .port = 15, .mask = 0xFFFF }};
    const bad_cfg: Config = .{
        .psar = .{ .psarb = 0x1800 },
        .pmsar = &bad_pmsar,
    };
    try std.testing.expectError(error.InvalidPort, apply(&bank, &bad_cfg));
    try std.testing.expectEqual(@as(usize, 0), bank.writes);

    try std.testing.expectError(error.InvalidPort, setPmsar(&bank, 15, 0xFFFF, true));
    try std.testing.expectError(error.InvalidIrq, setIrqTargetNs(&bank, 128, true));
    try std.testing.expectError(error.InvalidIrq, getIrqTargetNs(&bank, 128));
}

test "tz_sar single-IRQ NVIC_ITNS RMW and PSAR OR helpers work cleanly" {
    var bank = mmio_bus.SparseBank(16){};
    try setIrqTargetNs(&bank, 42, true);
    try std.testing.expect(try getIrqTargetNs(&bank, 42));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << 10), bank.get(cpscu.nvicItnsAddr(1).?));
    try setIrqTargetNs(&bank, 42, false);
    try std.testing.expect(!(try getIrqTargetNs(&bank, 42)));

    const seen1 = setPsarNs(&bank, .b, pscu.psarb_usbfs_ns, true);
    try std.testing.expectEqual(pscu.psarb_usbfs_ns, seen1);
    const seen2 = setPsarNs(&bank, .b, pscu.psarb_usbhs_ns, true);
    try std.testing.expectEqual(pscu.psarb_usbfs_ns | pscu.psarb_usbhs_ns, seen2);
    try std.testing.expectEqual(@as(u32, cpscu.prcr_lock_all), bank.get(cpscu.sysc_prcr_s_addr));
}
