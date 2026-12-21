//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `.ra8app` package installer, uninstaller, and atomic dual-slot (A/B) manager
//! over a storage vtable (`RA8FW-1805`). Includes zero-heap USB MSC drop-in
//! framing and Wi-Fi HTTP upload framing (`Content-Length` and chunked).
//!
//! Power-fail safety:
//! - Metadata lives in ping-pong journal sectors (`meta_a`, `meta_b`) protected
//!   by magic, monotonic `generation`, and Castagnoli CRC32C.
//! - Upgrades always erase and write the INACTIVE bank first, read back and
//!   verify SHA-256, and only then commit the alternate metadata page.
//! - New installs start in `pending_confirm` state and can atomically `rollback`
//!   to the previous bank if the upgraded app crashes before confirmation.
//!
//! Pure freestanding Zig, zero heap allocation.

const std = @import("std");
const pkg = @import("package_v3.zig");

const Sha256 = std.crypto.hash.sha2.Sha256;
const Crc32c = std.hash.crc.@"CRC-32/ISCSI";

/// Storage backend errors.
pub const StorageError = error{
    OutOfBounds,
    UnalignedErase,
    IoFailed,
    PowerCutInjected,
};

/// Abstract block/flash storage vtable.
pub const StorageBackend = struct {
    ctx: *anyopaque,
    read: *const fn (ctx: *anyopaque, offset: u32, out: []u8) StorageError!void,
    write: *const fn (ctx: *anyopaque, offset: u32, data: []const u8) StorageError!void,
    erase_sector: *const fn (ctx: *anyopaque, offset: u32, len: u32) StorageError!void,
    sync: *const fn (ctx: *anyopaque) StorageError!void,
    capacity: u32,
    sector_size: u32,
};

/// Installer and transport framing errors.
pub const InstallError = StorageError || pkg.Error || error{
    InvalidLayout,
    NoFreeSlot,
    ImageTooLarge,
    NotFound,
    NoRollbackAvailable,
    CorruptReadback,
    FramingError,
    UnsupportedMethod,
    WrongEndpoint,
    PayloadTooLarge,
    IncompleteUpload,
    DigestHeaderMismatch,
};

/// Lifecycle state of one physical bank (A or B).
pub const BankState = enum(u8) {
    empty = 0,
    valid = 1,
    quarantined = 2,
};

/// Persistent descriptor for one physical flash bank.
pub const BankDesc = extern struct {
    state: u8 = @backingInt(BankState.empty),
    _pad: [3]u8 = @splat(0),
    image_len: u32 = 0,
    abi_major: u16 = 0,
    abi_minor: u16 = 0,
    ver_major: u16 = 0,
    ver_minor: u16 = 0,
    ver_patch: u16 = 0,
    _pad2: u16 = 0,
    capabilities: u64 = 0,
    image_sha256: [32]u8 = @splat(0),
};

/// Persistent descriptor for one installed app's A/B slot pair.
pub const AppSlotRecord = extern struct {
    occupied: u8 = 0,
    active_bank: u8 = 0, // 0 = A, 1 = B
    pending_confirm: u8 = 0,
    _pad: u8 = 0,
    app_id: [32]u8 = @splat(0),
    banks: [2]BankDesc = .{ .{}, .{} },

    pub fn appIdSlice(self: *const AppSlotRecord) []const u8 {
        return std.mem.sliceTo(&self.app_id, 0);
    }
};

/// Journal header magic `"R8SM"`.
pub const journal_magic: u32 = 0x5238_534D;
pub const journal_version: u16 = 1;

/// Physical flash layout parameters.
pub const Layout = struct {
    sector_size: u32 = 4096,
    slot_bytes: u32 = 16 * 1024,

    pub fn metaAOffset(self: Layout) u32 {
        _ = self;
        return 0;
    }

    pub fn metaBOffset(self: Layout) u32 {
        return self.sector_size;
    }

    pub fn bankOffset(self: Layout, app_slot: usize, bank: u8) u32 {
        const base = self.sector_size * 2;
        const pair_stride = self.slot_bytes * 2;
        return base + @as(u32, @intCast(app_slot)) * pair_stride + @as(u32, bank) * self.slot_bytes;
    }

    pub fn totalRequiredBytes(self: Layout, max_apps: usize) u32 {
        return self.sector_size * 2 + @as(u32, @intCast(max_apps)) * self.slot_bytes * 2;
    }
};

