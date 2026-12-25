//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ergonomic Tier-2 white-box Zig EIL helper library over `@import("ra8")`
//! (RA8FW-1938 / RFC 0002 Rev 2 Section 3.3).
//!
//! Provides:
//! - Compile-time diamond pointer identity guards across `ra8_target_model` & `fw_rpc`
//! - `Fixture.open` / `runUntilEvent` / `captureCowCheckpoint` / `restoreCowCheckpoint`
//! - `readSymbol` / `writeSymbol` / `readU32` / `writeU32`
//! - `setFault` / `clearFault` / `unplugSd`
//! - `expectUartContains` / `hardwareTruth` / `expectZeroUnexpectedFaults`
//! - `exportForensicBundle` (`.ra8bundle` via `ra8.snapshot.bundle`)
//! - `buildThumbElf` (synthetic ARMv8-M ELF32 builder with optional `.symtab`)

const std = @import("std");
pub const ra8 = @import("ra8");
pub const fw_rpc = @import("fw_rpc");
pub const ra8_target_model = @import("ra8_target_model");

comptime {
    if (ra8_target_model != ra8.session.target_model.raw)
        @compileError("Diamond skew: ra8-firmware and ra8-emulator resolved different ra8_target_model hashes");
    if (fw_rpc != ra8.rpc.wire)
        @compileError("Diamond skew: ra8-firmware and ra8-emulator resolved different fw_rpc hashes");
}

const scb_cfsr_addr: u32 = 0xE000_ED28;
const scb_hfsr_addr: u32 = 0xE000_ED2C;
const scb_mmfar_addr: u32 = 0xE000_ED34;
const scb_bfar_addr: u32 = 0xE000_ED38;
const sau_sfsr_addr: u32 = 0xE000_EDE4;

pub const max_forensic_bundle_bytes: usize = 10 * 1024 * 1024;
const default_chunk_insns: u64 = 10_000;

pub const DeviceKind = enum {
    ra8d2,
    ra8e1,
    ra4t1,
    ra8p1,

    pub fn machine(self: DeviceKind) *const ra8.chip.core.machine.Machine {
        const cat = ra8.chip.core.machine.catalog;
        return switch (self) {
            .ra8d2 => &cat.ra8d2,
            .ra8e1 => &cat.ra8e1,
            .ra4t1 => &cat.ra4t1,
            .ra8p1 => &cat.ra8p1,
        };
    }

    pub fn boardName(self: DeviceKind) []const u8 {
        return switch (self) {
            .ra8d2 => "ek-ra8d2",
            .ra8e1 => "fpb-ra8e1",
            .ra4t1 => "fpb-ra4t1",
            .ra8p1 => "ra8p1",
        };
    }
};

pub const OpenOptions = struct {
    device: DeviceKind = .ra8d2,
    elf_bytes: []const u8,
    elf_path: []const u8 = "inline_test.elf",
    cpu1_elf_bytes: ?[]const u8 = null,
    attribution: bool = false,
    bus_errors: bool = true,
    idle_skip: bool = true,
    history_frames: u32 = 0,
    checkpoint_every: u32 = 0,
    sd_fat32_mib: ?u32 = null,
};

pub const WaitEvent = union(enum) {
    instruction_budget,
    virtual_ns: u64,
    uart_contains: []const u8,
    cpu_fault,
    bkpt,
};

pub const RunResult = struct {
    matched: bool = false,
    stop_reason: []const u8 = "budget",
    cpu_fault: bool = false,
    bkpt_hit: bool = false,
    retired_instructions: u64 = 0,
    virtual_ns: u64 = 0,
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
};

pub const HardwareTruth = struct {
    counters: Counters = .{},
    crash: CrashRegs = .{},
    retired_instructions: u64 = 0,
    virtual_ns: u64 = 0,
};

pub const AllowedFaults = struct {
    mpu_violations: bool = false,
    sau_secure_faults: bool = false,
    bus_faults: bool = false,
    ecc_single_bit: bool = false,
    ecc_double_bit: bool = false,
    poeg_trips: bool = false,
    wdt_underflows: bool = false,
    iwdt_underflows: bool = false,
    mipi_phy_errors: bool = false,
    bkpt_hits: bool = false,
    unmapped_accesses: bool = false,
};

pub const SymbolDef = struct {
    name: []const u8,
    addr: u32,
    size: u32 = 4,
};

