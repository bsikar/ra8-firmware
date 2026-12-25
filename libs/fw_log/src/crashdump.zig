//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Persistent post-mortem crashdump recorder (`RA8FW-1814`) capturing Cortex-M85
//! core registers, SCB fault status (`CFSR`/`HFSR`/`MMFAR`/`BFAR`), bounded
//! stack slice, active task identity, and trailing IEEE CRC-32.
//!
//! Serialized blobs are written sequentially after a sector erase so they remain
//! compatible with ECC-protected RA8 flash (single write per phrase per erase).

const std = @import("std");

pub const magic: [4]u8 = .{ 'R', 'A', '8', 'C' };
pub const format_version: u16 = 1;
pub const max_task_name_len: usize = 16;
pub const max_stack_bytes: usize = 512;
pub const header_bytes: usize = 176;
pub const crc_bytes: usize = 4;
pub const max_encoded_bytes: usize = header_bytes + max_stack_bytes + crc_bytes;

pub const FaultKind = enum(u8) {
    unknown = 0,
    hard_fault = 1,
    mem_manage = 2,
    bus_fault = 3,
    usage_fault = 4,
    secure_fault = 5,
    watchdog = 6,
    panic = 7,
    nmi = 8,

    pub fn fromU8(v: u8) FaultKind {
        return switch (v) {
            1 => .hard_fault,
            2 => .mem_manage,
            3 => .bus_fault,
            4 => .usage_fault,
            5 => .secure_fault,
            6 => .watchdog,
            7 => .panic,
            8 => .nmi,
            else => .unknown,
        };
    }

    pub fn name(self: FaultKind) []const u8 {
        return @tagName(self);
    }
};

pub const Registers = struct {
    r: [13]u32 = @splat(0),
    sp: u32 = 0,
    lr: u32 = 0,
    pc: u32 = 0,
    xpsr: u32 = 0,
    msp: u32 = 0,
    psp: u32 = 0,
    primask: u32 = 0,
    control: u32 = 0,
    exc_return: u32 = 0,
};

pub const FaultRegs = struct {
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    dfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    afsr: u32 = 0,
    sfsr: u32 = 0,
    sfar: u32 = 0,
};

pub const CrashDump = struct {
    boot_count: u32 = 0,
    uptime_us: u64 = 0,
    active_task_id: u16 = 0,
    active_task_name_len: u8 = 0,
    active_task_name: [max_task_name_len]u8 = @splat(0),
    exc_number: u32 = 0,
    fault_kind: FaultKind = .unknown,
    regs: Registers = .{},
    fault: FaultRegs = .{},
    stack_base_addr: u32 = 0,
    stack_len: u16 = 0,
    stack_bytes: [max_stack_bytes]u8 = @splat(0),

    pub fn setTaskName(self: *CrashDump, name: []const u8) void {
        @memset(&self.active_task_name, 0);
        const n: usize = @min(name.len, max_task_name_len);
        @memcpy(self.active_task_name[0..n], name[0..n]);
        self.active_task_name_len = @intCast(n);
    }

    pub fn taskName(self: *const CrashDump) []const u8 {
        const n: usize = @min(@as(usize, self.active_task_name_len), max_task_name_len);
        return self.active_task_name[0..n];
    }

    pub fn setStackSlice(self: *CrashDump, base_addr: u32, bytes: []const u8) void {
        @memset(&self.stack_bytes, 0);
        const n: usize = @min(bytes.len, max_stack_bytes);
        @memcpy(self.stack_bytes[0..n], bytes[0..n]);
        self.stack_base_addr = base_addr;
        self.stack_len = @intCast(n);
    }

    pub fn stackSlice(self: *const CrashDump) []const u8 {
        const n: usize = @min(@as(usize, self.stack_len), max_stack_bytes);
        return self.stack_bytes[0..n];
    }

    pub fn encodedSize(self: *const CrashDump) usize {
        const n: usize = @min(@as(usize, self.stack_len), max_stack_bytes);
        return header_bytes + n + crc_bytes;
    }
};

pub const EncodeError = error{
    BufferTooSmall,
    InvalidStackLen,
};

pub const DecodeError = error{
    Truncated,
    InvalidMagic,
    UnsupportedVersion,
    InvalidHeader,
    ChecksumMismatch,
};

