//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap non-volatile MRAM/NOR ping-pong persistence backend for
//! `ra8_ble_host.bond_store` (RA8FW-2697).
//!
//! Power-loss safety design:
//!   - Two alternating ping-pong slots (Slot A at offset 0, Slot B at `slot_pitch`).
//!   - Every commit writes to the *inactive* slot so the last committed generation
//!     remains completely untouched until the new slot is programmed and read-back verified.
//!   - Each slot record carries:
//!       * 20-byte Header: magic `"RB8M"` + version + flags + `payload_len` +
//!         64-bit monotonic `generation` + `header_crc32`
//!       * Payload: `BondStore.serialize()` image (its own `"RB8B"` magic + inner CRC-32)
//!       * 16-byte Commit Footer (written last): `record_crc32` + mirrored
//!         `commit_generation` + trailing commit marker `"CMIT"`.
//!   - On reboot (`load`), both slots are validated; if both are valid, the higher
//!     generation wins; if the newest write was torn by power loss, load transparently
//!     falls back to the intact previous slot.
//!   - All key-bearing scratch buffers are wiped with `std.crypto.secureZero` before returning.

const std = @import("std");
const builtin = @import("builtin");
const bond_store = @import("bond_store.zig");
const types = @import("types.zig");

const BondStore = bond_store.BondStore;

pub const record_magic: [4]u8 = .{ 'R', 'B', '8', 'M' };
pub const commit_magic: [4]u8 = .{ 'C', 'M', 'I', 'T' };
pub const record_version: u8 = 1;
pub const blank_byte: u8 = 0xFF;

pub const header_len: usize = 20;
pub const footer_len: usize = 16;
pub const max_payload_len: usize = bond_store.max_serialized_len;
pub const max_record_len: usize = header_len + max_payload_len + footer_len;

/// RA8 Code-MRAM hardware write unit (HUM Ch 59).
pub const mram_page_bytes: u32 = 32;
/// Minimum slot pitch (32-byte aligned, comfortably fits `max_record_len` = 656 B).
pub const min_slot_pitch: u32 = 1024;
/// Default ping-pong slot pitch (1 KiB per slot -> 2 KiB total region).
pub const default_slot_pitch: u32 = 1024;
/// RA8D2 1 MiB Code-MRAM address bounds.
pub const code_mram_start: u32 = 0x0200_0000;
pub const code_mram_end: u32 = 0x0210_0000;

comptime {
    std.debug.assert(max_record_len <= min_slot_pitch);
    std.debug.assert((min_slot_pitch % mram_page_bytes) == 0);
}

pub const MramError = error{
    InvalidConfig,
    UnalignedAddress,
    RegionTooSmall,
    OutOfBounds,
    ReadFailed,
    WriteFailed,
    EraseFailed,
    VerifyFailed,
    SerializeFailed,
    DeserializeFailed,
};

pub const Slot = enum(u1) {
    a = 0,
    b = 1,

    pub fn other(self: Slot) Slot {
        return if (self == .a) .b else .a;
    }

    pub fn offset(self: Slot, slot_pitch: u32) u32 {
        return if (self == .a) 0 else slot_pitch;
    }
};

pub const SlotState = union(enum) {
    empty,
    corrupt,
    valid: struct {
        generation: u64,
        payload_len: u16,
    },
};

pub const SlotInspection = struct {
    slot_a: SlotState = .empty,
    slot_b: SlotState = .empty,
};

pub const LoadResult = union(enum) {
    /// Both slots are blank (`0xFF`) — virgin device; `store` is cleared.
    empty,
    /// Both slots contain non-blank invalid/corrupted data; `store` is cleared safely.
    all_corrupt,
    /// Valid bond table restored. `fallback_used` is `true` when the sibling slot
    /// contained a torn/corrupted write and recovery fell back to this intact slot.
    loaded: struct {
        slot: Slot,
        generation: u64,
        bond_count: usize,
        fallback_used: bool,
    },
};

pub const SaveResult = struct {
    slot: Slot,
    generation: u64,
    bytes_written: usize,
};

/// Zero-heap storage vtable for MRAM, NOR flash, or in-memory test backends.
pub const StorageBackend = struct {
    ctx: ?*anyopaque = null,
    /// Byte offset between Slot A (`0`) and Slot B (`slot_pitch`).
    /// Must be `>= min_slot_pitch` and a multiple of `mram_page_bytes`.
    slot_pitch: u32 = default_slot_pitch,
    read: *const fn (ctx: ?*anyopaque, offset: u32, dst: []u8) MramError!void,
    write: *const fn (ctx: ?*anyopaque, offset: u32, src: []const u8) MramError!void,
    erase: ?*const fn (ctx: ?*anyopaque, offset: u32, len: u32) MramError!void = null,

    pub fn validate(self: StorageBackend) MramError!void {
        if (self.slot_pitch < min_slot_pitch) return error.RegionTooSmall;
        if ((self.slot_pitch % mram_page_bytes) != 0) return error.UnalignedAddress;
    }
};

