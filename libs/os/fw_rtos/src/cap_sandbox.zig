//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Capability-based permission enforcement sandbox for third-party `.fwapp`
//! modules (`RA8FW-1804`). Self-contained, zero-heap, freestanding Zig.
//!
//! Enforces default-deny capability masks (`display`, `fs`, `net`, `led`,
//! `audio`, `camera`, `ipc`, `crypto`, `sensors`, `bluetooth`, `usb`,
//! `timer_hr`, `rtc`, `power`, `clipboard`, `notifications`), monotonic
//! runtime attenuation (drop-only, never escalate), resource quotas,
//! `/apps/<app_id>/` filesystem path containment, network port/TLS policy,
//! IPC channel filtering, and a bounded ring-buffer audit log.

const std = @import("std");

/// Capability bit definitions shared with `.fwapp` v1/v2/v3 headers.
/// Bits 0..3 are bit-identical to `fw_app` v1/v2 `Capability`.
pub const Cap = struct {
    pub const none: u64 = 0x0000_0000_0000_0000;
    pub const display: u64 = 1 << 0;
    pub const fs: u64 = 1 << 1;
    pub const storage: u64 = fs;
    pub const net: u64 = 1 << 2;
    pub const network: u64 = net;
    pub const led: u64 = 1 << 3;
    pub const audio: u64 = 1 << 4;
    pub const camera: u64 = 1 << 5;
    pub const ipc: u64 = 1 << 6;
    pub const crypto: u64 = 1 << 7;
    pub const sensors: u64 = 1 << 8;
    pub const bluetooth: u64 = 1 << 9;
    pub const usb: u64 = 1 << 10;
    pub const timer_hr: u64 = 1 << 11;
    pub const rtc: u64 = 1 << 12;
    pub const power: u64 = 1 << 13;
    pub const clipboard: u64 = 1 << 14;
    pub const notifications: u64 = 1 << 15;

    /// Mask of all capabilities defined in ABI v3.
    pub const known_mask: u64 = 0x0000_0000_0000_FFFF;
    /// Legacy v1/v2 4-bit capability mask.
    pub const legacy_mask: u64 = 0x0000_0000_0000_000F;

    /// Return true when `mask` contains no undefined reserved bits.
    pub fn isValidMask(mask: u64) bool {
        return (mask & ~known_mask) == 0;
    }

    /// Return true when `held` covers every bit in `required`.
    pub fn permits(held: u64, required: u64) bool {
        return isValidMask(required) and (held & required) == required;
    }
};

/// Logical resource operations guarded by the capability sandbox.
pub const Operation = enum(u8) {
    display_info = 1,
    display_draw = 2,
    display_input = 3,
    fs_open = 4,
    fs_read = 5,
    fs_write = 6,
    fs_delete = 7,
    net_socket = 8,
    net_connect = 9,
    net_send = 10,
    net_recv = 11,
    led_set = 12,
    audio_config = 13,
    audio_write = 14,
    audio_capture = 15,
    camera_grab = 16,
    ipc_send = 17,
    ipc_recv = 18,
    crypto_op = 19,
    sensor_read = 20,
    ble_op = 21,
    usb_op = 22,
    timer_hr_arm = 23,
    rtc_read = 24,
    power_wakelock = 25,
    clipboard_io = 26,
    notify_post = 27,
};

/// Map an operation to the capability bit(s) required to perform it.
pub fn requiredCap(op: Operation) u64 {
    return switch (op) {
        .display_info, .display_draw, .display_input => Cap.display,
        .fs_open, .fs_read, .fs_write, .fs_delete => Cap.fs,
        .net_socket, .net_connect, .net_send, .net_recv => Cap.net,
        .led_set => Cap.led,
        .audio_config, .audio_write, .audio_capture => Cap.audio,
        .camera_grab => Cap.camera,
        .ipc_send, .ipc_recv => Cap.ipc,
        .crypto_op => Cap.crypto,
        .sensor_read => Cap.sensors,
        .ble_op => Cap.bluetooth,
        .usb_op => Cap.usb,
        .timer_hr_arm => Cap.timer_hr,
        .rtc_read => Cap.rtc,
        .power_wakelock => Cap.power,
        .clipboard_io => Cap.clipboard,
        .notify_post => Cap.notifications,
    };
}

