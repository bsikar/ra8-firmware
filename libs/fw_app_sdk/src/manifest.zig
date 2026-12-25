//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Comptime `.fwapp` v3 manifest declaration helper for freestanding SDK apps
//! (`RA8FW-1807`). Validates app identity, capabilities, and RAM/stack/flash
//! caps at compile time.

const std = @import("std");
const rt = @import("app_runtime");

pub const pkg = rt.package_v3;
pub const Cap = pkg.CapMask;
pub const Flags = pkg.Flags;

/// Declarative app metadata embedded by every SDK app.
pub const AppManifest = struct {
    app_id: []const u8,
    display_name: []const u8,
    version_major: u16 = 1,
    version_minor: u16 = 0,
    version_patch: u16 = 0,
    abi_major: u16 = pkg.Format.abi_major_current,
    abi_minor: u16 = pkg.Format.abi_minor_current,
    capabilities: u64 = Cap.display,
    stack_size: u32 = 4096,
    ram_cap_bytes: u32 = 32 * 1024,
    flash_cap_bytes: u32 = 64 * 1024,
    flags: u16 = Flags.pic_code,

    /// Compile-time validation ensuring the manifest cannot produce an invalid header.
    pub fn validateComptime(comptime self: AppManifest) void {
        comptime {
            if (self.app_id.len == 0 or self.app_id.len >= 32) {
                @compileError("app_id must be 1..31 ASCII bytes");
            }
            if (self.display_name.len == 0 or self.display_name.len >= 32) {
                @compileError("display_name must be 1..31 ASCII bytes");
            }
            if ((self.capabilities & ~Cap.known) != 0) {
                @compileError("manifest declares unknown capability bits");
            }
            if (self.stack_size < pkg.Format.stack_min) {
                @compileError("stack_size below minimum 1024 bytes");
            }
            if (self.stack_size > self.ram_cap_bytes) {
                @compileError("stack_size exceeds ram_cap_bytes");
            }
            if (self.flash_cap_bytes == 0) {
                @compileError("flash_cap_bytes must be non-zero");
            }
            for (self.app_id) |b| {
                if (b < 0x21 or b > 0x7E or b == '/' or b == '\\' or b == ':') {
                    @compileError("app_id contains invalid path character");
                }
            }
        }
    }

    /// Convert to a `package_v3.PackSpec` for zero-heap signing.
    pub fn toPackSpec(self: AppManifest, entry_offset: u32, bss_size: u32) pkg.PackSpec {
        return .{
            .abi_major = self.abi_major,
            .abi_minor = self.abi_minor,
            .app_version_major = self.version_major,
            .app_version_minor = self.version_minor,
            .app_version_patch = self.version_patch,
            .flags = self.flags,
            .entry_offset = entry_offset,
            .bss_size = bss_size,
            .stack_size = self.stack_size,
            .ram_cap_bytes = self.ram_cap_bytes,
            .flash_cap_bytes = self.flash_cap_bytes,
            .capability_mask = self.capabilities,
            .app_id = self.app_id,
            .display_name = self.display_name,
        };
    }
};

test "AppManifest validate and toPackSpec preserve metadata and resource caps" {
    const m: AppManifest = .{
        .app_id = "org.ra8.inline_demo",
        .display_name = "Inline Demo",
        .version_major = 2,
        .version_minor = 3,
        .version_patch = 4,
        .stack_size = 4096,
        .ram_cap_bytes = 32 * 1024,
        .flash_cap_bytes = 64 * 1024,
        .capabilities = Cap.display | Cap.storage,
    };
    comptime m.validateComptime();
    const spec = m.toPackSpec(0x100, 0x200);
    try std.testing.expectEqual(@as(u32, 0x100), spec.entry_offset);
    try std.testing.expectEqual(@as(u32, 0x200), spec.bss_size);
    try std.testing.expectEqual(@as(u32, 4096), spec.stack_size);
    try std.testing.expectEqual(@as(u16, 2), spec.app_version_major);
    try std.testing.expectEqual(@as(u16, 3), spec.app_version_minor);
    try std.testing.expectEqual(@as(u16, 4), spec.app_version_patch);
    try std.testing.expectEqual(Cap.display | Cap.storage, spec.capability_mask);
    try std.testing.expectEqualStrings("org.ra8.inline_demo", spec.app_id);
}