/// RA8 Flash HAL configuration matching `ra8_flash_cfg_t`.
pub const Ra8FlashCfg = extern struct {
    mrcfreq_mhz: u16 = 250,
    mrefreq_mhz: u8 = 125,
    prefetch_en: bool = true,
    ecc_encoder_enable: bool = true,
    ecc_decoder_enable: bool = true,
};

/// Configuration for the concrete RA8 Code-MRAM ping-pong backend.
pub const Ra8CodeMramConfig = struct {
    /// Start address of the reserved bond persistence region (must be 32-byte aligned).
    base_addr: u32,
    /// Total reserved region bytes (must be `>= 2 * slot_pitch`).
    region_size: u32 = 2 * default_slot_pitch,
    /// Pitch between Slot A and Slot B (default 1 KiB).
    slot_pitch: u32 = default_slot_pitch,
    /// Code-MRAM security world (`0` = non-secure, `1` = secure).
    world: u8 = 1,
    /// Enforce RA8D2 Code-MRAM bounds `[0x0200_0000, 0x0210_0000)`.
    validate_code_mram_bounds: bool = true,
    flash_cfg: Ra8FlashCfg = .{},

    pub fn validate(self: Ra8CodeMramConfig) MramError!void {
        if (self.slot_pitch < min_slot_pitch) return error.RegionTooSmall;
        if ((self.slot_pitch % mram_page_bytes) != 0) return error.UnalignedAddress;
        if ((self.base_addr % mram_page_bytes) != 0) return error.UnalignedAddress;
        const needed: u64 = @as(u64, self.slot_pitch) * 2;
        if (@as(u64, self.region_size) < needed) return error.RegionTooSmall;
        const end_addr: u64 = @as(u64, self.base_addr) + @as(u64, self.region_size);
        if (end_addr > std.math.maxInt(u32)) return error.OutOfBounds;
        if (self.validate_code_mram_bounds) {
            if (self.base_addr < code_mram_start or end_addr > code_mram_end) {
                return error.OutOfBounds;
            }
        }
        if (self.world > 1) return error.InvalidConfig;
    }
};

/// Low-level RA8 Code-MRAM flash HAL hooks (defaults to `ra8_hal.abi` on silicon,
/// or injectable for host verification of page-chunking and window fencing).
pub const Ra8FlashHooks = struct {
    ctx: ?*anyopaque = null,
    open: *const fn (ctx: ?*anyopaque, cfg: *const Ra8FlashCfg) u16,
    set_window: *const fn (ctx: ?*anyopaque, low: usize, high: usize) u16,
    write_block: *const fn (ctx: ?*anyopaque, mram_addr: u32, src: [*]const u8, len: u32, world: u8) u16,
    erase_block: *const fn (ctx: ?*anyopaque, mram_addr: u32, world: u8) u16,
    read_mem: *const fn (ctx: ?*anyopaque, mram_addr: u32, dst: []u8) void,
};