/// Errors returned by sandbox admission and enforcement checks.
pub const SandboxError = error{
    UnknownCapability,
    PolicyWithheld,
    TableFull,
    UnknownApp,
    DuplicateApp,
    InvalidAppId,
    AppQuarantined,
    PermissionDenied,
    EscalationForbidden,
    PathEscape,
    QuotaExceeded,
    PortForbidden,
    TlsRequired,
    ChannelForbidden,
    RectOutOfBounds,
};

/// Resource limits bound to a single admitted app.
pub const ResourceLimits = struct {
    max_ram_bytes: u32 = 128 * 1024,
    max_stack_bytes: u32 = 16 * 1024,
    max_flash_bytes: u32 = 256 * 1024,
    max_open_files: u16 = 8,
    max_storage_bytes: u32 = 256 * 1024,
    max_sockets: u16 = 4,
    max_ipc_channels: u16 = 4,
    /// When true, outbound TCP connections must use TLS (port 443 or explicit allowlist).
    require_tls: bool = false,
    /// Permitted IPC channel bitmask (bits 0..31).
    allowed_ipc_mask: u32 = 0xFFFF_FFFF,
    /// Optional permitted destination ports (0 = unused entry; all zero = any non-zero port).
    allowed_ports: [8]u16 = @splat(0),
    /// Assigned display viewport width/height in pixels.
    screen_width: u16 = 480,
    screen_height: u16 = 320,
};

/// Live resource accounting counters for an active app.
pub const ResourceUsage = struct {
    ram_bytes: u32 = 0,
    stack_bytes: u32 = 0,
    flash_bytes: u32 = 0,
    open_files: u16 = 0,
    storage_bytes: u32 = 0,
    open_sockets: u16 = 0,
};

/// Admission request produced from a verified `.fwapp` manifest.
pub const AdmissionRequest = struct {
    app_id: []const u8,
    requested_caps: u64,
    ram_bytes: u32,
    stack_bytes: u32,
    flash_bytes: u32,
    limits: ResourceLimits = .{},
};

/// Outcome recorded in the sandbox audit ring.
pub const AuditOutcome = enum(u8) {
    allowed = 0,
    denied_capability = 1,
    denied_quarantined = 2,
    denied_path_escape = 3,
    denied_quota = 4,
    denied_net_policy = 5,
    denied_ipc_policy = 6,
    denied_bounds = 7,
    attenuated = 8,
    revoked = 9,
};

/// One audit record stored without allocation.
pub const AuditEvent = struct {
    tick_ms: u64 = 0,
    app_slot: u16 = 0,
    operation: u8 = 0,
    outcome: AuditOutcome = .allowed,
    required_caps: u64 = 0,
    held_caps: u64 = 0,
};

/// Bounded ring-buffer audit log.
pub fn AuditLog(comptime capacity: usize) type {
    comptime {
        std.debug.assert(capacity > 0);
    }
    return struct {
        const Self = @This();

        entries: [capacity]AuditEvent = @splat(.{}),
        write_idx: usize = 0,
        count: usize = 0,
        total_events: u64 = 0,
        total_denials: u64 = 0,

        pub fn record(self: *Self, event: AuditEvent) void {
            const idx = self.write_idx % capacity;
            self.entries[idx] = event;
            self.write_idx = (idx + 1) % capacity;
            if (self.count < capacity) self.count += 1;
            self.total_events +|= 1;
            if (isDenial(event.outcome)) self.total_denials +|= 1;
        }

        pub fn latest(self: *const Self) ?AuditEvent {
            if (self.count == 0) return null;
            const idx = if (self.write_idx == 0 or self.write_idx > capacity) capacity - 1 else self.write_idx - 1;
            return self.entries[idx];
        }

        pub fn clear(self: *Self) void {
            self.write_idx = 0;
            self.count = 0;
            self.total_events = 0;
            self.total_denials = 0;
        }

        fn isDenial(outcome: AuditOutcome) bool {
            return switch (outcome) {
                .denied_capability,
                .denied_quarantined,
                .denied_path_escape,
                .denied_quota,
                .denied_net_policy,
                .denied_ipc_policy,
                .denied_bounds,
                => true,
                .allowed, .attenuated, .revoked => false,
            };
        }
    };
}