pub const ThumbElfOptions = struct {
    load_addr: u32 = 0x0200_0000,
    initial_sp: u32 = 0x2200_8000,
    code_offset: u32 = 0x40,
    insns: []const u16,
    hardfault_offset: ?u32 = null,
    memmanage_offset: ?u32 = null,
    busfault_offset: ?u32 = null,
    usagefault_offset: ?u32 = null,
    symbols: []const SymbolDef = &.{},
};

/// Build a valid 32-bit ARM little-endian ELF32 image with a Cortex-M vector
/// table, Thumb instruction sequence, and optional `.symtab`/`.strtab`.
pub fn buildThumbElf(alloc: std.mem.Allocator, opts: ThumbElfOptions) ![]u8 {
    const ehdr_size: usize = 52;
    const phdr_size: usize = 32;
    const shdr_size: usize = 40;
    const payload_off: usize = 0x100;
    const code_off: usize = opts.code_offset;
    const code_bytes: usize = opts.insns.len * 2;
    const payload_len: usize = std.mem.alignForward(usize, code_off + code_bytes, 4);

    const has_syms = opts.symbols.len > 0;
    var strtab: std.ArrayList(u8) = .empty;
    defer strtab.deinit(alloc);
    var shstrtab: std.ArrayList(u8) = .empty;
    defer shstrtab.deinit(alloc);
    var sym_name_offs: std.ArrayList(u32) = .empty;
    defer sym_name_offs.deinit(alloc);

    var symtab_off: usize = 0;
    var symtab_len: usize = 0;
    var strtab_off: usize = 0;
    var shstrtab_off: usize = 0;
    var shoff: usize = 0;
    var total_len: usize = payload_off + payload_len;

    if (has_syms) {
        try strtab.append(alloc, 0);
        for (opts.symbols) |s| {
            try sym_name_offs.append(alloc, @intCast(strtab.items.len));
            try strtab.appendSlice(alloc, s.name);
            try strtab.append(alloc, 0);
        }
        try shstrtab.append(alloc, 0);
        try shstrtab.appendSlice(alloc, ".symtab\x00.strtab\x00.shstrtab\x00");

        symtab_off = std.mem.alignForward(usize, total_len, 4);
        symtab_len = (1 + opts.symbols.len) * 16;
        strtab_off = symtab_off + symtab_len;
        shstrtab_off = std.mem.alignForward(usize, strtab_off + strtab.items.len, 4);
        shoff = std.mem.alignForward(usize, shstrtab_off + shstrtab.items.len, 4);
        total_len = shoff + 4 * shdr_size;
    }

    const buf = try alloc.alloc(u8, total_len);
    @memset(buf, 0);

    // ELF32 header
    @memcpy(buf[0..4], "\x7fELF");
    buf[4] = 1; // ELFCLASS32
    buf[5] = 1; // ELFDATA2LSB
    buf[6] = 1; // EV_CURRENT
    std.mem.writeInt(u16, buf[16..18], 2, .little); // ET_EXEC
    std.mem.writeInt(u16, buf[18..20], 40, .little); // EM_ARM
    std.mem.writeInt(u32, buf[20..24], 1, .little); // EV_CURRENT
    std.mem.writeInt(u32, buf[24..28], opts.load_addr + opts.code_offset + 1, .little);
    std.mem.writeInt(u32, buf[28..32], ehdr_size, .little); // e_phoff
    std.mem.writeInt(u32, buf[32..36], if (has_syms) @intCast(shoff) else 0, .little);
    std.mem.writeInt(u32, buf[36..40], 0x0500_0200, .little); // EABI5
    std.mem.writeInt(u16, buf[40..42], ehdr_size, .little);
    std.mem.writeInt(u16, buf[42..44], phdr_size, .little);
    std.mem.writeInt(u16, buf[44..46], 1, .little);
    std.mem.writeInt(u16, buf[46..48], if (has_syms) shdr_size else 0, .little);
    std.mem.writeInt(u16, buf[48..50], if (has_syms) 4 else 0, .little);
    std.mem.writeInt(u16, buf[50..52], if (has_syms) 3 else 0, .little);

    // PT_LOAD segment
    const p = buf[ehdr_size .. ehdr_size + phdr_size];
    std.mem.writeInt(u32, p[0..4], 1, .little);
    std.mem.writeInt(u32, p[4..8], payload_off, .little);
    std.mem.writeInt(u32, p[8..12], opts.load_addr, .little);
    std.mem.writeInt(u32, p[12..16], opts.load_addr, .little);
    std.mem.writeInt(u32, p[16..20], @intCast(payload_len), .little);
    std.mem.writeInt(u32, p[20..24], @intCast(payload_len), .little);
    std.mem.writeInt(u32, p[24..28], 5, .little); // PF_R | PF_X
    std.mem.writeInt(u32, p[28..32], 4, .little);

    // Cortex-M vector table
    const vec = buf[payload_off .. payload_off + code_off];
    const reset_vec = opts.load_addr + opts.code_offset + 1;
    std.mem.writeInt(u32, vec[0..4], opts.initial_sp, .little);
    std.mem.writeInt(u32, vec[4..8], reset_vec, .little);
    if (opts.hardfault_offset) |off| std.mem.writeInt(u32, vec[0x0C..0x10], opts.load_addr + off + 1, .little);
    if (opts.memmanage_offset) |off| std.mem.writeInt(u32, vec[0x10..0x14], opts.load_addr + off + 1, .little);
    if (opts.busfault_offset) |off| std.mem.writeInt(u32, vec[0x14..0x18], opts.load_addr + off + 1, .little);
    if (opts.usagefault_offset) |off| std.mem.writeInt(u32, vec[0x18..0x1C], opts.load_addr + off + 1, .little);

    for (opts.insns, 0..) |hw, i| {
        std.mem.writeInt(u16, buf[payload_off + code_off + i * 2 ..][0..2], hw, .little);
    }

    if (has_syms) {
        for (opts.symbols, 0..) |s, i| {
            const sym = buf[symtab_off + (i + 1) * 16 ..][0..16];
            std.mem.writeInt(u32, sym[0..4], sym_name_offs.items[i], .little);
            std.mem.writeInt(u32, sym[4..8], s.addr, .little);
            std.mem.writeInt(u32, sym[8..12], s.size, .little);
            sym[12] = (1 << 4) | 1; // STB_GLOBAL | STT_OBJECT
            std.mem.writeInt(u16, sym[14..16], 1, .little);
        }
        @memcpy(buf[strtab_off .. strtab_off + strtab.items.len], strtab.items);
        @memcpy(buf[shstrtab_off .. shstrtab_off + shstrtab.items.len], shstrtab.items);

        // Section 1: .symtab (SHT_SYMTAB = 2, sh_link = 2, sh_entsize = 16)
        const s1 = buf[shoff + shdr_size ..][0..shdr_size];
        std.mem.writeInt(u32, s1[0..4], 1, .little);
        std.mem.writeInt(u32, s1[4..8], 2, .little);
        std.mem.writeInt(u32, s1[16..20], @intCast(symtab_off), .little);
        std.mem.writeInt(u32, s1[20..24], @intCast(symtab_len), .little);
        std.mem.writeInt(u32, s1[24..28], 2, .little); // sh_link -> .strtab
        std.mem.writeInt(u32, s1[28..32], 1, .little); // sh_info
        std.mem.writeInt(u32, s1[32..36], 4, .little);
        std.mem.writeInt(u32, s1[36..40], 16, .little);

        // Section 2: .strtab (SHT_STRTAB = 3)
        const s2 = buf[shoff + 2 * shdr_size ..][0..shdr_size];
        std.mem.writeInt(u32, s2[0..4], 9, .little);
        std.mem.writeInt(u32, s2[4..8], 3, .little);
        std.mem.writeInt(u32, s2[16..20], @intCast(strtab_off), .little);
        std.mem.writeInt(u32, s2[20..24], @intCast(strtab.items.len), .little);
        std.mem.writeInt(u32, s2[32..36], 1, .little);

        // Section 3: .shstrtab (SHT_STRTAB = 3)
        const s3 = buf[shoff + 3 * shdr_size ..][0..shdr_size];
        std.mem.writeInt(u32, s3[0..4], 17, .little);
        std.mem.writeInt(u32, s3[4..8], 3, .little);
        std.mem.writeInt(u32, s3[16..20], @intCast(shstrtab_off), .little);
        std.mem.writeInt(u32, s3[20..24], @intCast(shstrtab.items.len), .little);
        std.mem.writeInt(u32, s3[32..36], 1, .little);
    }

    return buf;
}

