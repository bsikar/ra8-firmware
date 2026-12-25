//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! OS VFS namespace router & `.fwapp` sandbox path guard:
//! - Standard root mounts: `/books`, `/music`, `/DCIM/RA8CAM`, `/fwapps`,
//!   `/state`, `/tmp`
//! - Strict path normalization blocking `..`, NUL, backslash, control chars,
//!   relative escapes, and cross-app sandbox breakout
//! - Capability-gated `.fwapp` jailing to `/fwapps/data/<app_id>` and `/tmp/<app_id>`
//! - Safe SD hot-eject unmount event & handle-epoch invalidation.

const std = @import("std");
const app_mod = @import("app.zig");
const bus_mod = @import("service_bus.zig");
const services_mod = @import("services.zig");

const FwappCapabilities = app_mod.FwappCapabilities;
const ServiceBus = bus_mod.ServiceBus;
const StorageStatus = services_mod.StorageStatus;

pub const MAX_PATH_LEN: usize = 128;

pub const FsError = error{
    EmptyPath,
    PathTooLong,
    InvalidCharacter,
    PathTraversal,
    NotAbsolute,
    UnknownMount,
    PermissionDenied,
    MediaNotMounted,
    StaleHandle,
    InvalidAppId,
};

pub const MountKind = enum(u8) {
    books = 0,
    music = 1,
    camera = 2,
    fwapps = 3,
    state = 4,
    tmp = 5,

    pub fn prefix(self: MountKind) []const u8 {
        return switch (self) {
            .books => "/books",
            .music => "/music",
            .camera => "/DCIM/RA8CAM",
            .fwapps => "/fwapps",
            .state => "/state",
            .tmp => "/tmp",
        };
    }

    pub fn isSdBacked(self: MountKind) bool {
        return switch (self) {
            .books, .music, .camera, .fwapps => true,
            .state, .tmp => false,
        };
    }
};

pub const OpenMode = enum(u8) {
    read = 0,
    write = 1,
    create = 2,
    delete = 3,

    pub fn isMutating(self: OpenMode) bool {
        return self != .read;
    }
};

pub const CallerPrincipal = union(enum) {
    system,
    first_party_app: []const u8,
    fwapp_sandbox: struct {
        app_id: []const u8,
        caps: FwappCapabilities,
    },
};

pub const ResolvedPath = struct {
    mount: MountKind = .tmp,
    mount_epoch: u32 = 0,
    buf: [MAX_PATH_LEN]u8 = @splat(0),
    len: u8 = 0,

    pub fn path(self: *const ResolvedPath) []const u8 {
        return self.buf[0..self.len];
    }
};

pub const FsService = struct {
    sd_mounted: bool = false,
    usb_msc_locked: bool = false,
    sd_mount_epoch: u32 = 0,
    nor_mount_epoch: u32 = 1,
    denied_count: u32 = 0,

    pub fn init(sd_mounted: bool) FsService {
        return .{
            .sd_mounted = sd_mounted,
            .sd_mount_epoch = if (sd_mounted) 1 else 0,
        };
    }

    /// Notify VFS that microSD was mounted/remounted (publishes `.storage_changed`).
    pub fn notifySdMounted(self: *FsService, total_mb: u32, free_mb: u32, bus: ?*ServiceBus) void {
        self.sd_mounted = true;
        self.sd_mount_epoch +%= 1;
        if (self.sd_mount_epoch == 0) self.sd_mount_epoch = 1;
        if (bus) |b| {
            _ = b.publish(.{ .storage_changed = StorageStatus{
                .sd_mounted = true,
                .sd_total_mb = total_mb,
                .sd_free_mb = free_mb,
                .usb_msc_active = self.usb_msc_locked,
            } });
        }
    }

    /// Safe SD hot-eject handler: marks SD unmounted, bumps epoch to invalidate
    /// existing SD handles, and publishes `.storage_changed` onto `ServiceBus`.
    pub fn notifySdRemoved(self: *FsService, bus: ?*ServiceBus) void {
        self.sd_mounted = false;
        self.usb_msc_locked = false;
        self.sd_mount_epoch +%= 1;
        if (bus) |b| {
            _ = b.publish(.{ .storage_changed = StorageStatus{
                .sd_mounted = false,
                .sd_total_mb = 0,
                .sd_free_mb = 0,
                .usb_msc_active = false,
            } });
        }
    }

    pub fn setUsbMscLock(self: *FsService, locked: bool) void {
        self.usb_msc_locked = locked;
    }

    /// Verify that a previously resolved handle is still valid (not invalidated by SD eject).
    pub fn validateHandle(self: *const FsService, handle: *const ResolvedPath) FsError!void {
        if (handle.mount.isSdBacked()) {
            if (!self.sd_mounted) return FsError.MediaNotMounted;
            if (handle.mount_epoch != self.sd_mount_epoch) return FsError.StaleHandle;
        }
    }

    /// Canonicalize, validate, and authorize `raw_path` for `caller` and `mode`.
    pub fn resolve(
        self: *FsService,
        caller: CallerPrincipal,
        raw_path: []const u8,
        mode: OpenMode,
    ) FsError!ResolvedPath {
        var norm_buf: [MAX_PATH_LEN]u8 = undefined;
        const norm = try normalizeAbsolutePath(raw_path, &norm_buf);

        const mount = classifyMount(norm) orelse {
            self.denied_count +%= 1;
            return FsError.UnknownMount;
        };

        if (mount.isSdBacked()) {
            if (!self.sd_mounted) return FsError.MediaNotMounted;
            if (self.usb_msc_locked and mode.isMutating()) {
                self.denied_count +%= 1;
                return FsError.PermissionDenied;
            }
        }

        try self.authorize(caller, mount, norm, mode);

        var out = ResolvedPath{
            .mount = mount,
            .mount_epoch = if (mount.isSdBacked()) self.sd_mount_epoch else self.nor_mount_epoch,
            .len = @intCast(norm.len),
        };
        @memcpy(out.buf[0..norm.len], norm);
        return out;
    }

    fn authorize(
        self: *FsService,
        caller: CallerPrincipal,
        mount: MountKind,
        norm_path: []const u8,
        mode: OpenMode,
    ) FsError!void {
        switch (caller) {
            .system => return,
            .first_party_app => {
                // First-party apps can read/write media & tmp, read-only /fwapps, no raw /state delete.
                if (mount == .state and mode == .delete) {
                    self.denied_count +%= 1;
                    return FsError.PermissionDenied;
                }
                if (mount == .fwapps and mode.isMutating()) {
                    self.denied_count +%= 1;
                    return FsError.PermissionDenied;
                }
                return;
            },
            .fwapp_sandbox => |sb| {
                if (!isValidSandboxId(sb.app_id)) {
                    self.denied_count +%= 1;
                    return FsError.InvalidAppId;
                }
                if (!sb.caps.storage_app_dir) {
                    self.denied_count +%= 1;
                    return FsError.PermissionDenied;
                }
                // Jailed strictly to `/fwapps/data/<app_id>` or `/tmp/<app_id>`!
                if (mount == .fwapps) {
                    var jail_buf: [MAX_PATH_LEN]u8 = undefined;
                    const jail = std.fmt.bufPrint(&jail_buf, "/fwapps/data/{s}", .{sb.app_id}) catch
                        return FsError.PathTooLong;
                    if (isWithinPrefix(norm_path, jail)) return;
                } else if (mount == .tmp) {
                    var jail_buf: [MAX_PATH_LEN]u8 = undefined;
                    const jail = std.fmt.bufPrint(&jail_buf, "/tmp/{s}", .{sb.app_id}) catch
                        return FsError.PathTooLong;
                    if (isWithinPrefix(norm_path, jail)) return;
                }
                self.denied_count +%= 1;
                return FsError.PermissionDenied;
            },
        }
    }
};