/// Maximum app_id byte length (excluding NUL).
pub const max_app_id_len: usize = 31;
/// Maximum relative file path length.
pub const max_rel_path_len: usize = 96;
/// Maximum sandboxed path length (`/apps/<app_id>/<rel_path>`).
pub const max_sandbox_path_len: usize = 6 + max_app_id_len + 1 + max_rel_path_len;

/// Validate a single path component: printable ASCII, no separators, not `.` or `..`.
pub fn isValidComponent(part: []const u8) bool {
    if (part.len == 0) return false;
    if (std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, "..")) return false;
    for (part) |b| {
        if (b < 0x21 or b > 0x7E) return false;
        if (b == '/' or b == '\\' or b == ':') return false;
    }
    return true;
}

/// Validate a relative path inside an app's sandbox directory.
pub fn validateRelativePath(path: []const u8) SandboxError!void {
    if (path.len == 0 or path.len > max_rel_path_len) return SandboxError.PathEscape;
    var it = std.mem.splitScalar(u8, path, '/');
    while (it.next()) |part| {
        if (!isValidComponent(part)) return SandboxError.PathEscape;
    }
}

/// Join `/apps/<app_id>/<rel_path>` into caller-provided storage.
pub fn resolveSandboxPath(
    out: *[max_sandbox_path_len]u8,
    app_id: []const u8,
    rel_path: []const u8,
) SandboxError![]const u8 {
    if (app_id.len == 0 or app_id.len > max_app_id_len or !isValidComponent(app_id)) {
        return SandboxError.InvalidAppId;
    }
    try validateRelativePath(rel_path);

    const prefix = "/apps/";
    var pos: usize = 0;
    @memcpy(out[pos..][0..prefix.len], prefix);
    pos += prefix.len;
    @memcpy(out[pos..][0..app_id.len], app_id);
    pos += app_id.len;
    out[pos] = '/';
    pos += 1;
    @memcpy(out[pos..][0..rel_path.len], rel_path);
    pos += rel_path.len;
    return out[0..pos];
}

/// Per-app sandbox entry stored statically in `SandboxTable`.
pub const AppEntry = struct {
    active: bool = false,
    quarantined: bool = false,
    app_id_buf: [max_app_id_len]u8 = @splat(0),
    app_id_len: u8 = 0,
    granted_caps: u64 = Cap.none,
    initial_caps: u64 = Cap.none,
    limits: ResourceLimits = .{},
    usage: ResourceUsage = .{},
    denied_count: u32 = 0,
    last_denied_cap: u64 = Cap.none,

    pub fn appId(self: *const AppEntry) []const u8 {
        const n = @min(@as(usize, self.app_id_len), max_app_id_len);
        return self.app_id_buf[0..n];
    }
};

