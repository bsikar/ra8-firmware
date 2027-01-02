//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TrustZone SAU driver (Armv8-M SAU_CTRL/TYPE/RNR/RBAR/RLAR at
//! 0xE000EDD0, RA8FW-571); HAL exports live in sau.zig.
//! Arithmetic is 32-bit wrapping on purpose for validation and limit checks.

const builtin = @import("builtin");

pub const base_addr: usize = 0xE000EDD0;
pub const granule: u32 = 32;
pub const ctrl_enable: u32 = 1 << 0;
pub const ctrl_allns: u32 = 1 << 1;
pub const type_sregion_mask: u32 = 0xFF;
pub const rbar_base_mask: u32 = 0xFFFFFFE0;
pub const rlar_limit_mask: u32 = 0xFFFFFFE0;
const rlar_enable: u32 = 1 << 0;
const rlar_nsc: u32 = 1 << 1;
const attr_ns: u8 = 0;
const attr_nsc: u8 = 1;

/// True in a freestanding image, false in a host test binary.
pub const on_target = builtin.os.tag == .freestanding;

/// Mirrors `RSauRegs`.
pub const Regs = extern struct {
    ctrl: u32 = 0,
    type: u32 = 0,
    rnr: u32 = 0,
    rbar: u32 = 0,
    rlar: u32 = 0,
};

/// Mirrors `ra8_sau_region_t`. `attr` stays a raw byte so an out-of-range
/// value from C is rejected rather than being an illegal enum.
pub const Region = extern struct {
    base: usize = 0,
    size: u32 = 0,
    attr: u8 = 0,
};

/// Mirrors `ra8_sau_cfg_t`.
pub const Cfg = extern struct {
    regions: ?[*]const Region = null,
    region_count: u8 = 0,
    all_ns: bool = false,
};

pub const Error = error{ NullPtr, InvalidArg };

/// One region against the architectural granule and the 32-bit space.
pub fn regionValid(r: *const Region) bool {
    const mask = granule - 1;
    if (r.attr != attr_ns and r.attr != attr_nsc) return false;
    if (r.size < granule) return false;
    if ((r.size & mask) != 0) return false;
    const base: u32 = @truncate(r.base);
    if ((base & mask) != 0) return false;
    // A window that wraps would program a limit below its own base. The
    // headroom wraps to 0 for base 0 exactly as the C's does.
    if (r.size > (0xFFFFFFFF -% base) +% 1) return false;
    return true;
}

/// A whole descriptor, before any register is written.
pub fn cfgValid(cfg: ?*const Cfg, implemented: u8) Error!*const Cfg {
    const c = cfg orelse return error.NullPtr;
    if (c.regions == null and c.region_count != 0) return error.NullPtr;
    if (c.region_count > implemented) return error.InvalidArg;
    if (c.regions) |regions| {
        for (regions[0..c.region_count]) |*r| {
            if (!regionValid(r)) return error.InvalidArg;
        }
    }
    return c;
}

/// RLAR for an already-validated region.
fn rlarFor(r: *const Region) u32 {
    const base: u32 = @truncate(r.base);
    const limit = base +% r.size -% granule;
    var rlar = (limit & rlar_limit_mask) | rlar_enable;
    if (r.attr == attr_nsc) rlar |= rlar_nsc;
    return rlar;
}

pub fn dsb() void {
    if (on_target) asm volatile ("dsb 0xF" ::: .{ .memory = true });
}

pub fn isb() void {
    if (on_target) asm volatile ("isb 0xF" ::: .{ .memory = true });
}