/// Concrete RA8 Code-MRAM backend using 32-byte page programming and window fencing.
pub const Ra8CodeMramBackend = struct {
    cfg: Ra8CodeMramConfig,
    hooks: Ra8FlashHooks,

    pub fn initWithHooks(cfg: Ra8CodeMramConfig, hooks: Ra8FlashHooks) MramError!Ra8CodeMramBackend {
        try cfg.validate();
        return .{ .cfg = cfg, .hooks = hooks };
    }

    /// Construct a hardware-backed Code-MRAM backend bound directly to `ra8_hal.abi`.
    /// Call from workspace / freestanding targets where `ra8_hal` is linked.
    pub fn initHardware(cfg: Ra8CodeMramConfig) MramError!Ra8CodeMramBackend {
        try cfg.validate();
        return .{ .cfg = cfg, .hooks = defaultRa8HalHooks() };
    }

    /// Bind directly to `ra8_hal.abi` flash primitives and memory-mapped Code-MRAM reads.
    pub fn defaultRa8HalHooks() Ra8FlashHooks {
        const HalBridge = struct {
            fn openFn(_: ?*anyopaque, cfg: *const Ra8FlashCfg) u16 {
                return @import("ra8_hal").abi.ra8_flash_open(@ptrCast(@alignCast(cfg)));
            }
            fn setWindowFn(_: ?*anyopaque, low: usize, high: usize) u16 {
                return @import("ra8_hal").abi.ra8_flash_set_window(low, high);
            }
            fn writeBlockFn(_: ?*anyopaque, addr: u32, src: [*]const u8, len: u32, world: u8) u16 {
                return @import("ra8_hal").abi.ra8_flash_write_block(addr, src, len, world);
            }
            fn eraseBlockFn(_: ?*anyopaque, addr: u32, world: u8) u16 {
                return @import("ra8_hal").abi.ra8_flash_erase_block(addr, world);
            }
            fn readMemFn(_: ?*anyopaque, addr: u32, dst: []u8) void {
                if (comptime builtin.os.tag == .freestanding) {
                    const src: [*]const volatile u8 = @ptrFromInt(addr);
                    for (dst, 0..) |*b, i| b.* = src[i];
                } else {
                    @memset(dst, blank_byte);
                }
            }
        };
        return .{
            .ctx = null,
            .open = &HalBridge.openFn,
            .set_window = &HalBridge.setWindowFn,
            .write_block = &HalBridge.writeBlockFn,
            .erase_block = &HalBridge.eraseBlockFn,
            .read_mem = &HalBridge.readMemFn,
        };
    }

    pub fn storageBackend(self: *Ra8CodeMramBackend) StorageBackend {
        return .{
            .ctx = @ptrCast(self),
            .slot_pitch = self.cfg.slot_pitch,
            .read = &readFn,
            .write = &writeFn,
            .erase = &eraseFn,
        };
    }

    fn inRegion(self: *const Ra8CodeMramBackend, offset: u32, len: usize) bool {
        return (@as(u64, offset) + @as(u64, len)) <= @as(u64, self.cfg.region_size);
    }

    fn fenceFlash(self: *const Ra8CodeMramBackend) MramError!void {
        if (self.hooks.open(self.hooks.ctx, &self.cfg.flash_cfg) != 0) return error.WriteFailed;
        const low: usize = self.cfg.base_addr;
        const high: usize = self.cfg.base_addr + self.cfg.region_size;
        if (self.hooks.set_window(self.hooks.ctx, low, high) != 0) return error.WriteFailed;
    }

    fn readFn(ctx: ?*anyopaque, offset: u32, dst: []u8) MramError!void {
        const self: *const Ra8CodeMramBackend = @ptrCast(@alignCast(ctx orelse return error.InvalidConfig));
        if (!self.inRegion(offset, dst.len)) return error.OutOfBounds;
        self.hooks.read_mem(self.hooks.ctx, self.cfg.base_addr + offset, dst);
    }

    fn writeFn(ctx: ?*anyopaque, offset: u32, src: []const u8) MramError!void {
        const self: *const Ra8CodeMramBackend = @ptrCast(@alignCast(ctx orelse return error.InvalidConfig));
        if ((offset % mram_page_bytes) != 0) return error.UnalignedAddress;
        const padded_len = std.mem.alignForward(usize, src.len, mram_page_bytes);
        if (!self.inRegion(offset, padded_len)) return error.OutOfBounds;

        try self.fenceFlash();

        var page_buf: [mram_page_bytes]u8 = @splat(blank_byte);
        defer std.crypto.secureZero(u8, &page_buf);

        var done: usize = 0;
        while (done < src.len) {
            const take = @min(src.len - done, @as(usize, mram_page_bytes));
            @memset(&page_buf, blank_byte);
            @memcpy(page_buf[0..take], src[done .. done + take]);
            const addr: u32 = self.cfg.base_addr + offset + @as(u32, @intCast(done));
            if (self.hooks.write_block(self.hooks.ctx, addr, &page_buf, mram_page_bytes, self.cfg.world) != 0) {
                return error.WriteFailed;
            }
            done += take;
        }
    }

    fn eraseFn(ctx: ?*anyopaque, offset: u32, len: u32) MramError!void {
        const self: *const Ra8CodeMramBackend = @ptrCast(@alignCast(ctx orelse return error.InvalidConfig));
        if ((offset % mram_page_bytes) != 0 or (len % mram_page_bytes) != 0) return error.UnalignedAddress;
        if (!self.inRegion(offset, len)) return error.OutOfBounds;

        try self.fenceFlash();
        var done: u32 = 0;
        while (done < len) : (done += mram_page_bytes) {
            const addr: u32 = self.cfg.base_addr + offset + done;
            if (self.hooks.erase_block(self.hooks.ctx, addr, self.cfg.world) != 0) {
                return error.EraseFailed;
            }
        }
    }
};