/// Static capability sandbox enforcing permissions for up to `max_apps` apps.
pub fn SandboxTable(comptime max_apps: usize, comptime audit_capacity: usize) type {
    comptime {
        std.debug.assert(max_apps > 0 and max_apps <= std.math.maxInt(u16));
        std.debug.assert(audit_capacity > 0);
    }
    return struct {
        const Self = @This();

        /// Host-wide policy ceiling: no app may ever receive a bit outside this mask.
        host_policy_mask: u64 = Cap.known_mask,
        entries: [max_apps]AppEntry = @splat(.{}),
        audit: AuditLog(audit_capacity) = .{},

        pub fn init(host_policy_mask: u64) SandboxError!Self {
            if (!Cap.isValidMask(host_policy_mask)) return SandboxError.UnknownCapability;
            return .{ .host_policy_mask = host_policy_mask };
        }

        /// Register an app subject to default-deny policy and resource caps.
        pub fn registerApp(self: *Self, req: AdmissionRequest) SandboxError!u16 {
            if (!Cap.isValidMask(req.requested_caps)) return SandboxError.UnknownCapability;
            if ((req.requested_caps & ~self.host_policy_mask) != 0) return SandboxError.PolicyWithheld;
            if (req.app_id.len == 0 or req.app_id.len > max_app_id_len or !isValidComponent(req.app_id)) {
                return SandboxError.InvalidAppId;
            }
            if (req.ram_bytes > req.limits.max_ram_bytes or
                req.stack_bytes > req.limits.max_stack_bytes or
                req.flash_bytes > req.limits.max_flash_bytes)
            {
                return SandboxError.QuotaExceeded;
            }

            var free_slot: ?usize = null;
            for (&self.entries, 0..) |*slot, idx| {
                if (slot.active) {
                    if (std.mem.eql(u8, slot.appId(), req.app_id)) return SandboxError.DuplicateApp;
                } else if (free_slot == null) {
                    free_slot = idx;
                }
            }

            const chosen = free_slot orelse return SandboxError.TableFull;
            var entry: AppEntry = .{
                .active = true,
                .quarantined = false,
                .app_id_len = @intCast(req.app_id.len),
                .granted_caps = req.requested_caps,
                .initial_caps = req.requested_caps,
                .limits = req.limits,
                .usage = .{
                    .ram_bytes = req.ram_bytes,
                    .stack_bytes = req.stack_bytes,
                    .flash_bytes = req.flash_bytes,
                },
            };
            @memcpy(entry.app_id_buf[0..req.app_id.len], req.app_id);
            self.entries[chosen] = entry;
            return @intCast(chosen);
        }

        /// Unregister an app slot, wiping its state.
        pub fn unregisterApp(self: *Self, slot_id: u16) SandboxError!void {
            const entry = try self.entryMut(slot_id);
            entry.* = .{};
        }

        /// Monotonic self-attenuation: permanently drop capabilities.
        /// Attempting to add any bit not currently held fails with `EscalationForbidden`.
        pub fn attenuate(self: *Self, slot_id: u16, new_mask: u64, tick_ms: u64) SandboxError!void {
            if (!Cap.isValidMask(new_mask)) return SandboxError.UnknownCapability;
            const entry = try self.entryMut(slot_id);
            if (entry.quarantined) return SandboxError.AppQuarantined;
            if ((new_mask & ~entry.granted_caps) != 0) return SandboxError.EscalationForbidden;
            entry.granted_caps = new_mask;
            self.audit.record(.{
                .tick_ms = tick_ms,
                .app_slot = slot_id,
                .outcome = .attenuated,
                .held_caps = entry.granted_caps,
            });
        }

        /// Host/supervisor revocation of one or more capability bits.
        pub fn revoke(self: *Self, slot_id: u16, revoke_bits: u64, tick_ms: u64) SandboxError!void {
            if (!Cap.isValidMask(revoke_bits)) return SandboxError.UnknownCapability;
            const entry = try self.entryMut(slot_id);
            entry.granted_caps &= ~revoke_bits;
            self.audit.record(.{
                .tick_ms = tick_ms,
                .app_slot = slot_id,
                .outcome = .revoked,
                .required_caps = revoke_bits,
                .held_caps = entry.granted_caps,
            });
        }

        /// Quarantine an app: blocks all subsequent operations immediately.
        pub fn setQuarantined(self: *Self, slot_id: u16, quarantined: bool) SandboxError!void {
            const entry = try self.entryMut(slot_id);
            entry.quarantined = quarantined;
        }

        /// Generic capability check for an operation.
        pub fn checkOperation(self: *Self, slot_id: u16, op: Operation, tick_ms: u64) SandboxError!void {
            const entry = try self.entryMut(slot_id);
            const req = requiredCap(op);
            if (entry.quarantined) {
                self.recordDeny(entry, slot_id, op, .denied_quarantined, req, tick_ms);
                return SandboxError.AppQuarantined;
            }
            if (!Cap.permits(entry.granted_caps, req)) {
                self.recordDeny(entry, slot_id, op, .denied_capability, req, tick_ms);
                return SandboxError.PermissionDenied;
            }
            self.audit.record(.{
                .tick_ms = tick_ms,
                .app_slot = slot_id,
                .operation = @backingInt(op),
                .outcome = .allowed,
                .required_caps = req,
                .held_caps = entry.granted_caps,
            });
        }

        /// Guard a filesystem operation, resolving its sandboxed path and enforcing handle/byte quotas.
        pub fn checkFsOpen(
            self: *Self,
            slot_id: u16,
            rel_path: []const u8,
            out_path: *[max_sandbox_path_len]u8,
            tick_ms: u64,
        ) SandboxError![]const u8 {
            const entry = try self.entryMut(slot_id);
            if (entry.quarantined) {
                self.recordDeny(entry, slot_id, .fs_open, .denied_quarantined, Cap.fs, tick_ms);
                return SandboxError.AppQuarantined;
            }
            if (!Cap.permits(entry.granted_caps, Cap.fs)) {
                self.recordDeny(entry, slot_id, .fs_open, .denied_capability, Cap.fs, tick_ms);
                return SandboxError.PermissionDenied;
            }
            if (entry.usage.open_files >= entry.limits.max_open_files) {
                self.recordDeny(entry, slot_id, .fs_open, .denied_quota, Cap.fs, tick_ms);
                return SandboxError.QuotaExceeded;
            }
            const resolved = resolveSandboxPath(out_path, entry.appId(), rel_path) catch |err| {
                self.recordDeny(entry, slot_id, .fs_open, .denied_path_escape, Cap.fs, tick_ms);
                return err;
            };
            self.audit.record(.{
                .tick_ms = tick_ms,
                .app_slot = slot_id,
                .operation = @backingInt(Operation.fs_open),
                .outcome = .allowed,
                .required_caps = Cap.fs,
                .held_caps = entry.granted_caps,
            });
            return resolved;
        }

        /// Guard a storage write size against the app's storage quota.
        pub fn checkFsWriteQuota(self: *Self, slot_id: u16, add_bytes: u32, tick_ms: u64) SandboxError!void {
            const entry = try self.entryMut(slot_id);
            if (entry.quarantined) {
                self.recordDeny(entry, slot_id, .fs_write, .denied_quarantined, Cap.fs, tick_ms);
                return SandboxError.AppQuarantined;
            }
            if (!Cap.permits(entry.granted_caps, Cap.fs)) {
                self.recordDeny(entry, slot_id, .fs_write, .denied_capability, Cap.fs, tick_ms);
                return SandboxError.PermissionDenied;
            }
            const next = std.math.add(u32, entry.usage.storage_bytes, add_bytes) catch {
                self.recordDeny(entry, slot_id, .fs_write, .denied_quota, Cap.fs, tick_ms);
                return SandboxError.QuotaExceeded;
            };
            if (next > entry.limits.max_storage_bytes) {
                self.recordDeny(entry, slot_id, .fs_write, .denied_quota, Cap.fs, tick_ms);
                return SandboxError.QuotaExceeded;
            }
            entry.usage.storage_bytes = next;
        }

        /// Guard a network connect against `Cap.net`, socket quota, port allowlist, and TLS policy.
        pub fn checkNetConnect(
            self: *Self,
            slot_id: u16,
            port: u16,
            use_tls: bool,
            tick_ms: u64,
        ) SandboxError!void {
            const entry = try self.entryMut(slot_id);
            if (entry.quarantined) {
                self.recordDeny(entry, slot_id, .net_connect, .denied_quarantined, Cap.net, tick_ms);
                return SandboxError.AppQuarantined;
            }
            if (!Cap.permits(entry.granted_caps, Cap.net)) {
                self.recordDeny(entry, slot_id, .net_connect, .denied_capability, Cap.net, tick_ms);
                return SandboxError.PermissionDenied;
            }
            if (entry.usage.open_sockets >= entry.limits.max_sockets) {
                self.recordDeny(entry, slot_id, .net_connect, .denied_quota, Cap.net, tick_ms);
                return SandboxError.QuotaExceeded;
            }
            if (entry.limits.require_tls and !use_tls) {
                self.recordDeny(entry, slot_id, .net_connect, .denied_net_policy, Cap.net, tick_ms);
                return SandboxError.TlsRequired;
            }
            if (!portAllowed(entry.limits.allowed_ports, port)) {
                self.recordDeny(entry, slot_id, .net_connect, .denied_net_policy, Cap.net, tick_ms);
                return SandboxError.PortForbidden;
            }
            self.audit.record(.{
                .tick_ms = tick_ms,
                .app_slot = slot_id,
                .operation = @backingInt(Operation.net_connect),
                .outcome = .allowed,
                .required_caps = Cap.net,
                .held_caps = entry.granted_caps,
            });
        }

        /// Guard an IPC channel access (`channel` in 0..31).
        pub fn checkIpcChannel(
            self: *Self,
            slot_id: u16,
            channel: u8,
            op: Operation,
            tick_ms: u64,
        ) SandboxError!void {
            const entry = try self.entryMut(slot_id);
            if (entry.quarantined) {
                self.recordDeny(entry, slot_id, op, .denied_quarantined, Cap.ipc, tick_ms);
                return SandboxError.AppQuarantined;
            }
            if (!Cap.permits(entry.granted_caps, Cap.ipc)) {
                self.recordDeny(entry, slot_id, op, .denied_capability, Cap.ipc, tick_ms);
                return SandboxError.PermissionDenied;
            }
            if (channel >= 32) {
                self.recordDeny(entry, slot_id, op, .denied_ipc_policy, Cap.ipc, tick_ms);
                return SandboxError.ChannelForbidden;
            }
            const bit: u32 = @as(u32, 1) << @intCast(channel);
            if ((entry.limits.allowed_ipc_mask & bit) == 0) {
                self.recordDeny(entry, slot_id, op, .denied_ipc_policy, Cap.ipc, tick_ms);
                return SandboxError.ChannelForbidden;
            }
            self.audit.record(.{
                .tick_ms = tick_ms,
                .app_slot = slot_id,
                .operation = @backingInt(op),
                .outcome = .allowed,
                .required_caps = Cap.ipc,
                .held_caps = entry.granted_caps,
            });
        }

        /// Guard a display drawing rectangle against `Cap.display` and viewport bounds.
        pub fn checkDisplayRect(
            self: *Self,
            slot_id: u16,
            x: u16,
            y: u16,
            w: u16,
            h: u16,
            tick_ms: u64,
        ) SandboxError!void {
            const entry = try self.entryMut(slot_id);
            if (entry.quarantined) {
                self.recordDeny(entry, slot_id, .display_draw, .denied_quarantined, Cap.display, tick_ms);
                return SandboxError.AppQuarantined;
            }
            if (!Cap.permits(entry.granted_caps, Cap.display)) {
                self.recordDeny(entry, slot_id, .display_draw, .denied_capability, Cap.display, tick_ms);
                return SandboxError.PermissionDenied;
            }
            const x_end: u32 = @as(u32, x) + w;
            const y_end: u32 = @as(u32, y) + h;
            if (w == 0 or h == 0 or x_end > entry.limits.screen_width or y_end > entry.limits.screen_height) {
                self.recordDeny(entry, slot_id, .display_draw, .denied_bounds, Cap.display, tick_ms);
                return SandboxError.RectOutOfBounds;
            }
            self.audit.record(.{
                .tick_ms = tick_ms,
                .app_slot = slot_id,
                .operation = @backingInt(Operation.display_draw),
                .outcome = .allowed,
                .required_caps = Cap.display,
                .held_caps = entry.granted_caps,
            });
        }

        /// Update open file count for accounting.
        pub fn noteFileOpened(self: *Self, slot_id: u16) SandboxError!void {
            const entry = try self.entryMut(slot_id);
            if (entry.usage.open_files >= entry.limits.max_open_files) return SandboxError.QuotaExceeded;
            entry.usage.open_files += 1;
        }

        pub fn noteFileClosed(self: *Self, slot_id: u16) SandboxError!void {
            const entry = try self.entryMut(slot_id);
            if (entry.usage.open_files > 0) entry.usage.open_files -= 1;
        }

        pub fn getEntry(self: *const Self, slot_id: u16) SandboxError!*const AppEntry {
            if (slot_id >= max_apps or !self.entries[slot_id].active) return SandboxError.UnknownApp;
            return &self.entries[slot_id];
        }

        fn entryMut(self: *Self, slot_id: u16) SandboxError!*AppEntry {
            if (slot_id >= max_apps or !self.entries[slot_id].active) return SandboxError.UnknownApp;
            return &self.entries[slot_id];
        }

        fn recordDeny(
            self: *Self,
            entry: *AppEntry,
            slot_id: u16,
            op: Operation,
            outcome: AuditOutcome,
            req: u64,
            tick_ms: u64,
        ) void {
            entry.denied_count +|= 1;
            entry.last_denied_cap = req;
            self.audit.record(.{
                .tick_ms = tick_ms,
                .app_slot = slot_id,
                .operation = @backingInt(op),
                .outcome = outcome,
                .required_caps = req,
                .held_caps = entry.granted_caps,
            });
        }

        fn portAllowed(allowlist: [8]u16, port: u16) bool {
            if (port == 0) return false;
            var has_explicit = false;
            for (allowlist) |p| {
                if (p != 0) {
                    has_explicit = true;
                    if (p == port) return true;
                }
            }
            return !has_explicit;
        }
    };
}