/// Result of installing or upgrading an app.
pub const InstallResult = struct {
    slot_index: u16,
    bank: u8,
    upgraded: bool,
    manifest: pkg.NormalizedManifest,
};

/// Atomic dual-slot (A/B) installer over `StorageBackend`.
pub fn DualSlotInstaller(comptime max_apps: usize, comptime max_image_bytes: usize) type {
    comptime {
        std.debug.assert(max_apps > 0 and max_apps <= 16);
        std.debug.assert(max_image_bytes >= pkg.Format.header_bytes_v3);
    }

    const Journal = extern struct {
        magic: u32 = journal_magic,
        version: u16 = journal_version,
        max_entries: u16 = @intCast(max_apps),
        generation: u32 = 0,
        crc32c: u32 = 0,
        entries: [max_apps]AppSlotRecord = @splat(.{}),

        fn computeCrc(self: *const @This()) u32 {
            var copy = self.*;
            copy.crc32c = 0;
            return Crc32c.hash(std.mem.asBytes(&copy));
        }

        fn isValid(self: *const @This()) bool {
            if (self.magic != journal_magic) return false;
            if (self.version != journal_version) return false;
            if (self.max_entries != max_apps) return false;
            return self.crc32c == self.computeCrc();
        }
    };

    return struct {
        const Self = @This();
        pub const journal_bytes: usize = @sizeOf(Journal);

        storage: StorageBackend,
        layout: Layout,
        policy: pkg.AdmissionPolicy,
        journal: Journal = .{},
        /// Which metadata sector currently holds `self.journal` (0 = A, 1 = B).
        active_meta_page: u8 = 0,
        /// Scratch buffer used for readback SHA-256 verification.
        verify_buf: [max_image_bytes]u8 = undefined,

        pub fn init(storage: StorageBackend, layout: Layout, policy: pkg.AdmissionPolicy) InstallError!Self {
            if (layout.sector_size == 0 or layout.slot_bytes == 0) return InstallError.InvalidLayout;
            if (layout.slot_bytes % layout.sector_size != 0) return InstallError.InvalidLayout;
            if (@sizeOf(Journal) > layout.sector_size) return InstallError.InvalidLayout;
            if (layout.slot_bytes > max_image_bytes) return InstallError.InvalidLayout;
            if (storage.capacity < layout.totalRequiredBytes(max_apps)) return InstallError.InvalidLayout;

            var self: Self = .{
                .storage = storage,
                .layout = layout,
                .policy = policy,
            };
            try self.recover();
            return self;
        }

        /// Recover latest valid metadata journal from ping-pong sectors A/B.
        pub fn recover(self: *Self) InstallError!void {
            var ja: Journal = .{};
            var jb: Journal = .{};
            const a_ok = self.readJournal(self.layout.metaAOffset(), &ja);
            const b_ok = self.readJournal(self.layout.metaBOffset(), &jb);

            if (a_ok and b_ok) {
                if (jb.generation >= ja.generation) {
                    self.journal = jb;
                    self.active_meta_page = 1;
                } else {
                    self.journal = ja;
                    self.active_meta_page = 0;
                }
            } else if (a_ok) {
                self.journal = ja;
                self.active_meta_page = 0;
            } else if (b_ok) {
                self.journal = jb;
                self.active_meta_page = 1;
            } else {
                self.journal = .{};
                self.active_meta_page = 0;
            }
        }

        /// Verify and atomically install or upgrade a signed `.ra8app` image.
        pub fn installImage(self: *Self, image: []const u8) InstallError!InstallResult {
            if (image.len > self.layout.slot_bytes or image.len > max_image_bytes) {
                return InstallError.ImageTooLarge;
            }
            const manifest = try pkg.verify(self.policy, image);
            const app_id = manifest.appIdSlice();

            var target_idx: ?usize = null;
            var free_idx: ?usize = null;
            var upgraded = false;
            for (&self.journal.entries, 0..) |*rec, idx| {
                if (rec.occupied != 0) {
                    if (std.mem.eql(u8, rec.appIdSlice(), app_id)) {
                        target_idx = idx;
                        upgraded = true;
                        break;
                    }
                } else if (free_idx == null) {
                    free_idx = idx;
                }
            }

            const slot_idx = target_idx orelse free_idx orelse return InstallError.NoFreeSlot;
            const rec = &self.journal.entries[slot_idx];
            const target_bank: u8 = if (upgraded) (1 - rec.active_bank) else 0;
            const offset = self.layout.bankOffset(slot_idx, target_bank);

            // Stage to inactive bank first — active bank remains untouched on power loss.
            try self.storage.erase_sector(self.storage.ctx, offset, self.layout.slot_bytes);
            try self.storage.write(self.storage.ctx, offset, image);
            try self.storage.sync(self.storage.ctx);

            // Read back and verify full-image SHA-256 before flipping metadata.
            var expected_hash: [32]u8 = undefined;
            Sha256.hash(image, &expected_hash, .{});
            try self.storage.read(self.storage.ctx, offset, self.verify_buf[0..image.len]);
            var readback_hash: [32]u8 = undefined;
            Sha256.hash(self.verify_buf[0..image.len], &readback_hash, .{});
            if (!std.mem.eql(u8, &expected_hash, &readback_hash)) {
                return InstallError.CorruptReadback;
            }

            // Prepare updated journal in memory and commit to alternate metadata sector.
            var next_journal = self.journal;
            var next_rec = &next_journal.entries[slot_idx];
            next_rec.occupied = 1;
            next_rec.active_bank = target_bank;
            next_rec.pending_confirm = 1;
            next_rec.app_id = manifest.app_id;
            next_rec.banks[target_bank] = .{
                .state = @backingInt(BankState.valid),
                .image_len = @intCast(image.len),
                .abi_major = manifest.abi_major,
                .abi_minor = manifest.abi_minor,
                .ver_major = manifest.app_version_major,
                .ver_minor = manifest.app_version_minor,
                .ver_patch = manifest.app_version_patch,
                .capabilities = manifest.capability_mask,
                .image_sha256 = expected_hash,
            };

            try self.commitJournal(&next_journal);

            return .{
                .slot_index = @intCast(slot_idx),
                .bank = target_bank,
                .upgraded = upgraded,
                .manifest = manifest,
            };
        }

        /// Confirm a `pending_confirm` app after healthy startup.
        pub fn confirmActive(self: *Self, app_id: []const u8) InstallError!void {
            const idx = self.findById(app_id) orelse return InstallError.NotFound;
            var next_journal = self.journal;
            next_journal.entries[idx].pending_confirm = 0;
            try self.commitJournal(&next_journal);
        }

        /// Atomically roll back to the inactive bank (e.g., if a pending upgrade crashes).
        pub fn rollback(self: *Self, app_id: []const u8) InstallError!u8 {
            const idx = self.findById(app_id) orelse return InstallError.NotFound;
            const cur_rec = &self.journal.entries[idx];
            const prev_bank: u8 = 1 - cur_rec.active_bank;
            if (cur_rec.banks[prev_bank].state != @backingInt(BankState.valid) or
                cur_rec.banks[prev_bank].image_len == 0)
            {
                return InstallError.NoRollbackAvailable;
            }

            var next_journal = self.journal;
            next_journal.entries[idx].banks[cur_rec.active_bank].state = @backingInt(BankState.quarantined);
            next_journal.entries[idx].active_bank = prev_bank;
            next_journal.entries[idx].pending_confirm = 0;
            try self.commitJournal(&next_journal);
            return prev_bank;
        }

        /// Uninstall an app: commit metadata removal first, then erase both banks.
        pub fn uninstall(self: *Self, app_id: []const u8) InstallError!void {
            const idx = self.findById(app_id) orelse return InstallError.NotFound;
            var next_journal = self.journal;
            next_journal.entries[idx] = .{};
            try self.commitJournal(&next_journal);

            try self.storage.erase_sector(self.storage.ctx, self.layout.bankOffset(idx, 0), self.layout.slot_bytes);
            try self.storage.erase_sector(self.storage.ctx, self.layout.bankOffset(idx, 1), self.layout.slot_bytes);
            try self.storage.sync(self.storage.ctx);
        }

        /// Load and re-verify the active bank of `app_id` into `out_buf`.
        pub fn loadActiveImage(self: *const Self, app_id: []const u8, out_buf: []u8) InstallError!struct {
            bytes: []u8,
            manifest: pkg.NormalizedManifest,
        } {
            const idx = self.findById(app_id) orelse return InstallError.NotFound;
            const rec = &self.journal.entries[idx];
            const bank = rec.banks[rec.active_bank];
            if (bank.state != @backingInt(BankState.valid)) return InstallError.NotFound;
            if (bank.image_len > out_buf.len) return InstallError.BufferTooSmall;

            const offset = self.layout.bankOffset(idx, rec.active_bank);
            try self.storage.read(self.storage.ctx, offset, out_buf[0..bank.image_len]);
            var digest: [32]u8 = undefined;
            Sha256.hash(out_buf[0..bank.image_len], &digest, .{});
            if (!std.mem.eql(u8, &digest, &bank.image_sha256)) return InstallError.CorruptReadback;

            const manifest = try pkg.verify(self.policy, out_buf[0..bank.image_len]);
            return .{ .bytes = out_buf[0..bank.image_len], .manifest = manifest };
        }

        pub fn getRecord(self: *const Self, app_id: []const u8) ?AppSlotRecord {
            const idx = self.findById(app_id) orelse return null;
            return self.journal.entries[idx];
        }

        pub fn installedCount(self: *const Self) usize {
            var n: usize = 0;
            for (self.journal.entries) |rec| {
                if (rec.occupied != 0) n += 1;
            }
            return n;
        }

        fn findById(self: *const Self, app_id: []const u8) ?usize {
            for (&self.journal.entries, 0..) |*rec, idx| {
                if (rec.occupied != 0 and std.mem.eql(u8, rec.appIdSlice(), app_id)) return idx;
            }
            return null;
        }

        fn readJournal(self: *const Self, offset: u32, out: *Journal) bool {
            var raw: [@sizeOf(Journal)]u8 = undefined;
            self.storage.read(self.storage.ctx, offset, &raw) catch return false;
            @memcpy(std.mem.asBytes(out), &raw);
            return out.isValid();
        }

        fn commitJournal(self: *Self, next: *Journal) InstallError!void {
            const next_page: u8 = 1 - self.active_meta_page;
            const offset = if (next_page == 0) self.layout.metaAOffset() else self.layout.metaBOffset();
            next.magic = journal_magic;
            next.version = journal_version;
            next.max_entries = @intCast(max_apps);
            next.generation = self.journal.generation + 1;
            next.crc32c = next.computeCrc();

            try self.storage.erase_sector(self.storage.ctx, offset, self.layout.sector_size);
            try self.storage.write(self.storage.ctx, offset, std.mem.asBytes(next));
            try self.storage.sync(self.storage.ctx);

            self.journal = next.*;
            self.active_meta_page = next_page;
        }
    };
}

