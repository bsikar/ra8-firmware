//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA per-queue descriptor and ring helpers (RA8FW-749), ported from
//! ra8_eth_gwca_queue. Register access and logging go through an `ops`
//! value so host tests run on in-memory registers. HUM chapter 34.
//! reloadQueue (RA8FW-764) finished the port and the C file is gone.

/// Non-cacheable shared SRAM window configured in the boot MPU Region 4
/// (0x2210_0000..0x2219_FFFF, AttrIdx 1). GWCA descriptor rings placed here
/// avoid 32B cache-line false sharing across 8B/16B descriptors (RA8FW-2197).
pub const nc_sram_base: usize = 0x2210_0000;
pub const nc_sram_end: usize = 0x221A_0000;

pub fn isNonCacheableSpan(addr: usize, len: usize) bool {
    if (len == 0) return false;
    const end = @addWithOverflow(addr, len);
    if (end[1] != 0) return false;
    return addr >= nc_sram_base and end[0] <= nc_sram_end;
}

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const no_data: u16 = 0x10A;
pub const null_ptr: u16 = 0x504;
pub const hw_timeout: u16 = 0x203;

/// `Ra8GwdccDt` values.
const dt_linkfix: u8 = 0;
pub const dt_fempty: u8 = 4;
pub const dt_fsingle: u8 = 8;
pub const dt_link: u8 = 14;

/// GWDCC fields.
const gwdcc_ede: u32 = 1 << 8;
const gwdcc_sl: u32 = 1 << 10;
const gwdcc_dqt: u32 = 1 << 11;
pub const gwdcc_dcp_shift: u5 = 16;
pub const gwdcc_dcp_mask: u32 = 0x7 << 16;
/// GWDCC.BALR bit (big-endian/little-endian).
pub const gwdcc_balr: u32 = 1 << 24;
/// GWDCC.BALR acknowledgment poll budget.
const balr_spin: u32 = 2_000_000;

pub const max_queues: u32 = 32;
pub const max_tx_queues: u32 = 64;
const dcp_max: u8 = 7;
const ring_min_depth: u32 = 2;
const ring_max_bytes: u32 = 2048;

/// Mirror of `Ra8GwcaBasicDescriptor`. The C struct packs volatile u8
/// bitfields: b1 = ds_h[3:0] | info0[7:4], b2 = err[2:0] | die[3] | dt[7:4].
/// Byte read-modify-writes keep the access width GCC uses for the bitfields.
pub const Desc = extern struct {
    ds_l: u8 = 0,
    b1: u8 = 0,
    b2: u8 = 0,
    ptr_h: u8 = 0,
    ptr_l: u32 = 0,
};

comptime {
    if (@sizeOf(Desc) != 8) @compileError("GWCA basic descriptor must be 8 bytes");
    if (@offsetOf(Desc, "ptr_h") != 3 or @offsetOf(Desc, "ptr_l") != 4) @compileError("Desc layout");
}

/// Mirror of `ra8_eth_gwca_queue_cfg_t`.
pub const QueueCfg = extern struct {
    priority: u8 = 0,
    is_tx: bool = false,
    stop_on_last: bool = false,
    extended: bool = false,
    chain_head: ?*anyopaque = null,
};

/// Mirror of `Ra8GwcaExtDescriptor`: the basic 8 bytes, then INFO1.
pub const ExtDesc = extern struct {
    base: Desc = .{},
    info1_lo: u32 = 0,
    info1_hi: u32 = 0,
};

comptime {
    if (@sizeOf(ExtDesc) != 16 or @offsetOf(ExtDesc, "info1_lo") != 8 or @offsetOf(ExtDesc, "info1_hi") != 12) @compileError("ExtDesc layout");
}

pub fn getDt(d: *const volatile Desc) u8 {
    return d.b2 >> 4;
}

pub fn setDt(d: *volatile Desc, dt: u8) void {
    d.b2 = (d.b2 & 0x0F) | (dt << 4);
}

fn setDsH(d: *volatile Desc, v: u32) void {
    d.b1 = (d.b1 & 0xF0) | @as(u8, @truncate(v & 0xF));
}

pub fn setDs(d: *volatile Desc, len: u32) void {
    d.ds_l = @truncate(len & 0xFF);
    setDsH(d, len >> 8);
}