pub const PersistError = error{
    StorageTooSmall,
    EraseFailed,
    WriteFailed,
    ReadFailed,
    VerifyFailed,
};

pub const Storage = struct {
    ctx: ?*anyopaque = null,
    capacity: usize,
    eraseFn: *const fn (ctx: ?*anyopaque) bool,
    writeFn: *const fn (ctx: ?*anyopaque, offset: u32, data: []const u8) bool,
    readFn: *const fn (ctx: ?*anyopaque, offset: u32, out: []u8) bool,
};

pub fn encode(dump: *const CrashDump, out: []u8) EncodeError!usize {
    if (dump.stack_len > max_stack_bytes) return error.InvalidStackLen;
    const total = dump.encodedSize();
    if (out.len < total) return error.BufferTooSmall;

    @memset(out[0..header_bytes], 0);
    @memcpy(out[0..4], &magic);
    std.mem.writeInt(u16, out[4..6], format_version, .little);
    std.mem.writeInt(u16, out[6..8], @intCast(header_bytes), .little);
    std.mem.writeInt(u32, out[8..12], @intCast(total), .little);
    std.mem.writeInt(u32, out[12..16], dump.boot_count, .little);
    std.mem.writeInt(u64, out[16..24], dump.uptime_us, .little);
    std.mem.writeInt(u16, out[24..26], dump.active_task_id, .little);
    out[26] = @backingInt(dump.fault_kind);
    const name_len: usize = @min(@as(usize, dump.active_task_name_len), max_task_name_len);
    out[27] = @intCast(name_len);
    std.mem.writeInt(u32, out[28..32], dump.exc_number, .little);
    @memcpy(out[32 .. 32 + name_len], dump.active_task_name[0..name_len]);

    var off: usize = 48;
    for (dump.regs.r) |reg| {
        std.mem.writeInt(u32, out[off..][0..4], reg, .little);
        off += 4;
    }
    std.mem.writeInt(u32, out[100..104], dump.regs.sp, .little);
    std.mem.writeInt(u32, out[104..108], dump.regs.lr, .little);
    std.mem.writeInt(u32, out[108..112], dump.regs.pc, .little);
    std.mem.writeInt(u32, out[112..116], dump.regs.xpsr, .little);
    std.mem.writeInt(u32, out[116..120], dump.regs.msp, .little);
    std.mem.writeInt(u32, out[120..124], dump.regs.psp, .little);
    std.mem.writeInt(u32, out[124..128], dump.regs.primask, .little);
    std.mem.writeInt(u32, out[128..132], dump.regs.control, .little);
    std.mem.writeInt(u32, out[132..136], dump.regs.exc_return, .little);

    std.mem.writeInt(u32, out[136..140], dump.fault.cfsr, .little);
    std.mem.writeInt(u32, out[140..144], dump.fault.hfsr, .little);
    std.mem.writeInt(u32, out[144..148], dump.fault.dfsr, .little);
    std.mem.writeInt(u32, out[148..152], dump.fault.mmfar, .little);
    std.mem.writeInt(u32, out[152..156], dump.fault.bfar, .little);
    std.mem.writeInt(u32, out[156..160], dump.fault.afsr, .little);
    std.mem.writeInt(u32, out[160..164], dump.fault.sfsr, .little);
    std.mem.writeInt(u32, out[164..168], dump.fault.sfar, .little);

    std.mem.writeInt(u32, out[168..172], dump.stack_base_addr, .little);
    std.mem.writeInt(u16, out[172..174], dump.stack_len, .little);
    std.mem.writeInt(u16, out[174..176], 0, .little);

    const stack_end = header_bytes + dump.stack_len;
    @memcpy(out[header_bytes..stack_end], dump.stack_bytes[0..dump.stack_len]);

    const crc = std.hash.Crc32.hash(out[0..stack_end]);
    std.mem.writeInt(u32, out[stack_end..][0..4], crc, .little);
    return total;
}