/// USB MSC drop-in sector uploader: streams 512B sectors (or arbitrary chunks)
/// of a `.ra8app` file, validates header bounds early, and commits atomically.
pub fn MscUploadSession(comptime max_image_bytes: usize) type {
    return struct {
        const Self = @This();
        pub const sector_bytes: usize = 512;

        buf: [max_image_bytes]u8 = undefined,
        written: usize = 0,
        expected_len: ?usize = null,
        header_checked: bool = false,

        pub fn reset(self: *Self) void {
            self.written = 0;
            self.expected_len = null;
            self.header_checked = false;
        }

        /// Feed a sector or byte chunk from USB MSC write handler.
        /// Returns true once the complete declared `.ra8app` payload has arrived.
        pub fn feedBytes(self: *Self, chunk: []const u8) InstallError!bool {
            if (chunk.len == 0) return self.isComplete();
            const remaining_cap = max_image_bytes - self.written;
            const copy_len = if (self.expected_len) |exp|
                @min(chunk.len, exp - self.written)
            else
                chunk.len;
            if (copy_len > remaining_cap) return InstallError.PayloadTooLarge;

            @memcpy(self.buf[self.written..][0..copy_len], chunk[0..copy_len]);
            self.written += copy_len;

            if (!self.header_checked and self.written >= pkg.Format.header_bytes_v3) {
                const magic = std.mem.readInt(u32, self.buf[0..4], .little);
                if (magic != pkg.Format.magic) return InstallError.InvalidMagic;
                const ver = std.mem.readInt(u32, self.buf[4..8], .little);
                const total = switch (ver) {
                    pkg.Format.version_v3 => blk: {
                        var h: pkg.HeaderV3 = undefined;
                        @memcpy(std.mem.asBytes(&h), self.buf[0..pkg.Format.header_bytes_v3]);
                        break :blk h.imageLenChecked() orelse return InstallError.PayloadTooLarge;
                    },
                    else => return InstallError.UnsupportedFormat,
                };
                if (total < pkg.Format.header_bytes_v3 or total > max_image_bytes) return InstallError.PayloadTooLarge;
                self.expected_len = total;
                self.header_checked = true;
                if (self.written > total) self.written = total;
            }

            return self.isComplete();
        }

        pub fn isComplete(self: *const Self) bool {
            const exp = self.expected_len orelse return false;
            return self.written >= exp;
        }

        pub fn commit(self: *const Self, installer: anytype) InstallError!InstallResult {
            const exp = self.expected_len orelse return InstallError.IncompleteUpload;
            if (self.written < exp) return InstallError.IncompleteUpload;
            return installer.installImage(self.buf[0..exp]);
        }
    };
}