/// DS: ds_l | ds_h[3:0] << 8 (12-bit frame length).
pub fn getDs(d: *const volatile Desc) u32 {
    return @as(u32, d.ds_l) | (@as(u32, d.b1 & 0x0F) << 8);
}

fn composeGwdcc(cfg: *const QueueCfg) u32 {
    var value: u32 = 0;
    if (cfg.is_tx) value |= gwdcc_dqt;
    if (cfg.stop_on_last) value |= gwdcc_sl;
    if (cfg.extended) value |= gwdcc_ede;
    value |= (@as(u32, cfg.priority) << gwdcc_dcp_shift) & gwdcc_dcp_mask;
    return value;
}

fn writePtr(d: *volatile Desc, addr: usize) void {
    d.ptr_h = @truncate(@as(u64, addr) >> 32);
    d.ptr_l = @truncate(addr);
}

pub fn setLinkfixEntry(entry: *volatile Desc, head: usize) void {
    setDt(entry, dt_linkfix);
    writePtr(entry, head);
}

pub fn decodePtr(d: *const volatile Desc) ?[*]u8 {
    const addr: u64 = (@as(u64, d.ptr_h) << 32) | d.ptr_l;
    if (addr == 0) return null;
    return @ptrFromInt(@as(usize, @truncate(addr)));
}

pub fn configureQueue(ops: anytype, table: ?[*]volatile Desc, q: u32, cfg: ?*const QueueCfg) u16 {
    const t = table orelse return ops.nullPtr("configure_queue: table null");
    const c = cfg orelse return ops.nullPtr("configure_queue: cfg null");
    const head = c.chain_head orelse return ops.nullPtr("configure_queue: chain_head null");
    if (c.priority > dcp_max) return invalid_arg;
    const gwdcc = ops.gwdcc(q) orelse return invalid_arg;
    gwdcc.* = composeGwdcc(c);
    setLinkfixEntry(&t[q], @intFromPtr(head));
    return ok;
}

pub fn initRing(ops: anytype, chain: ?[*]volatile Desc, depth: u32, slot_bytes: u32) u16 {
    const ch = chain orelse return ops.nullPtr("init_ring: chain null");
    if (depth < ring_min_depth or slot_bytes > ring_max_bytes) return invalid_arg;
    var i: u32 = 0;
    while (i < depth - 1) : (i += 1) {
        ch[i] = .{};
        setDt(&ch[i], dt_fempty);
        setDs(&ch[i], slot_bytes);
    }
    setLinkfixEntry(&ch[depth - 1], @intFromPtr(&ch[0]));
    setDt(&ch[depth - 1], dt_link);
    return ok;
}

pub fn setDescriptorBuffer(ops: anytype, desc: ?*volatile Desc, buffer: ?*anyopaque) u16 {
    const d = desc orelse return ops.nullPtr("set_descriptor_buffer: desc null");
    writePtr(d, @intFromPtr(buffer));
    return ok;
}

pub fn attachBuffers(ops: anytype, chain: ?[*]volatile Desc, depth: u32, slot_bytes: u32, pool: ?[*]u8) u16 {
    const ch = chain orelse return ops.nullPtr("attach_buffers: chain null");
    const p = pool orelse return ops.nullPtr("attach_buffers: pool null");
    if (depth < 2 or slot_bytes == 0) return invalid_arg;
    var i: u32 = 0;
    while (i < depth - 1) : (i += 1) {
        const offset = @as(usize, i) * @as(usize, slot_bytes);
        writePtr(&ch[i], @intFromPtr(p + offset));
    }
    return ok;
}

pub fn kickTx(ops: anytype, q: u32) u16 {
    if (q >= max_tx_queues) return invalid_arg;
    const reg = ops.gwtrc(if (q < 32) 0 else 1);
    reg.* = reg.* | (@as(u32, 1) << @as(u5, @truncate(q % 32)));
    return ok;
}

pub fn findSlot(ops: anytype, chain: ?[*]const volatile Desc, depth: u32, match_dt: u8, start: u32, out: ?*u32) u16 {
    const ch = chain orelse return ops.nullPtr("find_slot: chain null");
    const o = out orelse return ops.nullPtr("find_slot: out_index null");
    if (depth < 2) return invalid_arg;
    const count = depth - 1;
    if (start >= count) return invalid_arg;
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const slot = (start + i) % count;
        if (getDt(&ch[slot]) == match_dt) {
            o.* = slot;
            return ok;
        }
    }
    return no_data;
}