const UartBuffer = struct {
    alloc: std.mem.Allocator,
    bytes: std.ArrayList(u8) = .empty,

    fn deinit(self: *UartBuffer) void {
        self.bytes.deinit(self.alloc);
    }

    fn writeLine(ctx: ?*anyopaque, text: []const u8) anyerror!void {
        const ptr = ctx orelse return;
        const self: *UartBuffer = @ptrCast(@alignCast(ptr));
        try self.bytes.appendSlice(self.alloc, text);
        try self.bytes.append(self.alloc, '\n');
    }
};

pub const Fixture = struct {
    alloc: std.mem.Allocator,
    device: DeviceKind,
    elf_copy: []u8,
    elf_path: []const u8,
    harness: ra8.session.harness.Harness,
    cpu1: ?*ra8.session.cpu1.bringup.Cpu1 = null,
    uart: *UartBuffer,
    fault_arena: *std.heap.ArenaAllocator,
    faults: ra8.session.board.faults.Faults,
    bkpt_hits: u64 = 0,

    pub fn open(alloc: std.mem.Allocator, io: std.Io, opts: OpenOptions) !Fixture {
        const elf_copy = try alloc.dupe(u8, opts.elf_bytes);
        errdefer alloc.free(elf_copy);

        const uart = try alloc.create(UartBuffer);
        errdefer alloc.destroy(uart);
        uart.* = .{ .alloc = alloc };
        errdefer uart.deinit();

        const fault_arena = try alloc.create(std.heap.ArenaAllocator);
        errdefer alloc.destroy(fault_arena);
        fault_arena.* = std.heap.ArenaAllocator.init(alloc);
        errdefer fault_arena.deinit();

        var harness = try ra8.session.harness.open(alloc, io, .{
            .elf_path = opts.elf_path,
            .elf_bytes = elf_copy,
            .machine = opts.device.machine(),
            .attribution = opts.attribution,
            .bus_errors = opts.bus_errors,
            .idle_skip = opts.idle_skip,
            .history_frames = opts.history_frames,
            .checkpoint_every = opts.checkpoint_every,
        });
        errdefer harness.deinit();

        harness.state.bus_miss = 0;
        harness.state.bus_tally = .{};
        if (opts.history_frames == 0) {
            harness.session().history = null;
        }
        harness.board().serial.line.setSink(.{
            .context = uart,
            .writeFn = UartBuffer.writeLine,
        });

        var cpu1_ptr: ?*ra8.session.cpu1.bringup.Cpu1 = null;
        errdefer if (cpu1_ptr) |p1| {
            p1.close(alloc);
            alloc.destroy(p1);
        };
        if (opts.cpu1_elf_bytes) |c1| {
            const p1 = try alloc.create(ra8.session.cpu1.bringup.Cpu1);
            p1.* = .{};
            errdefer alloc.destroy(p1);
            try p1.openBytes(alloc, &harness, c1);
            cpu1_ptr = p1;
        }

        if (opts.sd_fat32_mib) |mib| {
            const blocks: u32 = mib *| (1024 * 1024 / ra8.components.sd_card.image.geometry.block_bytes);
            if (!harness.board().sd.img.resize(blocks)) return error.BadCardSize;
            harness.board().sd_volume = try ra8.components.sd_card.format.apply(
                &harness.board().sd.img,
                .fat32,
                "RA8EIL",
            );
        }

        var fx: Fixture = .{
            .alloc = alloc,
            .device = opts.device,
            .elf_copy = elf_copy,
            .elf_path = opts.elf_path,
            .harness = harness,
            .cpu1 = cpu1_ptr,
            .uart = uart,
            .fault_arena = fault_arena,
            .faults = undefined,
        };
        fx.faults = ra8.session.board.faults.Faults.init(fx.harness.board(), fx.fault_arena.allocator());
        return fx;
    }

    pub fn deinit(self: *Fixture) void {
        if (self.cpu1) |p1| {
            p1.close(self.alloc);
            self.alloc.destroy(p1);
        }
        self.harness.deinit();
        self.fault_arena.deinit();
        self.alloc.destroy(self.fault_arena);
        self.uart.deinit();
        self.alloc.destroy(self.uart);
        self.alloc.free(self.elf_copy);
    }

    pub fn session(self: *Fixture) *ra8.session.api.Session {
        return self.harness.session();
    }

    pub fn board(self: *Fixture) *ra8.board.board.Board {
        return self.harness.board();
    }

    pub fn uartOutput(self: *const Fixture) []const u8 {
        return self.uart.bytes.items;
    }

    pub fn expectUartContains(self: *const Fixture, needle: []const u8) !void {
        if (std.mem.indexOf(u8, self.uart.bytes.items, needle) == null) {
            return error.UartNeedleMissing;
        }
    }

    pub fn enableHaltingDebug(self: *Fixture) void {
        self.harness.session().live.machine.dcb.debugen = true;
    }

    pub fn runUntilEvent(
        self: *Fixture,
        event: WaitEvent,
        max_insns: u64,
        max_ns: u64,
    ) !RunResult {
        if (event == .bkpt) self.enableHaltingDebug();
        const sess = self.harness.session();
        const start_insns = self.harness.state.cpu.retired;
        const start_ns = sess.now() catch 0;
        var out: RunResult = .{};

        while (true) {
            const delta_insns = self.harness.state.cpu.retired -| start_insns;
            const cur_ns = sess.now() catch 0;
            const delta_ns = cur_ns -| start_ns;
            out.retired_instructions = delta_insns;
            out.virtual_ns = delta_ns;

            switch (event) {
                .uart_contains => |needle| {
                    if (std.mem.indexOf(u8, self.uart.bytes.items, needle) != null) {
                        out.matched = true;
                        out.stop_reason = "uart_contains";
                        return out;
                    }
                },
                .virtual_ns => |want_ns| {
                    if (delta_ns >= want_ns) {
                        out.matched = true;
                        out.stop_reason = "virtual_ns";
                        return out;
                    }
                },
                else => {},
            }

            if (delta_insns >= max_insns or (max_ns > 0 and delta_ns >= max_ns)) {
                out.matched = (event == .instruction_budget);
                out.stop_reason = "budget";
                return out;
            }

            const step = @min(default_chunk_insns, max_insns - delta_insns);
            try sess.setRunBudget(.cpu0, step);
            const ended = try sess.run(.cpu0, .cont);
            switch (ended) {
                .count => {},
                .stop => {
                    out.stop_reason = "debugger_stop";
                    return out;
                },
                .core => |cstop| {
                    out.retired_instructions = self.harness.state.cpu.retired -| start_insns;
                    out.virtual_ns = (sess.now() catch 0) -| start_ns;
                    switch (cstop) {
                        .count => {},
                        .breakpoint => {
                            self.bkpt_hits += 1;
                            out.bkpt_hit = true;
                            out.stop_reason = "breakpoint";
                            out.matched = (event == .bkpt);
                            return out;
                        },
                        else => {
                            out.cpu_fault = true;
                            out.stop_reason = @tagName(cstop);
                            out.matched = (event == .cpu_fault);
                            return out;
                        },
                    }
                },
            }
        }
    }

    pub fn captureCowCheckpoint(self: *Fixture) !*ra8.session.fuzz.snapshot.GuestSnapshot {
        const snap = try self.alloc.create(ra8.session.fuzz.snapshot.GuestSnapshot);
        errdefer self.alloc.destroy(snap);
        snap.* = ra8.session.fuzz.snapshot.GuestSnapshot.init(self.alloc, &self.harness, null, true);
        errdefer snap.deinit();
        try snap.capture();
        return snap;
    }

    pub fn destroyCowCheckpoint(self: *Fixture, snap: *ra8.session.fuzz.snapshot.GuestSnapshot) void {
        snap.deinit();
        self.alloc.destroy(snap);
    }

    pub fn restoreCowCheckpoint(self: *Fixture, snap: *ra8.session.fuzz.snapshot.GuestSnapshot) !usize {
        self.faults = ra8.session.board.faults.Faults.init(self.harness.board(), self.fault_arena.allocator());
        return snap.restore();
    }

    pub fn symbolAddress(self: *const Fixture, name: []const u8) !u32 {
        const img = try ra8.board.image.elf.Image.init(self.elf_copy);
        return ra8.session.symbols.addressOf(img, name) orelse error.SymbolNotFound;
    }

    pub fn readSymbol(self: *Fixture, name: []const u8, dst: []u8) !void {
        const addr = try self.symbolAddress(name);
        try self.harness.session().read(.cpu0, addr, dst);
    }

    pub fn writeSymbol(self: *Fixture, name: []const u8, src: []const u8) !void {
        const addr = try self.symbolAddress(name);
        try self.harness.session().write(.cpu0, addr, src);
    }

    pub fn readU32(self: *Fixture, addr: u32) !u32 {
        return self.readU32Core(.cpu0, addr);
    }

    pub fn readU32Core(self: *Fixture, core: ra8.session.api.Core, addr: u32) !u32 {
        var buf: [4]u8 = .{ 0, 0, 0, 0 };
        try self.harness.session().read(core, addr, &buf);
        return std.mem.readInt(u32, &buf, .little);
    }

    pub fn writeU32(self: *Fixture, addr: u32, val: u32) !void {
        var buf: [4]u8 = undefined;
        std.mem.writeInt(u32, &buf, val, .little);
        try self.harness.session().write(.cpu0, addr, &buf);
    }

    pub fn setFault(
        self: *Fixture,
        at: ra8.components.endpoint.Endpoint,
        mode: ra8.components.fault.spec.Mode,
    ) !void {
        try self.faults.set(at, mode);
    }

    pub fn clearFault(self: *Fixture, at: ra8.components.endpoint.Endpoint) !void {
        try self.faults.set(at, null);
    }

    pub fn unplugSd(self: *Fixture) void {
        self.harness.board().sd.img.release();
    }

    pub fn hardwareTruth(self: *Fixture) HardwareTruth {
        const b = self.harness.board();
        const st = self.harness.state;

        var poeg_trips: u64 = 0;
        for (b.shutoff.groups) |g| poeg_trips += g.asserts;

        var ecc_1b: u64 = 0;
        var ecc_2b: u64 = 0;
        const esr = b.ecc.esr;
        for (0..4) |bank| {
            const s1: u4 = @intCast(bank * 2);
            const s2: u4 = @intCast(bank * 2 + 1);
            if ((esr & (@as(u16, 1) << s1)) != 0) ecc_1b += 1;
            if ((esr & (@as(u16, 1) << s2)) != 0) ecc_2b += 1;
        }

        const cfsr = self.readU32(scb_cfsr_addr) catch 0;
        const hfsr = self.readU32(scb_hfsr_addr) catch 0;
        const mmfar = self.readU32(scb_mmfar_addr) catch 0;
        const bfar = self.readU32(scb_bfar_addr) catch 0;
        const sfsr = self.readU32(sau_sfsr_addr) catch 0;

        return .{
            .counters = .{
                .mpu_violations = b.guard.latch.violations,
                .sau_secure_faults = @as(u64, b.partitions.refused) + (if (sfsr != 0) @as(u64, 1) else 0),
                .bus_faults = @as(u64, st.bus_tally.raised) + @as(u64, st.bus_tally.escalated),
                .ecc_single_bit = ecc_1b,
                .ecc_double_bit = ecc_2b,
                .poeg_trips = poeg_trips,
                .wdt_underflows = b.watchdog.underflows,
                .iwdt_underflows = b.heartbeat.underflows,
                .mipi_phy_errors = 0,
                .bkpt_hits = self.bkpt_hits,
                .unmapped_accesses = st.bus_miss,
            },
            .crash = .{
                .pc = self.harness.session().register(.cpu0, .pc) catch 0,
                .lr = self.harness.session().register(.cpu0, .lr) catch 0,
                .sp = self.harness.session().register(.cpu0, .sp) catch 0,
                .cfsr = cfsr,
                .hfsr = hfsr,
                .mmfar = mmfar,
                .bfar = bfar,
                .sfsr = sfsr,
            },
            .retired_instructions = st.cpu.retired,
            .virtual_ns = self.harness.session().now() catch 0,
        };
    }

    pub fn expectZeroUnexpectedFaults(self: *Fixture, allow: AllowedFaults) !void {
        const c = self.hardwareTruth().counters;
        if (!allow.mpu_violations and c.mpu_violations != 0) return error.UnexpectedMpuViolation;
        if (!allow.sau_secure_faults and c.sau_secure_faults != 0) return error.UnexpectedSauFault;
        if (!allow.bus_faults and c.bus_faults != 0) return error.UnexpectedBusFault;
        if (!allow.ecc_single_bit and c.ecc_single_bit != 0) return error.UnexpectedEccSingleBit;
        if (!allow.ecc_double_bit and c.ecc_double_bit != 0) return error.UnexpectedEccDoubleBit;
        if (!allow.poeg_trips and c.poeg_trips != 0) return error.UnexpectedPoegTrip;
        if (!allow.wdt_underflows and c.wdt_underflows != 0) return error.UnexpectedWdtUnderflow;
        if (!allow.iwdt_underflows and c.iwdt_underflows != 0) return error.UnexpectedIwdtUnderflow;
        if (!allow.mipi_phy_errors and c.mipi_phy_errors != 0) return error.UnexpectedMipiPhyError;
        if (!allow.bkpt_hits and c.bkpt_hits != 0) return error.UnexpectedBkptHit;
        if (!allow.unmapped_accesses and c.unmapped_accesses != 0) return error.UnexpectedUnmappedAccess;
    }

    /// Pack a deterministic forensic `.ra8bundle` snapshot capsule in memory
    /// (capped at `max_forensic_bundle_bytes`). Caller frees returned bytes.
    pub fn exportForensicBundle(self: *Fixture) ![]u8 {
        var snap_aw: std.Io.Writer.Allocating = .init(self.alloc);
        defer snap_aw.deinit();
        try self.harness.state.files.writeTo(&snap_aw.writer);
        const snap_bytes = snap_aw.written();

        var digest: [32]u8 = undefined;
        std.crypto.hash.Blake3.hash(self.elf_copy, &digest, .{});
        var id16: [16]u8 = undefined;
        @memcpy(&id16, digest[0..16]);

        var bundle_aw: std.Io.Writer.Allocating = .init(self.alloc);
        errdefer bundle_aw.deinit();
        var snap_reader = std.Io.Reader.fixed(snap_bytes);
        const meta: ra8.snapshot.bundle.manifest.Metadata = .{
            .board = self.device.boardName(),
            .elf0 = .{
                .name = std.fs.path.basename(self.elf_path),
                .identity = id16,
                .size = self.elf_copy.len,
            },
        };
        var bw = try ra8.snapshot.bundle.writer.Writer.init(
            &bundle_aw.writer,
            meta,
            .{ .reader = &snap_reader, .size = snap_bytes.len },
            null,
        );
        try bw.finish();

        if (bundle_aw.written().len > max_forensic_bundle_bytes) {
            return error.BundleExceedsCap;
        }
        return bundle_aw.toOwnedSlice();
    }
};