/// HTTP response status codes produced by `HttpUploadSession`.
pub const HttpStatus = enum(u16) {
    ok = 200,
    bad_request = 400,
    forbidden = 403,
    not_found = 404,
    method_not_allowed = 405,
    payload_too_large = 413,
    insufficient_storage = 507,
};

/// Zero-heap Wi-Fi HTTP/1.1 `.ra8app` upload framing parser (`POST /api/v1/apps/install`).
/// Supports both `Content-Length` and `Transfer-Encoding: chunked` across arbitrary TCP splits.
pub fn HttpUploadSession(comptime max_image_bytes: usize) type {
    return struct {
        const Self = @This();
        const max_hdr_bytes: usize = 1024;

        const Phase = enum { headers, body_fixed, body_chunk_size, body_chunk_data, body_chunk_crlf, done };

        phase: Phase = .headers,
        hdr_buf: [max_hdr_bytes]u8 = undefined,
        hdr_len: usize = 0,
        body_buf: [max_image_bytes]u8 = undefined,
        body_len: usize = 0,
        content_length: ?usize = null,
        is_chunked: bool = false,
        chunk_remaining: usize = 0,
        line_buf: [32]u8 = undefined,
        line_len: usize = 0,
        expected_sha256: ?[32]u8 = null,

        pub fn reset(self: *Self) void {
            self.phase = .headers;
            self.hdr_len = 0;
            self.body_len = 0;
            self.content_length = null;
            self.is_chunked = false;
            self.chunk_remaining = 0;
            self.line_len = 0;
            self.expected_sha256 = null;
        }

        /// Feed incoming TCP bytes. Returns true when full HTTP body has been framed.
        pub fn feed(self: *Self, data: []const u8) InstallError!bool {
            var pos: usize = 0;
            while (pos < data.len) {
                switch (self.phase) {
                    .headers => {
                        if (self.hdr_len >= max_hdr_bytes) return InstallError.FramingError;
                        self.hdr_buf[self.hdr_len] = data[pos];
                        self.hdr_len += 1;
                        pos += 1;
                        if (self.hdr_len >= 4 and std.mem.eql(u8, self.hdr_buf[self.hdr_len - 4 .. self.hdr_len], "\r\n\r\n")) {
                            try self.parseHeaders();
                        }
                    },
                    .body_fixed => {
                        const target = self.content_length orelse return InstallError.FramingError;
                        const need = target - self.body_len;
                        const take = @min(need, data.len - pos);
                        if (self.body_len + take > max_image_bytes) return InstallError.PayloadTooLarge;
                        @memcpy(self.body_buf[self.body_len..][0..take], data[pos..][0..take]);
                        self.body_len += take;
                        pos += take;
                        if (self.body_len == target) self.phase = .done;
                    },
                    .body_chunk_size => {
                        const b = data[pos];
                        pos += 1;
                        if (b == '\n') {
                            const line = std.mem.trimEnd(u8, self.line_buf[0..self.line_len], "\r ");
                            self.line_len = 0;
                            if (line.len == 0) return InstallError.FramingError;
                            const semi = std.mem.indexOfScalar(u8, line, ';') orelse line.len;
                            const sz = std.fmt.parseInt(usize, line[0..semi], 16) catch return InstallError.FramingError;
                            if (sz == 0) {
                                self.phase = .done;
                            } else {
                                if (sz > max_image_bytes - self.body_len) return InstallError.PayloadTooLarge;
                                self.chunk_remaining = sz;
                                self.phase = .body_chunk_data;
                            }
                        } else {
                            if (self.line_len >= self.line_buf.len) return InstallError.FramingError;
                            self.line_buf[self.line_len] = b;
                            self.line_len += 1;
                        }
                    },
                    .body_chunk_data => {
                        const take = @min(self.chunk_remaining, data.len - pos);
                        @memcpy(self.body_buf[self.body_len..][0..take], data[pos..][0..take]);
                        self.body_len += take;
                        self.chunk_remaining -= take;
                        pos += take;
                        if (self.chunk_remaining == 0) {
                            self.line_len = 0;
                            self.phase = .body_chunk_crlf;
                        }
                    },
                    .body_chunk_crlf => {
                        const b = data[pos];
                        pos += 1;
                        if (b == '\n') {
                            self.phase = .body_chunk_size;
                        } else if (b != '\r') {
                            return InstallError.FramingError;
                        }
                    },
                    .done => break,
                }
            }
            return self.phase == .done;
        }

        /// Verify optional `X-RA8-Sha256` header and install into dual-slot manager.
        pub fn finishAndInstall(self: *const Self, installer: anytype) struct {
            status: HttpStatus,
            result: ?InstallResult = null,
            err: ?InstallError = null,
        } {
            if (self.phase != .done) return .{ .status = .bad_request, .err = InstallError.IncompleteUpload };
            const body = self.body_buf[0..self.body_len];
            if (self.expected_sha256) |want| {
                var got: [32]u8 = undefined;
                Sha256.hash(body, &got, .{});
                if (!std.mem.eql(u8, &want, &got)) {
                    return .{ .status = .bad_request, .err = InstallError.DigestHeaderMismatch };
                }
            }
            const res = installer.installImage(body) catch |e| {
                return .{ .status = mapErrorToHttp(e), .err = e };
            };
            return .{ .status = .ok, .result = res };
        }

        fn parseHeaders(self: *Self) InstallError!void {
            const raw = self.hdr_buf[0 .. self.hdr_len - 4];
            var lines = std.mem.splitSequence(u8, raw, "\r\n");
            const req_line = lines.next() orelse return InstallError.FramingError;

            var parts = std.mem.splitScalar(u8, req_line, ' ');
            const method = parts.next() orelse return InstallError.FramingError;
            const path = parts.next() orelse return InstallError.FramingError;
            if (!std.mem.eql(u8, method, "POST")) return InstallError.UnsupportedMethod;
            if (!std.mem.eql(u8, path, "/api/v1/apps/install")) return InstallError.WrongEndpoint;

            while (lines.next()) |line| {
                const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
                const key = std.mem.trim(u8, line[0..colon], " \t");
                const val = std.mem.trim(u8, line[colon + 1 ..], " \t");

                if (std.ascii.eqlIgnoreCase(key, "Content-Length")) {
                    const cl = std.fmt.parseInt(usize, val, 10) catch return InstallError.FramingError;
                    if (cl > max_image_bytes) return InstallError.PayloadTooLarge;
                    self.content_length = cl;
                } else if (std.ascii.eqlIgnoreCase(key, "Transfer-Encoding")) {
                    if (std.ascii.eqlIgnoreCase(val, "chunked")) self.is_chunked = true;
                } else if (std.ascii.eqlIgnoreCase(key, "X-RA8-Sha256")) {
                    if (val.len != 64) return InstallError.FramingError;
                    var out: [32]u8 = undefined;
                    _ = std.fmt.hexToBytes(&out, val) catch return InstallError.FramingError;
                    self.expected_sha256 = out;
                }
            }

            if (self.is_chunked) {
                self.phase = .body_chunk_size;
            } else if (self.content_length) |cl| {
                self.phase = if (cl == 0) .done else .body_fixed;
            } else {
                return InstallError.FramingError;
            }
        }

        fn mapErrorToHttp(e: InstallError) HttpStatus {
            return switch (e) {
                InstallError.BadSignature,
                InstallError.UnsignedImage,
                InstallError.AccessDenied,
                => .forbidden,
                InstallError.PayloadTooLarge, InstallError.ImageTooLarge => .payload_too_large,
                InstallError.NoFreeSlot => .insufficient_storage,
                InstallError.WrongEndpoint => .not_found,
                InstallError.UnsupportedMethod => .method_not_allowed,
                else => .bad_request,
            };
        }
    };
}