/// Deterministic in-memory ping-pong MRAM/NOR backend with torn-write fault injection.
pub const MemoryBackend = struct {
    mem: [2 * default_slot_pitch]u8 = @splat(blank_byte),
    /// When set, simulates sudden power loss after programming `fail_after_bytes`
    /// bytes of the next `write()` call (leaving a torn partial image in MRAM).
    fail_after_bytes: ?usize = null,
    fail_next_erase: bool = false,
    read_count: u32 = 0,
    write_count: u32 = 0,
    erase_count: u32 = 0,

    pub fn storageBackend(self: *MemoryBackend) StorageBackend {
        return .{
            .ctx = @ptrCast(self),
            .slot_pitch = default_slot_pitch,
            .read = &readFn,
            .write = &writeFn,
            .erase = &eraseFn,
        };
    }

    pub fn corruptByte(self: *MemoryBackend, offset: usize, mask: u8) void {
        if (offset < self.mem.len) self.mem[offset] ^= mask;
    }

    fn from(ctx: ?*anyopaque) *MemoryBackend {
        return @ptrCast(@alignCast(ctx.?));
    }

    fn readFn(ctx: ?*anyopaque, offset: u32, dst: []u8) MramError!void {
        const self = from(ctx);
        if (@as(u64, offset) + @as(u64, dst.len) > self.mem.len) return error.OutOfBounds;
        @memcpy(dst, self.mem[offset .. offset + dst.len]);
        self.read_count +%= 1;
    }

    fn writeFn(ctx: ?*anyopaque, offset: u32, src: []const u8) MramError!void {
        const self = from(ctx);
        if (@as(u64, offset) + @as(u64, src.len) > self.mem.len) return error.OutOfBounds;
        self.write_count +%= 1;
        if (self.fail_after_bytes) |limit| {
            self.fail_after_bytes = null;
            const partial = @min(limit, src.len);
            if (partial > 0) {
                @memcpy(self.mem[offset .. offset + partial], src[0..partial]);
            }
            return error.WriteFailed;
        }
        @memcpy(self.mem[offset .. offset + src.len], src);
    }

    fn eraseFn(ctx: ?*anyopaque, offset: u32, len: u32) MramError!void {
        const self = from(ctx);
        if (@as(u64, offset) + @as(u64, len) > self.mem.len) return error.OutOfBounds;
        self.erase_count +%= 1;
        if (self.fail_next_erase) {
            self.fail_next_erase = false;
            return error.EraseFailed;
        }
        @memset(self.mem[offset .. offset + len], blank_byte);
    }
};

const ParsedHeader = struct {
    payload_len: u16,
    generation: u64,
};

fn isAllBlank(bytes: []const u8) bool {
    for (bytes) |b| {
        if (b != blank_byte) return false;
    }
    return true;
}

fn encodeRecord(generation: u64, payload: []const u8, out: *[max_record_len]u8) usize {
    std.debug.assert(generation > 0);
    std.debug.assert(payload.len <= max_payload_len);

    // 20-byte header
    @memcpy(out[0..4], &record_magic);
    out[4] = record_version;
    out[5] = 0;
    types.writeU16Le(out[6..8], @intCast(payload.len));
    std.mem.writeInt(u64, out[8..16], generation, .little);
    const hdr_crc = std.hash.Crc32.hash(out[0..16]);
    types.writeU32Le(out[16..20], hdr_crc);

    // Serialized BondStore payload
    const payload_end = header_len + payload.len;
    @memcpy(out[header_len..payload_end], payload);

    // 16-byte commit footer: [record_crc32(4)][commit_generation(8)]["CMIT"(4)]
    var hasher = std.hash.Crc32.init();
    hasher.update(out[0..payload_end]);
    var gen_le: [8]u8 = undefined;
    std.mem.writeInt(u64, &gen_le, generation, .little);
    hasher.update(&gen_le);
    const rec_crc = hasher.final();

    types.writeU32Le(out[payload_end .. payload_end + 4], rec_crc);
    @memcpy(out[payload_end + 4 .. payload_end + 12], &gen_le);
    @memcpy(out[payload_end + 12 .. payload_end + 16], &commit_magic);

    return payload_end + footer_len;
}

fn parseHeader(raw: *const [header_len]u8) ?ParsedHeader {
    if (!std.mem.eql(u8, raw[0..4], &record_magic)) return null;
    if (raw[4] != record_version) return null;
    const payload_len = types.readU16Le(raw[6..8]);
    if (payload_len == 0 or payload_len > max_payload_len) return null;
    const generation = std.mem.readInt(u64, raw[8..16], .little);
    if (generation == 0) return null;
    const expected_crc = types.readU32Le(raw[16..20]);
    if (std.hash.Crc32.hash(raw[0..16]) != expected_crc) return null;
    return .{
        .payload_len = payload_len,
        .generation = generation,
    };
}

fn validateRecord(raw: []const u8) ?ParsedHeader {
    if (raw.len < header_len + footer_len) return null;
    const hdr = parseHeader(raw[0..header_len]) orelse return null;
    const payload_end: usize = header_len + @as(usize, hdr.payload_len);
    const total_len: usize = payload_end + footer_len;
    if (raw.len < total_len) return null;

    if (!std.mem.eql(u8, raw[payload_end + 12 .. payload_end + 16], &commit_magic)) return null;
    const commit_gen = std.mem.readInt(u64, raw[payload_end + 4 ..][0..8], .little);
    if (commit_gen != hdr.generation) return null;

    var hasher = std.hash.Crc32.init();
    hasher.update(raw[0..payload_end]);
    hasher.update(raw[payload_end + 4 .. payload_end + 12]);
    const expected_crc = types.readU32Le(raw[payload_end .. payload_end + 4]);
    if (hasher.final() != expected_crc) return null;

    return hdr;
}