test "eil_kit diamond pointer identity and symbol read/write round-trip" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const elf_bytes = try buildThumbElf(alloc, .{
        .insns = &.{
            0xBF00, // nop
            0xBF00, // nop
            0xE7FE, // b .
        },
        .symbols = &.{
            .{ .name = "g_eil_mailbox", .addr = 0x2200_1000, .size = 4 },
        },
    });
    defer alloc.free(elf_bytes);

    var fx = try Fixture.open(alloc, io, .{ .elf_bytes = elf_bytes });
    defer fx.deinit();

    const res = try fx.runUntilEvent(.instruction_budget, 200, 0);
    try std.testing.expect(res.matched);
    try std.testing.expect(!res.cpu_fault);
    try fx.expectZeroUnexpectedFaults(.{});

    var want: [4]u8 = undefined;
    std.mem.writeInt(u32, &want, 0xCAFE_BABE, .little);
    try fx.writeSymbol("g_eil_mailbox", &want);
    var got: [4]u8 = .{ 0, 0, 0, 0 };
    try fx.readSymbol("g_eil_mailbox", &got);
    try std.testing.expectEqualSlices(u8, &want, &got);
}

test "eil_kit hardwareTruth rejects unexpected faults and honors allowlist" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;

    const elf_bytes = try buildThumbElf(alloc, .{
        .insns = &.{
            0xBE00, // bkpt #0
            0xE7FE, // b .
        },
    });
    defer alloc.free(elf_bytes);

    var fx = try Fixture.open(alloc, io, .{ .elf_bytes = elf_bytes });
    defer fx.deinit();

    const res = try fx.runUntilEvent(.bkpt, 100, 0);
    try std.testing.expect(res.matched);
    try std.testing.expect(res.bkpt_hit);
    try std.testing.expectError(error.UnexpectedBkptHit, fx.expectZeroUnexpectedFaults(.{}));
    try fx.expectZeroUnexpectedFaults(.{ .bkpt_hits = true });
}