/// Deterministic in-memory flash model with optional power-cut fault injection.
pub fn RamStorage(comptime total_bytes: u32, comptime sector_sz: u32) type {
    return struct {
        const Self = @This();

        data: [total_bytes]u8 = @splat(0xFF),
        write_ops: u32 = 0,
        erase_ops: u32 = 0,
        /// If set, the write op matching this countdown simulates a mid-write power cut.
        fail_on_write_op: ?u32 = null,

        pub fn backend(self: *Self) StorageBackend {
            return .{
                .ctx = self,
                .read = readImpl,
                .write = writeImpl,
                .erase_sector = eraseImpl,
                .sync = syncImpl,
                .capacity = total_bytes,
                .sector_size = sector_sz,
            };
        }

        fn readImpl(ctx: *anyopaque, offset: u32, out: []u8) StorageError!void {
            const self: *Self = @ptrCast(@alignCast(ctx));
            const end = std.math.add(usize, offset, out.len) catch return StorageError.OutOfBounds;
            if (end > total_bytes) return StorageError.OutOfBounds;
            @memcpy(out, self.data[offset..end]);
        }

        fn writeImpl(ctx: *anyopaque, offset: u32, src: []const u8) StorageError!void {
            const self: *Self = @ptrCast(@alignCast(ctx));
            const end = std.math.add(usize, offset, src.len) catch return StorageError.OutOfBounds;
            if (end > total_bytes) return StorageError.OutOfBounds;
            self.write_ops += 1;
            if (self.fail_on_write_op) |target| {
                if (self.write_ops == target) {
                    const half = src.len / 2;
                    @memcpy(self.data[offset .. offset + half], src[0..half]);
                    return StorageError.PowerCutInjected;
                }
            }
            @memcpy(self.data[offset..end], src);
        }

        fn eraseImpl(ctx: *anyopaque, offset: u32, len: u32) StorageError!void {
            const self: *Self = @ptrCast(@alignCast(ctx));
            if (offset % sector_sz != 0 or len % sector_sz != 0) return StorageError.UnalignedErase;
            const end = std.math.add(usize, offset, len) catch return StorageError.OutOfBounds;
            if (end > total_bytes) return StorageError.OutOfBounds;
            self.erase_ops += 1;
            @memset(self.data[offset..end], 0xFF);
        }

        fn syncImpl(ctx: *anyopaque) StorageError!void {
            _ = ctx;
        }
    };
}