/// Zero-heap ping-pong persistent manager for `ra8_ble_host.bond_store.BondStore`.
pub const PersistentBondStore = struct {
    backend: StorageBackend,
    active_slot: ?Slot = null,
    generation: u64 = 0,

    pub fn init(backend: StorageBackend) MramError!PersistentBondStore {
        try backend.validate();
        return .{ .backend = backend };
    }

    fn inspectSingleSlot(self: *const PersistentBondStore, slot: Slot, scratch: *[max_record_len]u8) MramError!SlotState {
        const base = slot.offset(self.backend.slot_pitch);
        try self.backend.read(self.backend.ctx, base, scratch[0..header_len]);
        if (isAllBlank(scratch[0..header_len])) {
            return .empty;
        }
        const hdr = parseHeader(scratch[0..header_len]) orelse return .corrupt;
        const total_len: usize = header_len + @as(usize, hdr.payload_len) + footer_len;
        try self.backend.read(self.backend.ctx, base + @as(u32, header_len), scratch[header_len..total_len]);
        if (validateRecord(scratch[0..total_len]) == null) return .corrupt;

        // Also validate inner BondStore payload CRC-32 and schema before accepting slot.
        var probe = BondStore{};
        defer probe.clear();
        _ = probe.deserialize(scratch[header_len .. header_len + hdr.payload_len]) catch return .corrupt;

        return .{ .valid = .{
            .generation = hdr.generation,
            .payload_len = hdr.payload_len,
        } };
    }

    /// Inspect both ping-pong slots without mutating `active_slot` or RAM `BondStore`.
    pub fn inspectSlots(self: *const PersistentBondStore) MramError!SlotInspection {
        var scratch: [max_record_len]u8 = undefined;
        defer std.crypto.secureZero(u8, &scratch);
        return .{
            .slot_a = try self.inspectSingleSlot(.a, &scratch),
            .slot_b = try self.inspectSingleSlot(.b, &scratch),
        };
    }

    /// Load the newest valid bond table from MRAM/NOR into `store`.
    /// Automatically falls back to the intact sibling slot if the latest write was torn.
    pub fn load(self: *PersistentBondStore, store: *BondStore) MramError!LoadResult {
        var scratch: [max_record_len]u8 = undefined;
        defer std.crypto.secureZero(u8, &scratch);

        const state_a = try self.inspectSingleSlot(.a, &scratch);
        const state_b = try self.inspectSingleSlot(.b, &scratch);

        var chosen: ?struct { slot: Slot, generation: u64, payload_len: u16, fallback: bool } = null;
        switch (state_a) {
            .valid => |va| switch (state_b) {
                .valid => |vb| {
                    if (vb.generation > va.generation) {
                        chosen = .{ .slot = .b, .generation = vb.generation, .payload_len = vb.payload_len, .fallback = false };
                    } else {
                        chosen = .{ .slot = .a, .generation = va.generation, .payload_len = va.payload_len, .fallback = false };
                    }
                },
                .corrupt => {
                    chosen = .{ .slot = .a, .generation = va.generation, .payload_len = va.payload_len, .fallback = true };
                },
                .empty => {
                    chosen = .{ .slot = .a, .generation = va.generation, .payload_len = va.payload_len, .fallback = false };
                },
            },
            .corrupt => switch (state_b) {
                .valid => |vb| {
                    chosen = .{ .slot = .b, .generation = vb.generation, .payload_len = vb.payload_len, .fallback = true };
                },
                .corrupt, .empty => {},
            },
            .empty => switch (state_b) {
                .valid => |vb| {
                    chosen = .{ .slot = .b, .generation = vb.generation, .payload_len = vb.payload_len, .fallback = false };
                },
                .corrupt, .empty => {},
            },
        }

        const sel = chosen orelse {
            store.clear();
            self.active_slot = null;
            self.generation = 0;
            if (state_a == .empty and state_b == .empty) return .empty;
            return .all_corrupt;
        };

        const base = sel.slot.offset(self.backend.slot_pitch);
        const total_len: usize = header_len + @as(usize, sel.payload_len) + footer_len;
        try self.backend.read(self.backend.ctx, base, scratch[0..total_len]);
        if (validateRecord(scratch[0..total_len]) == null) return error.DeserializeFailed;
        const bond_count = store.deserialize(scratch[header_len .. header_len + sel.payload_len]) catch {
            return error.DeserializeFailed;
        };

        self.active_slot = sel.slot;
        self.generation = sel.generation;
        return .{ .loaded = .{
            .slot = sel.slot,
            .generation = sel.generation,
            .bond_count = bond_count,
            .fallback_used = sel.fallback,
        } };
    }

    /// Persist `store` atomically into the inactive ping-pong slot with `generation + 1`,
    /// then read-back verify before advancing `active_slot` and `generation`.
    pub fn save(self: *PersistentBondStore, store: *const BondStore) MramError!SaveResult {
        var payload_buf: [max_payload_len]u8 = undefined;
        defer std.crypto.secureZero(u8, &payload_buf);

        var record_buf: [max_record_len]u8 = undefined;
        defer std.crypto.secureZero(u8, &record_buf);

        var verify_buf: [max_record_len]u8 = undefined;
        defer std.crypto.secureZero(u8, &verify_buf);

        const payload = store.serialize(&payload_buf) catch return error.SerializeFailed;
        const next_slot: Slot = if (self.active_slot) |s| s.other() else .a;
        const next_gen: u64 = self.generation + 1;
        const total_len = encodeRecord(next_gen, payload, &record_buf);
        const target_offset = next_slot.offset(self.backend.slot_pitch);

        if (self.backend.erase) |erase_fn| {
            try erase_fn(self.backend.ctx, target_offset, self.backend.slot_pitch);
        }
        try self.backend.write(self.backend.ctx, target_offset, record_buf[0..total_len]);

        // Read-back verification ensures the new slot is 100% intact before flipping active_slot.
        try self.backend.read(self.backend.ctx, target_offset, verify_buf[0..total_len]);
        if (!std.mem.eql(u8, record_buf[0..total_len], verify_buf[0..total_len])) {
            return error.VerifyFailed;
        }
        if (validateRecord(verify_buf[0..total_len]) == null) {
            return error.VerifyFailed;
        }

        self.active_slot = next_slot;
        self.generation = next_gen;
        return .{
            .slot = next_slot,
            .generation = next_gen,
            .bytes_written = total_len,
        };
    }

    /// Erase both ping-pong slots (securely wiping persisted keys) and optionally clear RAM `store`.
    pub fn wipe(self: *PersistentBondStore, store: ?*BondStore) MramError!void {
        if (store) |s| s.clear();
        if (self.backend.erase) |erase_fn| {
            try erase_fn(self.backend.ctx, Slot.a.offset(self.backend.slot_pitch), self.backend.slot_pitch);
            try erase_fn(self.backend.ctx, Slot.b.offset(self.backend.slot_pitch), self.backend.slot_pitch);
        } else {
            var blank_hdr: [mram_page_bytes]u8 = @splat(blank_byte);
            try self.backend.write(self.backend.ctx, Slot.a.offset(self.backend.slot_pitch), &blank_hdr);
            try self.backend.write(self.backend.ctx, Slot.b.offset(self.backend.slot_pitch), &blank_hdr);
        }
        self.active_slot = null;
        self.generation = 0;
    }
};

