//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig API for `ra8_sdfont`: orchestrates SD SPI bus bring-up,
//! filesystem mount, font policy resolution/provisioning, and unmount.

const builtin = @import("builtin");
const std = @import("std");
pub const abi_types = @import("internal/abi_types.zig");
pub const bus = @import("internal/bus.zig");
pub const policy = @import("internal/policy.zig");
pub const shared = @import("internal/root.zig");

pub const err = shared.err;
pub const Source = abi_types.Source;
pub const Config = abi_types.Config;

/// Optional overrides for bus/filesystem operations (used by host tests
/// instead of weak C-linker stubs).
pub const Hooks = struct {
    bring_up_spi: ?*const fn (channel: u8, pclka_hz: u32, pins: bus.Pins) u16 = null,
    mount: ?*const fn (out_handle: *?*anyopaque) u16 = null,
    unmount: ?*const fn (handle: *anyopaque) void = null,
    fs: ?policy.Fs = null,
};

var hooks: Hooks = .{};

/// Override bus/filesystem hooks (pass `.{}` to restore defaults).
pub fn setHooks(next: Hooks) void {
    hooks = next;
}

const volume = struct {
    const fw_fs = @import("fw_fs");

    fn openRead(ctx: ?*anyopaque, name: [:0]const u8, out_file: *?policy.File) u16 {
        if (builtin.is_test) return err.not_found else {
            const handle: *fw_fs.Mount = @ptrCast(@alignCast(ctx orelse return err.null_ptr));
            var f: ?*fw_fs.File = null;
            const rc = fw_fs.open(handle, name, .read, &f);
            out_file.* = @ptrCast(f);
            return rc;
        }
    }

    fn writeFile(ctx: ?*anyopaque, name: [:0]const u8, data: []const u8) u16 {
        if (builtin.is_test) return err.no_data else {
            const handle: *fw_fs.Mount = @ptrCast(@alignCast(ctx orelse return err.null_ptr));
            return fw_fs.writeFile(handle, name, data);
        }
    }

    fn read(ctx: ?*anyopaque, file: policy.File, buf: []u8, out_got: *u32) u16 {
        _ = ctx;
        if (builtin.is_test) return err.no_data else {
            return fw_fs.read(@ptrCast(@alignCast(file)), buf, out_got);
        }
    }

    fn close(ctx: ?*anyopaque, file: policy.File) u16 {
        _ = ctx;
        if (builtin.is_test) return err.ok else {
            return fw_fs.close(@ptrCast(@alignCast(file)));
        }
    }
};

/// Load the configured font off the SD card, provisioning it first when the
/// card does not carry it and the caller offered a blob.
pub fn ra8_sdfont_load(
    cfg: ?*const Config,
    buf: ?[*]u8,
    cap: u32,
    out_len: ?*u32,
    out_source: ?*Source,
) u16 {
    const config = cfg orelse return err.null_ptr;
    const storage = buf orelse return err.null_ptr;
    const length = out_len orelse return err.null_ptr;

    const capacity_ok = policy.validateCapacity(cap);
    if (capacity_ok != err.ok) {
        return capacity_ok;
    }

    const pins: bus.Pins = .{
        .sck = config.sck,
        .cipo = config.cipo,
        .copi = config.copi,
        .cs = config.cs,
    };
    const up = if (hooks.bring_up_spi) |fn_up|
        fn_up(config.spi_channel, config.pclka_hz, pins)
    else
        bus.bringUpSpi(config.spi_channel, config.pclka_hz, pins);
    if (up != err.ok) {
        return up;
    }

    var handle: ?*anyopaque = null;
    const mounted = if (hooks.mount) |fn_mount|
        fn_mount(&handle)
    else
        bus.mount(&handle);
    if (mounted != err.ok) {
        return mounted;
    }
    const volume_handle = handle orelse return err.null_ptr;
    defer if (hooks.unmount) |fn_unmount| fn_unmount(volume_handle) else bus.unmount(volume_handle);

    const fs: policy.Fs = hooks.fs orelse .{
        .ctx = volume_handle,
        .open_read = volume.openRead,
        .write_file = volume.writeFile,
        .read = volume.read,
        .close = volume.close,
    };

    var file: ?policy.File = null;
    var source: Source = .card;
    var status = policy.openOrProvision(
        fs,
        policy.resolveName(config.filename),
        .{ .data = if (config.provision_blob) |blob| blob[0..config.provision_len] else null },
        &file,
        &source,
    );
    if (status == err.ok) {
        const opened = file orelse return err.null_ptr;
        status = policy.readFont(fs, opened, storage[0..cap], length);
    }
    if (status != err.ok) {
        return status;
    }

    if (out_source) |sink| {
        sink.* = source;
    }
    return err.ok;
}

test "ra8_sdfont_load rejects null pointers and invalid capacity before bus access" {
    setHooks(.{});
    var buf: [64]u8 = @splat(0);
    var out_len: u32 = 0;
    var out_src: Source = .card;
    const cfg: Config = .{};
    try std.testing.expectEqual(err.null_ptr, ra8_sdfont_load(null, &buf, buf.len, &out_len, &out_src));
    try std.testing.expectEqual(err.null_ptr, ra8_sdfont_load(&cfg, null, buf.len, &out_len, &out_src));
    try std.testing.expectEqual(err.null_ptr, ra8_sdfont_load(&cfg, &buf, buf.len, null, &out_src));
    try std.testing.expectEqual(err.invalid_arg, ra8_sdfont_load(&cfg, &buf, 0, &out_len, &out_src));
}