fn testMakeApp(
    buf: []u8,
    app_id: []const u8,
    major: u16,
    caps: u64,
    kp: std.crypto.sign.Ed25519.KeyPair,
) ![]u8 {
    var code: [64]u8 = @splat(@truncate(major + 0x10));
    code[0] = 0x00;
    return pkg.packInto(buf, .{
        .app_id = app_id,
        .display_name = "TestApp",
        .app_version_major = major,
        .capability_mask = caps,
        .stack_size = 2048,
        .ram_cap_bytes = 8192,
        .flash_cap_bytes = 8192,
    }, &code, &.{}, null, kp);
}

test "dual-slot install, upgrade, power-cut recovery, rollback, and uninstall" {
    const seed: [32]u8 = @splat(0x33);
    const kp = try std.crypto.sign.Ed25519.KeyPair.generateDeterministic(seed);
    const pubkey = kp.public_key.toBytes();

    var storage: RamStorage(16 * 1024, 2048) = .{};
    const layout: Layout = .{ .sector_size = 2048, .slot_bytes = 2048 };
    const policy: pkg.AdmissionPolicy = .{
        .public_key = &pubkey,
        .granted_caps = pkg.CapMask.known,
    };

    var inst = try DualSlotInstaller(2, 2048).init(storage.backend(), layout, policy);
    var img_v1_buf: [512]u8 = undefined;
    const img_v1 = try testMakeApp(&img_v1_buf, "com.ra8.calc", 1, pkg.CapMask.display, kp);

    const r1 = try inst.installImage(img_v1);
    try std.testing.expectEqual(@as(u8, 0), r1.bank);
    try std.testing.expect(!r1.upgraded);
    try inst.confirmActive("com.ra8.calc");

    var img_v2_buf: [512]u8 = undefined;
    const img_v2 = try testMakeApp(&img_v2_buf, "com.ra8.calc", 2, pkg.CapMask.display, kp);
    storage.fail_on_write_op = storage.write_ops + 2;
    try std.testing.expectError(StorageError.PowerCutInjected, inst.installImage(img_v2));

    storage.fail_on_write_op = null;
    var recovered = try DualSlotInstaller(2, 2048).init(storage.backend(), layout, policy);
    var load_buf: [2048]u8 = undefined;
    const loaded1 = try recovered.loadActiveImage("com.ra8.calc", &load_buf);
    try std.testing.expectEqual(@as(u16, 1), loaded1.manifest.app_version_major);

    const r2 = try recovered.installImage(img_v2);
    try std.testing.expectEqual(@as(u8, 1), r2.bank);
    try std.testing.expect(r2.upgraded);
    const rolled = try recovered.rollback("com.ra8.calc");
    try std.testing.expectEqual(@as(u8, 0), rolled);

    const after_rb = try recovered.loadActiveImage("com.ra8.calc", &load_buf);
    try std.testing.expectEqual(@as(u16, 1), after_rb.manifest.app_version_major);

    try recovered.uninstall("com.ra8.calc");
    try std.testing.expectEqual(@as(usize, 0), recovered.installedCount());
    try std.testing.expectError(InstallError.NotFound, recovered.loadActiveImage("com.ra8.calc", &load_buf));
}