// =============================================================================
// Deterministic Host Unit Tests
// =============================================================================

fn seedSampleBond(store: *BondStore, byte_seed: u8) void {
    const addr = types.BdAddr{ .bytes = .{ byte_seed, 0x22, 0x33, 0x44, 0x55, 0x66 } };
    const id_addr = types.BdAddr{ .bytes = .{ 0xA0, 0xB0, 0xC0, 0xD0, 0xE0, byte_seed } };
    const ltk: [16]u8 = @splat(byte_seed);
    const irk: [16]u8 = @splat(byte_seed ^ 0x5A);
    const csrk: [16]u8 = @splat(byte_seed ^ 0xA5);

    store.put(.public, addr, ltk, .lesc_authenticated);
    _ = store.setPeerIrk(.public, addr, irk);
    _ = store.setPeerIdentityAddr(.public, addr, .public, id_addr);
    _ = store.setPeerCsrk(.public, addr, csrk);
    const entry = store.findMut(.public, addr).?;
    _ = entry.checkAndAdvancePeerSignCounter(@as(u32, byte_seed) + 10);
    _ = entry.nextLocalSignCounter();
}

test "PersistentBondStore virgin load, save/reload round-trip, ping-pong alternation, and wipe" {
    const testing = std.testing;

    var mem = MemoryBackend{};
    var pstore = try PersistentBondStore.init(mem.storageBackend());
    var bonds = BondStore{};

    // Virgin erased MRAM reports .empty.
    try testing.expectEqual(LoadResult.empty, try pstore.load(&bonds));
    try testing.expectEqual(@as(usize, 0), bonds.count());

    // Save generation 1 -> Slot A.
    seedSampleBond(&bonds, 0x11);
    const s1 = try pstore.save(&bonds);
    try testing.expectEqual(Slot.a, s1.slot);
    try testing.expectEqual(@as(u64, 1), s1.generation);

    // Save generation 2 -> Slot B with second bond added.
    seedSampleBond(&bonds, 0x22);
    const s2 = try pstore.save(&bonds);
    try testing.expectEqual(Slot.b, s2.slot);
    try testing.expectEqual(@as(u64, 2), s2.generation);

    // Save generation 3 -> Slot A again (ping-pong).
    seedSampleBond(&bonds, 0x33);
    const s3 = try pstore.save(&bonds);
    try testing.expectEqual(Slot.a, s3.slot);
    try testing.expectEqual(@as(u64, 3), s3.generation);

    // Cold reboot into fresh PersistentBondStore + fresh BondStore picks Slot A gen 3.
    var pstore_reboot = try PersistentBondStore.init(mem.storageBackend());
    var restored = BondStore{};
    switch (try pstore_reboot.load(&restored)) {
        .loaded => |info| {
            try testing.expectEqual(Slot.a, info.slot);
            try testing.expectEqual(@as(u64, 3), info.generation);
            try testing.expectEqual(@as(usize, 3), info.bond_count);
            try testing.expect(!info.fallback_used);
        },
        else => return error.TestUnexpectedResult,
    }
    const addr3 = types.BdAddr{ .bytes = .{ 0x33, 0x22, 0x33, 0x44, 0x55, 0x66 } };
    const got3 = restored.find(.public, addr3).?;
    try testing.expectEqual(@as(u8, 0x33), got3.ltk_le[0]);
    try testing.expectEqual(@as(u32, 0x33 + 10), got3.peer_sign_counter);
    try testing.expectEqual(@as(u32, 1), got3.local_sign_counter);

    // Wipe erases both slots and clears RAM store.
    try pstore_reboot.wipe(&restored);
    try testing.expectEqual(@as(usize, 0), restored.count());
    try testing.expectEqual(LoadResult.empty, try pstore_reboot.load(&restored));
}