pub fn txFrame(ops: anytype, chain: ?[*]volatile Desc, depth: u32, tail: ?*u32, frame: ?[*]const u8, len: u32, slot_bytes: u32) u16 {
    const ch = chain orelse return ops.nullPtr("tx_frame: chain null");
    const t = tail orelse return ops.nullPtr("tx_frame: tail_idx null");
    const f = frame orelse return ops.nullPtr("tx_frame: frame null");
    if (len == 0 or len > slot_bytes) return invalid_arg;
    // The C driver reached find_slot's depth check after `tail % (depth - 1)`;
    // depth < 2 gives the same invalid_arg without the division.
    if (depth < 2) return invalid_arg;
    var slot: u32 = 0;
    const err = findSlot(ops, ch, depth, dt_fempty, t.* % (depth - 1), &slot);
    if (err != ok) return err;
    const buf = decodePtr(&ch[slot]) orelse return invalid_arg;
    @memcpy(buf[0..len], f[0..len]);
    const OpsT = switch (@typeInfo(@TypeOf(ops))) {
        .pointer => |p| p.child,
        else => @TypeOf(ops),
    };
    // Flush TX payload buffer from D-cache and order writes before publishing
    // DT = FSINGLE so GWCA DMA never reads stale RAM (RA8FW-2197).
    if (@hasDecl(OpsT, "dcacheClean")) {
        if (!isNonCacheableSpan(@intFromPtr(buf), len)) {
            const cln_err = ops.dcacheClean(buf, len);
            if (cln_err != ok) return cln_err;
        }
    }
    if (@hasDecl(OpsT, "dsb")) ops.dsb();
    setDs(&ch[slot], len);
    setDt(&ch[slot], dt_fsingle);
    if (@hasDecl(OpsT, "dcacheClean")) {
        const desc_ptr: *const anyopaque = @ptrCast(@volatileCast(&ch[slot]));
        if (!isNonCacheableSpan(@intFromPtr(desc_ptr), @sizeOf(Desc))) {
            const desc_err = ops.dcacheClean(desc_ptr, @sizeOf(Desc));
            if (desc_err != ok) return desc_err;
        }
    }
    if (@hasDecl(OpsT, "dsb")) ops.dsb();
    t.* = (slot + 1) % (depth - 1);
    return ok;
}

/// HUM Ch 34.3.7.8 "GWDCCi" p 1811: BALR asks the GWCA to reset the AXI
/// address RAM current_address of queue `q` to its chain base, and
/// self-clears once that is done. `ops.balrClear(reg, iter)` reports the
/// poll result so the host fake-MMIO seam can inject a timeout.
pub fn reloadQueue(ops: anytype, q: u32) u16 {
    const gwdcc = ops.gwdcc(q) orelse return invalid_arg;
    gwdcc.* = gwdcc.* | gwdcc_balr;
    var i: u32 = 0;
    while (i < balr_spin) : (i += 1) {
        if (ops.balrClear(gwdcc, i)) return ok;
    }
    ops.logError("reload_queue: GWDCC BALR never cleared");
    return hw_timeout;
}

const std = @import("std");
const test_sut = @This();

const Fake = struct {
    gwdcc_regs: [test_sut.max_queues]u32 = @splat(0),
    gwtrc_regs: [2]u32 = .{ 0, 0 },
    nulls: u8 = 0,
    errors: u8 = 0,
    polls: u32 = 0,
    clear_at: ?u32 = null,

    pub fn gwdcc(f: *Fake, queue: u32) ?*volatile u32 {
        if (queue >= test_sut.max_queues) return null;
        return &f.gwdcc_regs[queue];
    }
    pub fn gwtrc(f: *Fake, idx: u1) *volatile u32 {
        return &f.gwtrc_regs[idx];
    }
    pub fn nullPtr(f: *Fake, _: [:0]const u8) u16 {
        f.nulls += 1;
        return test_sut.null_ptr;
    }
    pub fn balrClear(f: *Fake, reg: *volatile u32, iter: u32) bool {
        f.polls += 1;
        if (f.clear_at == iter) reg.* = reg.* & ~test_sut.gwdcc_balr;
        return (reg.* & test_sut.gwdcc_balr) == 0;
    }
    pub fn logError(f: *Fake, _: [:0]const u8) void {
        f.errors += 1;
    }
};