pub fn decode(bytes: []const u8) DecodeError!CrashDump {
    if (bytes.len < header_bytes + crc_bytes) return error.Truncated;
    if (!std.mem.eql(u8, bytes[0..4], &magic)) return error.InvalidMagic;
    const ver = std.mem.readInt(u16, bytes[4..6], .little);
    if (ver != format_version) return error.UnsupportedVersion;
    const hdr_len = std.mem.readInt(u16, bytes[6..8], .little);
    if (hdr_len != header_bytes) return error.InvalidHeader;

    const total = std.mem.readInt(u32, bytes[8..12], .little);
    const stack_len = std.mem.readInt(u16, bytes[172..174], .little);
    if (stack_len > max_stack_bytes) return error.InvalidHeader;
    if (total != header_bytes + @as(u32, stack_len) + crc_bytes) return error.InvalidHeader;
    if (bytes.len < total) return error.Truncated;

    const payload_end = header_bytes + @as(usize, stack_len);
    const stored_crc = std.mem.readInt(u32, bytes[payload_end..][0..4], .little);
    if (std.hash.Crc32.hash(bytes[0..payload_end]) != stored_crc) return error.ChecksumMismatch;

    const name_len: usize = bytes[27];
    if (name_len > max_task_name_len) return error.InvalidHeader;

    var dump = CrashDump{
        .boot_count = std.mem.readInt(u32, bytes[12..16], .little),
        .uptime_us = std.mem.readInt(u64, bytes[16..24], .little),
        .active_task_id = std.mem.readInt(u16, bytes[24..26], .little),
        .fault_kind = FaultKind.fromU8(bytes[26]),
        .active_task_name_len = @intCast(name_len),
        .exc_number = std.mem.readInt(u32, bytes[28..32], .little),
        .stack_base_addr = std.mem.readInt(u32, bytes[168..172], .little),
        .stack_len = stack_len,
    };
    @memcpy(dump.active_task_name[0..name_len], bytes[32 .. 32 + name_len]);

    var off: usize = 48;
    for (&dump.regs.r) |*reg| {
        reg.* = std.mem.readInt(u32, bytes[off..][0..4], .little);
        off += 4;
    }
    dump.regs.sp = std.mem.readInt(u32, bytes[100..104], .little);
    dump.regs.lr = std.mem.readInt(u32, bytes[104..108], .little);
    dump.regs.pc = std.mem.readInt(u32, bytes[108..112], .little);
    dump.regs.xpsr = std.mem.readInt(u32, bytes[112..116], .little);
    dump.regs.msp = std.mem.readInt(u32, bytes[116..120], .little);
    dump.regs.psp = std.mem.readInt(u32, bytes[120..124], .little);
    dump.regs.primask = std.mem.readInt(u32, bytes[124..128], .little);
    dump.regs.control = std.mem.readInt(u32, bytes[128..132], .little);
    dump.regs.exc_return = std.mem.readInt(u32, bytes[132..136], .little);

    dump.fault.cfsr = std.mem.readInt(u32, bytes[136..140], .little);
    dump.fault.hfsr = std.mem.readInt(u32, bytes[140..144], .little);
    dump.fault.dfsr = std.mem.readInt(u32, bytes[144..148], .little);
    dump.fault.mmfar = std.mem.readInt(u32, bytes[148..152], .little);
    dump.fault.bfar = std.mem.readInt(u32, bytes[152..156], .little);
    dump.fault.afsr = std.mem.readInt(u32, bytes[156..160], .little);
    dump.fault.sfsr = std.mem.readInt(u32, bytes[160..164], .little);
    dump.fault.sfar = std.mem.readInt(u32, bytes[164..168], .little);

    @memcpy(dump.stack_bytes[0..stack_len], bytes[header_bytes..payload_end]);
    return dump;
}

pub fn recordToStorage(storage: Storage, dump: *const CrashDump) PersistError!usize {
    var encoded: [max_encoded_bytes]u8 = undefined;
    const total = encode(dump, &encoded) catch return error.StorageTooSmall;
    if (total > storage.capacity) return error.StorageTooSmall;
    if (!storage.eraseFn(storage.ctx)) return error.EraseFailed;
    if (!storage.writeFn(storage.ctx, 0, encoded[0..total])) return error.WriteFailed;

    var verify: [max_encoded_bytes]u8 = undefined;
    if (!storage.readFn(storage.ctx, 0, verify[0..total])) return error.ReadFailed;
    if (!std.mem.eql(u8, encoded[0..total], verify[0..total])) return error.VerifyFailed;
    return total;
}