test "default-deny admission enforces host policy and unknown capability bits" {
    var sb = try SandboxTable(4, 16).init(Cap.display | Cap.fs | Cap.audio);
    try std.testing.expectError(SandboxError.PolicyWithheld, sb.registerApp(.{
        .app_id = "com.ra8.badnet",
        .requested_caps = Cap.display | Cap.net,
        .ram_bytes = 4096,
        .stack_bytes = 2048,
        .flash_bytes = 8192,
    }));
    try std.testing.expectError(SandboxError.UnknownCapability, sb.registerApp(.{
        .app_id = "com.ra8.badbit",
        .requested_caps = @as(u64, 1) << 40,
        .ram_bytes = 4096,
        .stack_bytes = 2048,
        .flash_bytes = 8192,
    }));
    const slot = try sb.registerApp(.{
        .app_id = "com.ra8.music",
        .requested_caps = Cap.display | Cap.audio,
        .ram_bytes = 8192,
        .stack_bytes = 4096,
        .flash_bytes = 16384,
    });
    try sb.checkOperation(slot, .display_draw, 10);
    try sb.checkOperation(slot, .audio_write, 11);
    try std.testing.expectError(SandboxError.PermissionDenied, sb.checkOperation(slot, .camera_grab, 12));
    try std.testing.expectError(SandboxError.PermissionDenied, sb.checkOperation(slot, .fs_open, 13));
    try std.testing.expectError(SandboxError.PermissionDenied, sb.checkOperation(slot, .ipc_send, 14));
    try std.testing.expectEqual(@as(u32, 3), (try sb.getEntry(slot)).denied_count);
    try std.testing.expectEqual(@as(u64, 3), sb.audit.total_denials);
}