test "PersistentBondStore survives torn-write power loss at EVERY byte boundary" {
    const testing = std.testing;

    var base_bonds = BondStore{};
    seedSampleBond(&base_bonds, 0x41);

    var updated_bonds = base_bonds;
    seedSampleBond(&updated_bonds, 0x42);

    // Determine exact serialized record length for updated_bonds.
    var probe_mem = MemoryBackend{};
    var probe_ps = try PersistentBondStore.init(probe_mem.storageBackend());
    const probe_res = try probe_ps.save(&updated_bonds);
    const rec_len = probe_res.bytes_written;

    // Sweep every single torn-write cut point from 0 bytes to rec_len - 1 bytes!
    var cut: usize = 0;
    while (cut < rec_len) : (cut += 1) {
        var mem = MemoryBackend{};
        var ps = try PersistentBondStore.init(mem.storageBackend());
        const good = try ps.save(&base_bonds);
        try testing.expectEqual(Slot.a, good.slot);
        try testing.expectEqual(@as(u64, 1), good.generation);

        // Inject power loss after `cut` bytes when committing generation 2 to Slot B.
        mem.fail_after_bytes = cut;
        try testing.expectError(error.WriteFailed, ps.save(&updated_bonds));

        // Active state in RAM must not have advanced.
        try testing.expectEqual(@as(?Slot, .a), ps.active_slot);
        try testing.expectEqual(@as(u64, 1), ps.generation);

        // Simulate cold reboot: must recover generation 1 cleanly from Slot A!
        var reboot_ps = try PersistentBondStore.init(mem.storageBackend());
        var recovered = BondStore{};
        switch (try reboot_ps.load(&recovered)) {
            .loaded => |info| {
                try testing.expectEqual(Slot.a, info.slot);
                try testing.expectEqual(@as(u64, 1), info.generation);
                try testing.expectEqual(@as(usize, 1), info.bond_count);
                if (cut > 0) {
                    try testing.expect(info.fallback_used);
                }
            },
            else => return error.TestUnexpectedResult,
        }
        const addr1 = types.BdAddr{ .bytes = .{ 0x41, 0x22, 0x33, 0x44, 0x55, 0x66 } };
        const addr2 = types.BdAddr{ .bytes = .{ 0x42, 0x22, 0x33, 0x44, 0x55, 0x66 } };
        try testing.expect(recovered.find(.public, addr1) != null);
        try testing.expect(recovered.find(.public, addr2) == null);

        // Subsequent clean save after recovery succeeds into Slot B as generation 2!
        const s2 = try reboot_ps.save(&updated_bonds);
        try testing.expectEqual(Slot.b, s2.slot);
        try testing.expectEqual(@as(u64, 2), s2.generation);
    }
}

test "PersistentBondStore detects bit flips in header, payload, and commit footer with safe fallback" {
    const testing = std.testing;

    var mem = MemoryBackend{};
    var ps = try PersistentBondStore.init(mem.storageBackend());
    var bonds = BondStore{};

    seedSampleBond(&bonds, 0x71);
    _ = try ps.save(&bonds); // Slot A, gen 1

    seedSampleBond(&bonds, 0x72);
    const s2 = try ps.save(&bonds); // Slot B, gen 2
    const slot_b_off: usize = default_slot_pitch;

    // 1) Flip a bit inside Slot B's payload -> falls back to Slot A gen 1.
    mem.corruptByte(slot_b_off + header_len + 12, 0x04);
    var r1 = BondStore{};
    switch (try ps.load(&r1)) {
        .loaded => |info| {
            try testing.expectEqual(Slot.a, info.slot);
            try testing.expectEqual(@as(u64, 1), info.generation);
            try testing.expect(info.fallback_used);
        },
        else => return error.TestUnexpectedResult,
    }
    // Repair payload bit, then corrupt Slot B's trailing commit magic -> still falls back to Slot A.
    mem.corruptByte(slot_b_off + header_len + 12, 0x04);
    mem.corruptByte(slot_b_off + s2.bytes_written - 1, 0x80);
    switch (try ps.load(&r1)) {
        .loaded => |info| {
            try testing.expectEqual(Slot.a, info.slot);
            try testing.expectEqual(@as(u64, 1), info.generation);
            try testing.expect(info.fallback_used);
        },
        else => return error.TestUnexpectedResult,
    }

    // 2) Corrupt Slot A header too -> .all_corrupt, RAM store safely cleared.
    mem.corruptByte(0, 0x01);
    try testing.expectEqual(LoadResult.all_corrupt, try ps.load(&r1));
    try testing.expectEqual(@as(usize, 0), r1.count());
}