pub fn loadFromStorage(storage: Storage) (PersistError || DecodeError)!CrashDump {
    if (storage.capacity < header_bytes + crc_bytes) return error.StorageTooSmall;
    var raw: [max_encoded_bytes]u8 = undefined;
    const hdr_read = @min(storage.capacity, header_bytes);
    if (!storage.readFn(storage.ctx, 0, raw[0..hdr_read])) return error.ReadFailed;
    if (hdr_read < header_bytes) return error.Truncated;
    if (!std.mem.eql(u8, raw[0..4], &magic)) return error.InvalidMagic;

    const total = std.mem.readInt(u32, raw[8..12], .little);
    if (total < header_bytes + crc_bytes or total > max_encoded_bytes or total > storage.capacity) {
        return error.InvalidHeader;
    }
    const rem = total - header_bytes;
    if (!storage.readFn(storage.ctx, @intCast(header_bytes), raw[header_bytes .. header_bytes + rem])) {
        return error.ReadFailed;
    }
    return decode(raw[0..total]);
}

pub fn hasValidDump(storage: Storage) bool {
    _ = loadFromStorage(storage) catch return false;
    return true;
}

pub fn clearStorage(storage: Storage) PersistError!void {
    if (!storage.eraseFn(storage.ctx)) return error.EraseFailed;
}

pub fn formatCfsrFlags(cfsr: u32, buf: []u8) []const u8 {
    const Flag = struct { bit: u5, label: []const u8 };
    const flags = [_]Flag{
        .{ .bit = 0, .label = "IACCVIOL" },
        .{ .bit = 1, .label = "DACCVIOL" },
        .{ .bit = 3, .label = "MUNSTKERR" },
        .{ .bit = 4, .label = "MSTKERR" },
        .{ .bit = 5, .label = "MLSPERR" },
        .{ .bit = 7, .label = "MMARVALID" },
        .{ .bit = 8, .label = "IBUSERR" },
        .{ .bit = 9, .label = "PRECISERR" },
        .{ .bit = 10, .label = "IMPRECISERR" },
        .{ .bit = 11, .label = "UNSTKERR" },
        .{ .bit = 12, .label = "STKERR" },
        .{ .bit = 13, .label = "LSPERR" },
        .{ .bit = 15, .label = "BFARVALID" },
        .{ .bit = 16, .label = "UNDEFINSTR" },
        .{ .bit = 17, .label = "INVSTATE" },
        .{ .bit = 18, .label = "INVPC" },
        .{ .bit = 19, .label = "NOCP" },
        .{ .bit = 20, .label = "STKOF" },
        .{ .bit = 24, .label = "UNALIGNED" },
        .{ .bit = 25, .label = "DIVBYZERO" },
    };
    return formatFlagList(cfsr, &flags, buf);
}

pub fn formatHfsrFlags(hfsr: u32, buf: []u8) []const u8 {
    const Flag = struct { bit: u5, label: []const u8 };
    const flags = [_]Flag{
        .{ .bit = 1, .label = "VECTTBL" },
        .{ .bit = 30, .label = "FORCED" },
        .{ .bit = 31, .label = "DEBUGEVT" },
    };
    return formatFlagList(hfsr, &flags, buf);
}

fn formatFlagList(value: u32, flags: anytype, buf: []u8) []const u8 {
    var pos: usize = 0;
    for (flags) |f| {
        if ((value & (@as(u32, 1) << f.bit)) == 0) continue;
        const sep_len: usize = if (pos > 0) 1 else 0;
        if (pos + sep_len + f.label.len > buf.len) break;
        if (sep_len == 1) {
            buf[pos] = '|';
            pos += 1;
        }
        @memcpy(buf[pos .. pos + f.label.len], f.label);
        pos += f.label.len;
    }
    if (pos == 0) {
        const none = "NONE";
        const n = @min(none.len, buf.len);
        @memcpy(buf[0..n], none[0..n]);
        return buf[0..n];
    }
    return buf[0..pos];
}