pub const Block = struct {
    base: usize = base_addr,

    pub fn regs(b: Block) *volatile Regs {
        return @ptrFromInt(b.base);
    }

    pub fn sregionCount(b: Block) u8 {
        return @truncate(b.regs().type & type_sregion_mask);
    }

    pub fn writeRegion(b: Block, index: u8, r: *const Region) void {
        const base: u32 = @truncate(r.base);
        const p = b.regs();
        p.rnr = index;
        p.rbar = base & rbar_base_mask;
        p.rlar = rlarFor(r);
    }

    pub fn clearRegion(b: Block, index: u8) void {
        const p = b.regs();
        p.rnr = index;
        p.rlar = 0;
        p.rbar = 0;
    }

    /// Program a validated descriptor, clear the rest, then enable.
    pub fn install(b: Block, cfg: *const Cfg) void {
        const implemented = b.sregionCount();
        dsb();
        b.regs().ctrl = 0;
        dsb();
        isb();
        const count = @min(cfg.region_count, implemented);
        var i: u8 = 0;
        if (cfg.regions) |regions| {
            while (i < count) : (i += 1) b.writeRegion(i, &regions[i]);
        }
        while (i < implemented) : (i += 1) b.clearRegion(i);
        const ctrl = if (cfg.all_ns) ctrl_enable | ctrl_allns else ctrl_enable;
        dsb();
        b.regs().ctrl = ctrl;
        dsb();
        isb();
    }

    pub fn setEnabled(b: Block, on: bool) void {
        dsb();
        const p = b.regs();
        p.ctrl = if (on) p.ctrl | ctrl_enable else p.ctrl & ~ctrl_enable;
        dsb();
        isb();
    }

    pub fn isEnabled(b: Block) bool {
        return (b.regs().ctrl & ctrl_enable) != 0;
    }
};

/// The canonical EK-RA8D2 boot partition matching tz.TzBoundary.ekRa8d2Canonical():
/// NS MRAM (bit-28 NS alias), NS SRAM (bit-28 NS alias), NS SDRAM, NSC alias,
/// and NS peripheral MMIO window (RA8FW-2194).
pub const boot_region_count: u8 = 5;
pub const boot_regions = [boot_region_count]Region{
    .{ .base = 0x12080000, .size = 0x00080000, .attr = attr_ns },
    .{ .base = 0x32100000, .size = 0x00100000, .attr = attr_ns },
    .{ .base = 0x6A000000, .size = 0x02000000, .attr = attr_ns },
    .{ .base = 0x10000000, .size = 0x00100000, .attr = attr_nsc },
    .{ .base = 0x50000000, .size = 0x10000000, .attr = attr_ns },
};
pub const boot_cfg = Cfg{
    .regions = &boot_regions,
    .region_count = boot_region_count,
    .all_ns = false,
};

const std = @import("std");
const sau = @This();

/// Host RAM standing in for the SAU register block.
const Fake = struct {
    regs: sau.Regs = .{ .ctrl = 0, .type = 0, .rnr = 0, .rbar = 0, .rlar = 0 },

    fn block(f: *Fake) sau.Block {
        return .{ .base = @intFromPtr(&f.regs) };
    }
};

fn region(base: usize, size: u32, attr: u8) sau.Region {
    return .{ .base = base, .size = size, .attr = attr };
}

test "region validation follows the granule, the attribute and the 32-bit space" {
    try std.testing.expect(sau.regionValid(&region(0x22100000, 0x100000, sau.attr_ns)));
    try std.testing.expect(sau.regionValid(&region(0x10000000, 32, sau.attr_nsc)));
    try std.testing.expect(!sau.regionValid(&region(0x22100000, 0x100000, 2)));
    try std.testing.expect(!sau.regionValid(&region(0x22100000, 16, sau.attr_ns)));
    try std.testing.expect(!sau.regionValid(&region(0x22100000, 48, sau.attr_ns)));
    try std.testing.expect(!sau.regionValid(&region(0x22100010, 64, sau.attr_ns)));
    try std.testing.expect(!sau.regionValid(&region(0xFFFFFFE0, 64, sau.attr_ns)));
    try std.testing.expect(sau.regionValid(&region(0xFFFFFFE0, 32, sau.attr_ns)));
    // The C's headroom wraps to 0 at base 0, so base 0 is always refused.
    try std.testing.expect(!sau.regionValid(&region(0, 32, sau.attr_ns)));
}

test "descriptor validation reports null and out-of-range the way the C did" {
    try std.testing.expectError(error.NullPtr, sau.cfgValid(null, 8));
    const no_regions = sau.Cfg{ .regions = null, .region_count = 1, .all_ns = false };
    try std.testing.expectError(error.NullPtr, sau.cfgValid(&no_regions, 8));
    try std.testing.expectError(error.InvalidArg, sau.cfgValid(&sau.boot_cfg, 3));
    const bad = [_]sau.Region{region(0x22100000, 16, sau.attr_ns)};
    const bad_cfg = sau.Cfg{ .regions = &bad, .region_count = 1, .all_ns = false };
    try std.testing.expectError(error.InvalidArg, sau.cfgValid(&bad_cfg, 8));
    const empty = sau.Cfg{ .regions = null, .region_count = 0, .all_ns = true };
    _ = try sau.cfgValid(&empty, 0);
    _ = try sau.cfgValid(&sau.boot_cfg, 8);
}