test "monotonic attenuation drops capabilities permanently and rejects escalation" {
    var sb = try SandboxTable(4, 16).init(Cap.known_mask);
    const slot = try sb.registerApp(.{
        .app_id = "com.ra8.editor",
        .requested_caps = Cap.display | Cap.fs | Cap.net,
        .ram_bytes = 4096,
        .stack_bytes = 2048,
        .flash_bytes = 8192,
    });
    try sb.checkOperation(slot, .net_send, 1);
    try sb.attenuate(slot, Cap.display | Cap.fs, 2);
    try std.testing.expectError(SandboxError.PermissionDenied, sb.checkOperation(slot, .net_send, 3));
    try std.testing.expectError(SandboxError.EscalationForbidden, sb.attenuate(slot, Cap.display | Cap.fs | Cap.net, 4));
    try std.testing.expectError(SandboxError.EscalationForbidden, sb.attenuate(slot, Cap.display | Cap.camera, 5));
    try sb.checkOperation(slot, .display_draw, 6);
    try sb.checkOperation(slot, .fs_read, 7);
}

test "filesystem sandbox blocks path traversal and enforces open-file and byte quotas" {
    var sb = try SandboxTable(4, 16).init(Cap.known_mask);
    const slot = try sb.registerApp(.{
        .app_id = "com.ra8.notes",
        .requested_caps = Cap.fs,
        .ram_bytes = 2048,
        .stack_bytes = 1024,
        .flash_bytes = 4096,
        .limits = .{ .max_open_files = 1, .max_storage_bytes = 64 },
    });

    var path_buf: [max_sandbox_path_len]u8 = undefined;
    const good = try sb.checkFsOpen(slot, "docs/a.txt", &path_buf, 100);
    try std.testing.expectEqualStrings("/apps/com.ra8.notes/docs/a.txt", good);

    const bad_paths = [_][]const u8{
        "",
        "../other/secret",
        "/etc/passwd",
        "a//b",
        "a/./b",
        "a\\b",
        "c:file",
        "bad\x00name",
        "dir/",
    };
    for (bad_paths) |p| {
        try std.testing.expectError(SandboxError.PathEscape, sb.checkFsOpen(slot, p, &path_buf, 101));
    }

    try sb.noteFileOpened(slot);
    try std.testing.expectError(SandboxError.QuotaExceeded, sb.checkFsOpen(slot, "second.txt", &path_buf, 102));
    try sb.noteFileClosed(slot);
    _ = try sb.checkFsOpen(slot, "second.txt", &path_buf, 103);

    try sb.checkFsWriteQuota(slot, 40, 104);
    try std.testing.expectError(SandboxError.QuotaExceeded, sb.checkFsWriteQuota(slot, 25, 105));
}