const MockFlashSlot = struct {
    data: [1024]u8 = @splat(0xFF),
    erased_count: usize = 0,

    fn erase(ctx: ?*anyopaque) bool {
        const self: *MockFlashSlot = @ptrCast(@alignCast(ctx.?));
        @memset(&self.data, 0xFF);
        self.erased_count += 1;
        return true;
    }

    fn write(ctx: ?*anyopaque, offset: u32, bytes: []const u8) bool {
        const self: *MockFlashSlot = @ptrCast(@alignCast(ctx.?));
        if (offset + bytes.len > self.data.len) return false;
        @memcpy(self.data[offset .. offset + bytes.len], bytes);
        return true;
    }

    fn read(ctx: ?*anyopaque, offset: u32, out: []u8) bool {
        const self: *MockFlashSlot = @ptrCast(@alignCast(ctx.?));
        if (offset + out.len > self.data.len) return false;
        @memcpy(out, self.data[offset .. offset + out.len]);
        return true;
    }

    fn storage(self: *MockFlashSlot) Storage {
        return .{
            .ctx = self,
            .capacity = self.data.len,
            .eraseFn = erase,
            .writeFn = write,
            .readFn = read,
        };
    }
};

test "crashdump encode decode roundtrip preserves registers faults and stack" {
    var dump = CrashDump{
        .boot_count = 7,
        .uptime_us = 123_456_789,
        .active_task_id = 42,
        .exc_number = 3,
        .fault_kind = .hard_fault,
        .regs = .{
            .r = .{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13 },
            .sp = 0x2201_FFE0,
            .lr = 0x0200_1235,
            .pc = 0x0200_4568,
            .xpsr = 0x6100_0000,
            .msp = 0x2201_FFE0,
            .psp = 0x2202_1000,
            .primask = 0,
            .control = 2,
            .exc_return = 0xFFFF_FFFD,
        },
        .fault = .{
            .cfsr = (1 << 9) | (1 << 15),
            .hfsr = 1 << 30,
            .bfar = 0xDEAD_BEEF,
            .mmfar = 0xCAFE_BABE,
        },
    };
    dump.setTaskName("net_worker");
    const stack_words = [_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 };
    dump.setStackSlice(0x2201_FFE0, &stack_words);

    var slot = MockFlashSlot{};
    const written = try recordToStorage(slot.storage(), &dump);
    try std.testing.expectEqual(header_bytes + stack_words.len + crc_bytes, written);
    try std.testing.expect(hasValidDump(slot.storage()));

    const loaded = try loadFromStorage(slot.storage());
    try std.testing.expectEqual(@as(u32, 7), loaded.boot_count);
    try std.testing.expectEqual(@as(u16, 42), loaded.active_task_id);
    try std.testing.expectEqualStrings("net_worker", loaded.taskName());
    try std.testing.expectEqual(@as(u32, 0x0200_4568), loaded.regs.pc);
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), loaded.fault.bfar);
    try std.testing.expectEqualSlices(u8, &stack_words, loaded.stackSlice());

    slot.data[header_bytes + 2] ^= 0x80;
    try std.testing.expect(!hasValidDump(slot.storage()));
    try std.testing.expectError(error.ChecksumMismatch, loadFromStorage(slot.storage()));

    try clearStorage(slot.storage());
    try std.testing.expectError(error.InvalidMagic, loadFromStorage(slot.storage()));
}

test "CFSR and HFSR flag formatting" {
    var buf: [128]u8 = undefined;
    try std.testing.expectEqualStrings(
        "PRECISERR|BFARVALID",
        formatCfsrFlags((1 << 9) | (1 << 15), &buf),
    );
    try std.testing.expectEqualStrings("FORCED", formatHfsrFlags(1 << 30, &buf));
    try std.testing.expectEqualStrings("NONE", formatCfsrFlags(0, &buf));
}

test "inline crashdump formatFlagList handles zero flags, multi-flag, and small buffers" {
    const FlagSpec = struct { bit: u5, label: []const u8 };
    const specs = [_]FlagSpec{
        .{ .bit = 0, .label = "A" },
        .{ .bit = 2, .label = "BC" },
        .{ .bit = 4, .label = "DEF" },
    };
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("NONE", formatFlagList(0, specs, &buf));
    try std.testing.expectEqualStrings("A|DEF", formatFlagList((1 << 0) | (1 << 4), specs, &buf));
    var tiny: [3]u8 = undefined;
    try std.testing.expectEqualStrings("NON", formatFlagList(0, specs, &tiny));
    try std.testing.expectEqualStrings("A", formatFlagList((1 << 0) | (1 << 2) | (1 << 4), specs, &tiny));
}