// The descriptor holds a 40-bit pointer (PTR[39:32] + PTR[31:0]), so the
// buffers and chains these tests point descriptors at live in static storage,
// which sits below 2^40 on the host, unlike the stack.
var mod_chain: [4]test_sut.Desc = undefined;
var mod_table: [4]test_sut.Desc = undefined;
var mod_pool: [600]u8 = undefined;

fn ptrOf(d: *const test_sut.Desc) usize {
    return (@as(usize, d.ptr_h) << 32) | d.ptr_l;
}

test "descriptor bitfield bytes match the C layout" {
    var d = test_sut.Desc{ .b1 = 0xA0, .b2 = 0x0F };
    test_sut.setDt(&d, test_sut.dt_fsingle);
    try std.testing.expectEqual(@as(u8, 0x8F), d.b2);
    try std.testing.expectEqual(test_sut.dt_fsingle, test_sut.getDt(&d));
    try std.testing.expectEqual(@as(u8, 0xA0), d.b1);
}

test "composeGwdcc packs DQT SL EDE and DCP" {
    const cfg = test_sut.QueueCfg{ .priority = 5, .is_tx = true, .stop_on_last = true, .extended = true };
    try std.testing.expectEqual(test_sut.gwdcc_dqt | test_sut.gwdcc_sl | test_sut.gwdcc_ede | (5 << 16), test_sut.composeGwdcc(&cfg));
    try std.testing.expectEqual(@as(u32, 0), test_sut.composeGwdcc(&test_sut.QueueCfg{}));
}

test "configureQueue writes GWDCC and the LINKFIX entry" {
    var f = Fake{};
    const table = &mod_table;
    table.* = @splat(.{ .b2 = 0xF3 });
    const chain = &mod_chain;
    const cfg = test_sut.QueueCfg{ .priority = 3, .is_tx = true, .chain_head = &chain[0] };
    try std.testing.expectEqual(test_sut.ok, test_sut.configureQueue(&f, table, 2, &cfg));
    try std.testing.expectEqual(test_sut.gwdcc_dqt | (3 << 16), f.gwdcc_regs[2]);
    try std.testing.expectEqual(test_sut.dt_linkfix, test_sut.getDt(&table[2]));
    try std.testing.expectEqual(@as(u8, 0x03), table[2].b2);
    try std.testing.expectEqual(@intFromPtr(&chain[0]), ptrOf(&table[2]));
}

test "configureQueue rejects nulls, priority and queue range" {
    var f = Fake{};
    var table: [1]test_sut.Desc = @splat(.{});
    var head = test_sut.Desc{};
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.configureQueue(&f, null, 0, &test_sut.QueueCfg{ .chain_head = &head }));
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.configureQueue(&f, &table, 0, null));
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.configureQueue(&f, &table, 0, &test_sut.QueueCfg{}));
    try std.testing.expectEqual(@as(u8, 3), f.nulls);
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.configureQueue(&f, &table, 0, &test_sut.QueueCfg{ .priority = 8, .chain_head = &head }));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.configureQueue(&f, &table, 32, &test_sut.QueueCfg{ .chain_head = &head }));
}

test "initRing builds FEMPTY slots and a closing LINK" {
    var f = Fake{};
    const chain = &mod_chain;
    chain.* = @splat(.{ .b1 = 0xFF, .b2 = 0xFF, .ptr_l = 9 });
    try std.testing.expectEqual(test_sut.ok, test_sut.initRing(&f, chain, 4, 0x5EE));
    for (chain[0..3]) |*d| {
        try std.testing.expectEqual(test_sut.dt_fempty, test_sut.getDt(d));
        try std.testing.expectEqual(@as(u8, 0xEE), d.ds_l);
        try std.testing.expectEqual(@as(u8, 0x05), d.b1);
        try std.testing.expectEqual(@as(u32, 0), d.ptr_l);
    }
    try std.testing.expectEqual(test_sut.dt_link, test_sut.getDt(&chain[3]));
    try std.testing.expectEqual(@intFromPtr(&chain[0]), ptrOf(&chain[3]));
}