/// Strict path canonicalizer: requires leading `/`, rejects NUL, backslashes,
/// control chars, `.` / `..` segments, and collapses duplicate slashes.
pub fn normalizeAbsolutePath(raw: []const u8, out: []u8) FsError![]const u8 {
    if (raw.len == 0) return FsError.EmptyPath;
    if (raw[0] != '/') return FsError.NotAbsolute;

    for (raw) |ch| {
        if (ch == 0 or ch == '\\' or ch < 0x20 or ch == 0x7F) {
            return FsError.InvalidCharacter;
        }
    }

    var dst: usize = 0;
    var i: usize = 0;
    while (i < raw.len) {
        while (i < raw.len and raw[i] == '/') : (i += 1) {}
        if (i >= raw.len) break;

        const seg_start = i;
        while (i < raw.len and raw[i] != '/') : (i += 1) {}
        const seg = raw[seg_start..i];

        if (std.mem.eql(u8, seg, ".") or std.mem.eql(u8, seg, "..")) {
            return FsError.PathTraversal;
        }
        // Reject percent-encoded traversal tricks like `%2e%2e` too.
        if (containsEncodedDot(seg)) return FsError.PathTraversal;

        if (out.len - dst < 1 or seg.len > out.len - dst - 1) return FsError.PathTooLong;
        out[dst] = '/';
        dst += 1;
        @memcpy(out[dst .. dst + seg.len], seg);
        dst += seg.len;
    }

    if (dst == 0) {
        if (out.len < 1) return FsError.PathTooLong;
        out[0] = '/';
        return out[0..1];
    }
    return out[0..dst];
}

fn classifyMount(norm: []const u8) ?MountKind {
    const mounts = [_]MountKind{ .books, .music, .camera, .fwapps, .state, .tmp };
    for (mounts) |m| {
        if (isWithinPrefix(norm, m.prefix())) return m;
    }
    return null;
}

fn isWithinPrefix(path: []const u8, prefix: []const u8) bool {
    if (!std.mem.startsWith(u8, path, prefix)) return false;
    return path.len == prefix.len or path[prefix.len] == '/';
}

fn isValidSandboxId(id: []const u8) bool {
    if (id.len == 0 or id.len > 24) return false;
    for (id) |ch| {
        const ok = (ch >= 'a' and ch <= 'z') or
            (ch >= '0' and ch <= '9') or
            ch == '_' or ch == '-';
        if (!ok) return false;
    }
    return true;
}

fn containsEncodedDot(seg: []const u8) bool {
    if (seg.len < 3) return false;
    var i: usize = 0;
    while (i + 2 < seg.len) : (i += 1) {
        if (seg[i] == '%' and seg[i + 1] == '2' and (seg[i + 2] == 'e' or seg[i + 2] == 'E')) {
            return true;
        }
    }
    return false;
}

test "normalizeAbsolutePath enforces exact buffer boundary without overflow" {
    var exact: [6]u8 = undefined;
    const ok = try normalizeAbsolutePath("//a/bc", &exact);
    try std.testing.expectEqualStrings("/a/bc", ok);
    var short: [4]u8 = undefined;
    try std.testing.expectError(FsError.PathTooLong, normalizeAbsolutePath("/a/bc", &short));
    var zero: [0]u8 = undefined;
    try std.testing.expectError(FsError.PathTooLong, normalizeAbsolutePath("/", &zero));
}