test "a region programs RBAR and an inclusive RLAR with the NSC bit" {
    var f = Fake{};
    const nsc = region(0x10000000, 0x100000, sau.attr_nsc);
    f.block().writeRegion(3, &nsc);
    try std.testing.expectEqual(@as(u32, 3), f.regs.rnr);
    try std.testing.expectEqual(@as(u32, 0x10000000), f.regs.rbar);
    try std.testing.expectEqual(@as(u32, 0x100FFFE0 | sau.rlar_enable | sau.rlar_nsc), f.regs.rlar);
    const ns = region(0x6A000000, 0x02000000, sau.attr_ns);
    try std.testing.expectEqual(@as(u32, 0x6BFFFFE0 | sau.rlar_enable), sau.rlarFor(&ns));
}

test "install clears unused regions and enables with ALLNS on request" {
    var f = Fake{};
    f.regs.type = 2;
    f.regs.rlar = 0xDEAD;
    const one = [_]sau.Region{region(0x22100000, 0x100000, sau.attr_ns)};
    const cfg = sau.Cfg{ .regions = &one, .region_count = 1, .all_ns = true };
    f.block().install(&cfg);
    try std.testing.expectEqual(@as(u32, 1), f.regs.rnr);
    try std.testing.expectEqual(@as(u32, 0), f.regs.rlar);
    try std.testing.expectEqual(@as(u32, 0), f.regs.rbar);
    try std.testing.expectEqual(sau.ctrl_enable | sau.ctrl_allns, f.regs.ctrl);
    try std.testing.expectEqual(@as(u8, 2), f.block().sregionCount());
}

test "enable and disable touch only CTRL.ENABLE; the boot map is the canonical five" {
    var f = Fake{};
    f.regs.ctrl = sau.ctrl_allns;
    f.block().setEnabled(true);
    try std.testing.expect(f.block().isEnabled());
    try std.testing.expectEqual(sau.ctrl_allns | sau.ctrl_enable, f.regs.ctrl);
    f.block().setEnabled(false);
    try std.testing.expect(!f.block().isEnabled());
    try std.testing.expectEqual(sau.ctrl_allns, f.regs.ctrl);
    try std.testing.expectEqual(@as(u8, 5), sau.boot_cfg.region_count);
    try std.testing.expectEqual(@as(usize, 0x12080000), sau.boot_regions[0].base);
    try std.testing.expectEqual(@as(u32, 0x00080000), sau.boot_regions[0].size);
    try std.testing.expectEqual(@as(usize, 0x32100000), sau.boot_regions[1].base);
    try std.testing.expectEqual(@as(u32, 0x00100000), sau.boot_regions[1].size);
    try std.testing.expectEqual(@as(usize, 0x6A000000), sau.boot_regions[2].base);
    try std.testing.expectEqual(@as(usize, 0x10000000), sau.boot_regions[3].base);
    try std.testing.expectEqual(sau.attr_nsc, sau.boot_regions[3].attr);
    try std.testing.expectEqual(@as(usize, 0x50000000), sau.boot_regions[4].base);
    try std.testing.expectEqual(@as(u32, 0x10000000), sau.boot_regions[4].size);
    try std.testing.expectEqual(sau.attr_ns, sau.boot_regions[4].attr);
}

test "install handles null regions and clamps region_count to implemented count" {
    var f = Fake{};
    f.regs.type = 2;
    const null_cfg = sau.Cfg{ .regions = null, .region_count = 2, .all_ns = false };
    f.block().install(&null_cfg);
    try std.testing.expectEqual(@as(u32, 1), f.regs.rnr);
    try std.testing.expectEqual(@as(u32, 0), f.regs.rlar);
    try std.testing.expectEqual(sau.ctrl_enable, f.regs.ctrl);

    const many = [_]sau.Region{
        region(0x22100000, 0x10000, sau.attr_ns),
        region(0x22110000, 0x10000, sau.attr_ns),
        region(0x22120000, 0x10000, sau.attr_ns),
    };
    const over_cfg = sau.Cfg{ .regions = &many, .region_count = 3, .all_ns = false };
    f.block().install(&over_cfg);
    try std.testing.expectEqual(@as(u32, 1), f.regs.rnr);
    try std.testing.expectEqual(@as(u32, 0x22110000), f.regs.rbar);
}