test "initRing rejects null, short rings and oversized slots" {
    var f = Fake{};
    var chain: [2]test_sut.Desc = @splat(.{});
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.initRing(&f, null, 2, 64));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.initRing(&f, &chain, 1, 64));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.initRing(&f, &chain, 2, 2049));
}

test "attachBuffers points each data slot at its pool offset" {
    var f = Fake{};
    var chain: [3]test_sut.Desc = @splat(.{});
    const pool = &mod_pool;
    try std.testing.expectEqual(test_sut.ok, test_sut.attachBuffers(&f, &chain, 3, 64, pool));
    try std.testing.expectEqual(@intFromPtr(&pool[0]), ptrOf(&chain[0]));
    try std.testing.expectEqual(@intFromPtr(&pool[64]), ptrOf(&chain[1]));
    try std.testing.expectEqual(@as(u32, 0), chain[2].ptr_l);
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.attachBuffers(&f, null, 3, 64, pool));
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.attachBuffers(&f, &chain, 3, 64, null));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.attachBuffers(&f, &chain, 1, 64, pool));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.attachBuffers(&f, &chain, 3, 0, pool));
}

test "setDescriptorBuffer and decodePtr round-trip" {
    var f = Fake{};
    var d = test_sut.Desc{};
    const buf = &mod_pool;
    try std.testing.expectEqual(test_sut.ok, test_sut.setDescriptorBuffer(&f, &d, buf));
    try std.testing.expectEqual(@intFromPtr(buf), @intFromPtr(test_sut.decodePtr(&d).?));
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.setDescriptorBuffer(&f, null, buf));
    try std.testing.expect(test_sut.decodePtr(&test_sut.Desc{}) == null);
}

test "kickTx sets the queue bit in GWTRC0 or GWTRC1" {
    var f = Fake{ .gwtrc_regs = .{ 1, 0 } };
    try std.testing.expectEqual(test_sut.ok, test_sut.kickTx(&f, 3));
    try std.testing.expectEqual(@as(u32, 0x9), f.gwtrc_regs[0]);
    try std.testing.expectEqual(test_sut.ok, test_sut.kickTx(&f, 33));
    try std.testing.expectEqual(@as(u32, 0x2), f.gwtrc_regs[1]);
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.kickTx(&f, 64));
}

test "findSlot wraps from start and reports no_data" {
    var f = Fake{};
    var chain: [4]test_sut.Desc = @splat(.{});
    test_sut.setDt(&chain[0], test_sut.dt_fempty);
    var out: u32 = 99;
    try std.testing.expectEqual(test_sut.ok, test_sut.findSlot(&f, &chain, 4, test_sut.dt_fempty, 1, &out));
    try std.testing.expectEqual(@as(u32, 0), out);
    try std.testing.expectEqual(test_sut.no_data, test_sut.findSlot(&f, &chain, 4, test_sut.dt_fsingle, 0, &out));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.findSlot(&f, &chain, 4, test_sut.dt_fempty, 3, &out));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.findSlot(&f, &chain, 1, test_sut.dt_fempty, 0, &out));
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.findSlot(&f, null, 4, test_sut.dt_fempty, 0, &out));
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.findSlot(&f, &chain, 4, test_sut.dt_fempty, 0, null));
}

test "txFrame copies into the next FEMPTY slot and advances tail" {
    var f = Fake{};
    var chain: [3]test_sut.Desc = @splat(.{});
    const pool = &mod_pool;
    pool.* = @splat(0);
    try std.testing.expectEqual(test_sut.ok, test_sut.initRing(&f, &chain, 3, 300));
    try std.testing.expectEqual(test_sut.ok, test_sut.attachBuffers(&f, &chain, 3, 300, pool));
    var frame: [258]u8 = undefined;
    for (&frame, 0..) |*b, i| b.* = @truncate(i);
    var tail: u32 = 1;
    try std.testing.expectEqual(test_sut.ok, test_sut.txFrame(&f, &chain, 3, &tail, &frame, 258, 300));
    try std.testing.expectEqual(test_sut.dt_fsingle, test_sut.getDt(&chain[1]));
    try std.testing.expectEqual(@as(u8, 0x02), chain[1].ds_l);
    try std.testing.expectEqual(@as(u8, 0x01), chain[1].b1 & 0xF);
    try std.testing.expectEqualSlices(u8, &frame, pool[300..558]);
    try std.testing.expectEqual(@as(u32, 0), tail);
}