test "USB MSC sector upload and Wi-Fi HTTP chunked upload framing" {
    const seed: [32]u8 = @splat(0x55);
    const kp = try std.crypto.sign.Ed25519.KeyPair.generateDeterministic(seed);
    const pubkey = kp.public_key.toBytes();

    var storage: RamStorage(16 * 1024, 2048) = .{};
    const layout: Layout = .{ .sector_size = 2048, .slot_bytes = 2048 };
    const policy: pkg.AdmissionPolicy = .{
        .public_key = &pubkey,
        .granted_caps = pkg.CapMask.display | pkg.CapMask.fs,
    };
    var inst = try DualSlotInstaller(2, 2048).init(storage.backend(), layout, policy);

    var img_a_buf: [512]u8 = @splat(0);
    const img_a = try testMakeApp(&img_a_buf, "com.ra8.msc", 1, pkg.CapMask.display, kp);
    var msc: MscUploadSession(2048) = .{};
    try std.testing.expect(try msc.feedBytes(&img_a_buf));
    const msc_res = try msc.commit(&inst);
    try std.testing.expectEqualStrings("com.ra8.msc", msc_res.manifest.appIdSlice());

    var img_b_buf: [512]u8 = undefined;
    const img_b = try testMakeApp(&img_b_buf, "com.ra8.http", 3, pkg.CapMask.display | pkg.CapMask.fs, kp);
    var digest: [32]u8 = undefined;
    Sha256.hash(img_b, &digest, .{});
    const hex_digest = std.fmt.bytesToHex(digest, .lower);

    var req_buf: [1024]u8 = undefined;
    const req_head = try std.fmt.bufPrint(
        &req_buf,
        "POST /api/v1/apps/install HTTP/1.1\r\nHost: ra8.local\r\nTransfer-Encoding: chunked\r\nX-RA8-Sha256: {s}\r\n\r\n{x}\r\n",
        .{ hex_digest, img_b.len },
    );
    var total_len = req_head.len;
    @memcpy(req_buf[total_len..][0..img_b.len], img_b);
    total_len += img_b.len;
    const trailer = "\r\n0\r\n\r\n";
    @memcpy(req_buf[total_len..][0..trailer.len], trailer);
    total_len += trailer.len;

    var http: HttpUploadSession(2048) = .{};
    var pos: usize = 0;
    var complete = false;
    while (pos < total_len) {
        const end = @min(pos + 17, total_len);
        complete = try http.feed(req_buf[pos..end]);
        pos = end;
    }
    try std.testing.expect(complete);
    const resp = http.finishAndInstall(&inst);
    try std.testing.expectEqual(HttpStatus.ok, resp.status);
    try std.testing.expectEqualStrings("com.ra8.http", resp.result.?.manifest.appIdSlice());
    _ = img_a;
}