test "Ra8CodeMramBackend enforces bounds, alignment, window fencing, and 32-byte page chunking" {
    const testing = std.testing;

    // Reject unaligned base address, too-small region, and out-of-Code-MRAM range.
    try testing.expectError(error.UnalignedAddress, Ra8CodeMramConfig.validate(.{
        .base_addr = 0x020F_E010,
    }));
    try testing.expectError(error.RegionTooSmall, Ra8CodeMramConfig.validate(.{
        .base_addr = 0x020F_E000,
        .region_size = 1024,
    }));
    try testing.expectError(error.OutOfBounds, Ra8CodeMramConfig.validate(.{
        .base_addr = 0x020F_FC00,
        .region_size = 2048,
    }));

    // Verify exact 32-byte page programming and window fencing through mock flash hooks.
    const MockFlash = struct {
        const base: u32 = 0x020F_D000;
        const size: u32 = 2 * default_slot_pitch;
        storage: [size]u8 = @splat(blank_byte),
        open_calls: u32 = 0,
        window_low: usize = 0,
        window_high: usize = 0,
        write_blocks: u32 = 0,
        erase_blocks: u32 = 0,

        fn hooks(self: *@This()) Ra8FlashHooks {
            return .{
                .ctx = @ptrCast(self),
                .open = &openFn,
                .set_window = &setWinFn,
                .write_block = &writeFn,
                .erase_block = &eraseFn,
                .read_mem = &readFn,
            };
        }
        fn from(ctx: ?*anyopaque) *@This() {
            return @ptrCast(@alignCast(ctx.?));
        }
        fn openFn(ctx: ?*anyopaque, _: *const Ra8FlashCfg) u16 {
            from(ctx).open_calls += 1;
            return 0;
        }
        fn setWinFn(ctx: ?*anyopaque, low: usize, high: usize) u16 {
            const m = from(ctx);
            m.window_low = low;
            m.window_high = high;
            return 0;
        }
        fn writeFn(ctx: ?*anyopaque, addr: u32, src: [*]const u8, len: u32, _: u8) u16 {
            const m = from(ctx);
            if (len != mram_page_bytes) return 1;
            if (addr < m.window_low or addr + len > m.window_high) return 2;
            const off = addr - base;
            @memcpy(m.storage[off .. off + len], src[0..len]);
            m.write_blocks += 1;
            return 0;
        }
        fn eraseFn(ctx: ?*anyopaque, addr: u32, _: u8) u16 {
            const m = from(ctx);
            if (addr < m.window_low or addr + mram_page_bytes > m.window_high) return 2;
            const off = addr - base;
            @memset(m.storage[off .. off + mram_page_bytes], blank_byte);
            m.erase_blocks += 1;
            return 0;
        }
        fn readFn(ctx: ?*anyopaque, addr: u32, dst: []u8) void {
            const m = from(ctx);
            const off = addr - base;
            @memcpy(dst, m.storage[off .. off + dst.len]);
        }
    };

    var mf = MockFlash{};
    var mram = try Ra8CodeMramBackend.initWithHooks(.{
        .base_addr = MockFlash.base,
        .region_size = MockFlash.size,
    }, mf.hooks());

    var pstore = try PersistentBondStore.init(mram.storageBackend());
    var bonds = BondStore{};
    seedSampleBond(&bonds, 0x99);
    const saved = try pstore.save(&bonds);
    try testing.expectEqual(Slot.a, saved.slot);
    try testing.expectEqual(@as(usize, MockFlash.base), mf.window_low);
    try testing.expectEqual(@as(usize, MockFlash.base + MockFlash.size), mf.window_high);
    try testing.expect(mf.write_blocks > 0);
    try testing.expectEqual(@as(u32, default_slot_pitch / mram_page_bytes), mf.erase_blocks);

    var reloaded = BondStore{};
    switch (try pstore.load(&reloaded)) {
        .loaded => |info| {
            try testing.expectEqual(@as(usize, 1), info.bond_count);
            try testing.expectEqual(@as(u64, 1), info.generation);
        },
        else => return error.TestUnexpectedResult,
    }
}