test "network, IPC, display bounds, revocation, and quarantine enforcement" {
    var sb = try SandboxTable(4, 32).init(Cap.known_mask);
    const slot = try sb.registerApp(.{
        .app_id = "com.ra8.chat",
        .requested_caps = Cap.display | Cap.net | Cap.ipc,
        .ram_bytes = 8192,
        .stack_bytes = 4096,
        .flash_bytes = 16384,
        .limits = .{
            .require_tls = true,
            .allowed_ports = .{ 443, 8443, 0, 0, 0, 0, 0, 0 },
            .allowed_ipc_mask = (1 << 2) | (1 << 5),
            .screen_width = 320,
            .screen_height = 240,
        },
    });

    try sb.checkNetConnect(slot, 443, true, 10);
    try std.testing.expectError(SandboxError.TlsRequired, sb.checkNetConnect(slot, 443, false, 11));
    try std.testing.expectError(SandboxError.PortForbidden, sb.checkNetConnect(slot, 80, true, 12));
    try std.testing.expectError(SandboxError.PortForbidden, sb.checkNetConnect(slot, 0, true, 13));

    try sb.checkIpcChannel(slot, 2, .ipc_send, 20);
    try sb.checkIpcChannel(slot, 5, .ipc_recv, 21);
    try std.testing.expectError(SandboxError.ChannelForbidden, sb.checkIpcChannel(slot, 3, .ipc_send, 22));
    try std.testing.expectError(SandboxError.ChannelForbidden, sb.checkIpcChannel(slot, 32, .ipc_send, 23));

    try sb.checkDisplayRect(slot, 0, 0, 320, 240, 30);
    try std.testing.expectError(SandboxError.RectOutOfBounds, sb.checkDisplayRect(slot, 1, 0, 320, 240, 31));
    try std.testing.expectError(SandboxError.RectOutOfBounds, sb.checkDisplayRect(slot, 10, 10, 0, 10, 32));

    try sb.revoke(slot, Cap.ipc, 40);
    try std.testing.expectError(SandboxError.PermissionDenied, sb.checkIpcChannel(slot, 2, .ipc_send, 41));

    try sb.setQuarantined(slot, true);
    try std.testing.expectError(SandboxError.AppQuarantined, sb.checkOperation(slot, .display_draw, 50));
    try std.testing.expectError(SandboxError.AppQuarantined, sb.checkNetConnect(slot, 443, true, 51));
}