test "txFrame rejects bad args and a full ring" {
    var f = Fake{};
    var chain: [3]test_sut.Desc = @splat(.{});
    var tail: u32 = 0;
    const frame = [_]u8{1};
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.txFrame(&f, null, 3, &tail, &frame, 1, 64));
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.txFrame(&f, &chain, 3, null, &frame, 1, 64));
    try std.testing.expectEqual(test_sut.null_ptr, test_sut.txFrame(&f, &chain, 3, &tail, null, 1, 64));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.txFrame(&f, &chain, 3, &tail, &frame, 0, 64));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.txFrame(&f, &chain, 3, &tail, &frame, 65, 64));
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.txFrame(&f, &chain, 1, &tail, &frame, 1, 64));
    try std.testing.expectEqual(test_sut.no_data, test_sut.txFrame(&f, &chain, 3, &tail, &frame, 1, 64));
    test_sut.setDt(&chain[0], test_sut.dt_fempty);
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.txFrame(&f, &chain, 3, &tail, &frame, 1, 64));
}

test "reloadQueue rejects a queue with no GWDCC register" {
    var f = Fake{};
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.reloadQueue(&f, test_sut.max_queues));
    try std.testing.expectEqual(@as(u32, 0), f.polls);
    try std.testing.expectEqual(@as(u8, 0), f.errors);
}

test "reloadQueue pulses BALR and returns once it self-clears" {
    var f = Fake{ .clear_at = 3 };
    f.gwdcc_regs[5] = test_sut.gwdcc_dqt | (2 << 16);
    try std.testing.expectEqual(test_sut.ok, test_sut.reloadQueue(&f, 5));
    try std.testing.expectEqual(@as(u32, 4), f.polls);
    try std.testing.expectEqual(test_sut.gwdcc_dqt | (2 << 16), f.gwdcc_regs[5]);
    try std.testing.expectEqual(@as(u8, 0), f.errors);
}

test "reloadQueue times out and logs when BALR never clears" {
    var f = Fake{};
    try std.testing.expectEqual(test_sut.hw_timeout, test_sut.reloadQueue(&f, 0));
    try std.testing.expectEqual(test_sut.balr_spin, f.polls);
    try std.testing.expectEqual(test_sut.gwdcc_balr, f.gwdcc_regs[0]);
    try std.testing.expectEqual(@as(u8, 1), f.errors);
}

test "txFrame cleans payload+descriptor and orders dsb before/after DT=FSINGLE (RA8FW-2197)" {
    const TxOps = struct {
        events: [8]u8 = @splat(0),
        n: usize = 0,
        pub fn nullPtr(_: *@This(), _: [:0]const u8) u16 {
            return test_sut.null_ptr;
        }
        pub fn dcacheClean(self: *@This(), _: ?*const anyopaque, _: u32) u16 {
            self.events[self.n] = 'C';
            self.n += 1;
            return test_sut.ok;
        }
        pub fn dsb(self: *@This()) void {
            self.events[self.n] = 'D';
            self.n += 1;
        }
    };
    const S = struct {
        var tx_buf: [64]u8 = @splat(0);
    };
    if (@intFromPtr(&S.tx_buf) >= (@as(usize, 1) << 40)) return error.SkipZigTest;
    var chain: [3]test_sut.Desc = @splat(.{});
    var ops = TxOps{};
    try std.testing.expectEqual(test_sut.ok, test_sut.initRing(&ops, &chain, 3, 32));
    try std.testing.expectEqual(test_sut.ok, test_sut.attachBuffers(&ops, &chain, 3, 32, &S.tx_buf));
    var tail: u32 = 0;
    const payload = "eth-tx-ok";
    try std.testing.expectEqual(test_sut.ok, test_sut.txFrame(&ops, &chain, 3, &tail, payload.ptr, payload.len, 32));
    try std.testing.expectEqualStrings("CDCD", ops.events[0..ops.n]);
    try std.testing.expectEqual(test_sut.dt_fsingle, test_sut.getDt(&chain[0]));
    try std.testing.expect(test_sut.isNonCacheableSpan(test_sut.nc_sram_base, 64));
    try std.testing.expect(!test_sut.isNonCacheableSpan(0x2200_0000, 64));
}