test "sandbox guards u32 quota overflow, table limits, and audit ring saturation" {
    var sb = try SandboxTable(2, 2).init(Cap.known_mask);
    const s0 = try sb.registerApp(.{
        .app_id = "com.ra8.one",
        .requested_caps = Cap.fs,
        .ram_bytes = 1024,
        .stack_bytes = 1024,
        .flash_bytes = 1024,
        .limits = .{ .max_storage_bytes = std.math.maxInt(u32) },
    });
    try std.testing.expectError(SandboxError.DuplicateApp, sb.registerApp(.{
        .app_id = "com.ra8.one",
        .requested_caps = Cap.none,
        .ram_bytes = 1024,
        .stack_bytes = 1024,
        .flash_bytes = 1024,
    }));
    _ = try sb.registerApp(.{
        .app_id = "com.ra8.two",
        .requested_caps = Cap.none,
        .ram_bytes = 1024,
        .stack_bytes = 1024,
        .flash_bytes = 1024,
    });
    try std.testing.expectError(SandboxError.TableFull, sb.registerApp(.{
        .app_id = "com.ra8.three",
        .requested_caps = Cap.none,
        .ram_bytes = 1024,
        .stack_bytes = 1024,
        .flash_bytes = 1024,
    }));

    try sb.checkFsWriteQuota(s0, 100, 1);
    try std.testing.expectError(
        SandboxError.QuotaExceeded,
        sb.checkFsWriteQuota(s0, std.math.maxInt(u32), 2),
    );

    sb.audit.total_events = std.math.maxInt(u64);
    sb.audit.total_denials = std.math.maxInt(u64);
    sb.audit.record(.{ .tick_ms = 99, .outcome = .denied_quota });
    try std.testing.expectEqual(std.math.maxInt(u64), sb.audit.total_events);
    try std.testing.expectEqual(std.math.maxInt(u64), sb.audit.total_denials);
}
