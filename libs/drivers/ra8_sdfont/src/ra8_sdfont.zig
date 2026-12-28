//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for `ra8_sdfont`: the exported entry point and published record layouts.
//!
//! The load sequence lives here because it is the order the two halves run in,
//! nothing more: the bus comes up, the volume mounts, `policy` decides, and
//! the volume is released whatever the outcome.

const std = @import("std");
const abi_types = @import("internal/abi_types.zig");
const bus = @import("internal/bus.zig");
const policy = @import("internal/policy.zig");
const shared = @import("internal/root.zig");

const err = shared.err;

/// `ra8_sdfont_source_t`, laid out and asserted in `internal/abi_types.zig`.
const Source = abi_types.Source;

/// `ra8_sdfont_cfg_t`, laid out and asserted in `internal/abi_types.zig`.
const Config = abi_types.Config;

/// The real filesystem behind `policy.Fs`. Each shim is one forwarding call,
/// which is why the policy is tested and this is not.
const volume = struct {
    const fs_abi = @import("fw_fs").abi;
    fn ra8_fs_open(handle: *anyopaque, path: [:0]const u8, mode: u8, out_file: *?policy.File) u16 {
        return fs_abi.ra8_fs_open(handle, path.ptr, mode, @ptrCast(out_file));
    }
    fn ra8_fs_read(file: policy.File, buf: []u8, out_got: *u32) u16 {
        return fs_abi.ra8_fs_read(@ptrCast(file), buf.ptr, @intCast(buf.len), out_got);
    }
    fn ra8_fs_close(file: policy.File) u16 {
        return fs_abi.ra8_fs_close(@ptrCast(file));
    }
    fn ra8_fs_write_file(handle: *anyopaque, path: [:0]const u8, data: []const u8) u16 {
        return fs_abi.ra8_fs_write_file(handle, path.ptr, data.ptr, @intCast(data.len));
    }

    /// `k_ra8_fs_mode_read`.
    const mode_read: u8 = 0;

    fn openRead(ctx: ?*anyopaque, name: [:0]const u8, out_file: *?policy.File) u16 {
        const handle = ctx orelse return err.null_ptr;
        return ra8_fs_open(handle, name, mode_read, out_file);
    }

    fn writeFile(ctx: ?*anyopaque, name: [:0]const u8, data: []const u8) u16 {
        const handle = ctx orelse return err.null_ptr;
        return ra8_fs_write_file(handle, name, data);
    }

    fn read(ctx: ?*anyopaque, file: policy.File, buf: []u8, out_got: *u32) u16 {
        _ = ctx;
        return ra8_fs_read(file, buf, out_got);
    }

    fn close(ctx: ?*anyopaque, file: policy.File) u16 {
        _ = ctx;
        return ra8_fs_close(file);
    }
};

/// Load the configured font off the SD card, provisioning it first when the
/// card does not carry it and the caller offered a blob.
///
/// The NULL checks come before the capacity check, and both come before any
/// bus access, because that is the order callers rely on: a misconfigured app
/// gets a diagnosis rather than a powered card.
pub export fn ra8_sdfont_load(
    cfg: ?*const Config,
    buf: ?[*]u8,
    cap: u32,
    out_len: ?*u32,
    out_source: ?*Source,
) callconv(.c) u16 {
    const config = cfg orelse return err.null_ptr;
    const storage = buf orelse return err.null_ptr;
    const length = out_len orelse return err.null_ptr;

    const capacity_ok = policy.validateCapacity(cap);
    if (capacity_ok != err.ok) {
        return capacity_ok;
    }

    const up = bus.bringUpSpi(config.spi_channel, config.pclka_hz, .{
        .sck = config.sck,
        .cipo = config.cipo,
        .copi = config.copi,
        .cs = config.cs,
    });
    if (up != err.ok) {
        return up;
    }

    var handle: ?*anyopaque = null;
    const mounted = bus.mount(&handle);
    if (mounted != err.ok) {
        return mounted;
    }
    const volume_handle = handle orelse return err.null_ptr;
    defer bus.unmount(volume_handle);

    const fs: policy.Fs = .{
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

comptime {
    if (@import("builtin").is_test) {
        const Stub = struct {
            fn fsOpen(_: ?*anyopaque, _: [*:0]const u8, _: u8, _: ?*anyopaque) callconv(.c) u16 {
                return err.not_found;
            }
            fn fsRead(_: ?*anyopaque, _: [*]u8, _: u32, _: ?*u32) callconv(.c) u16 {
                return err.no_data;
            }
            fn fsClose(_: ?*anyopaque) callconv(.c) u16 {
                return err.ok;
            }
            fn fsWriteFile(_: ?*anyopaque, _: [*:0]const u8, _: [*]const u8, _: u32) callconv(.c) u16 {
                return err.ok;
            }
            fn fsMount(_: ?*const anyopaque, _: ?*anyopaque) callconv(.c) u16 {
                return err.not_found;
            }
            fn fsUnmount(_: ?*anyopaque) callconv(.c) u16 {
                return err.ok;
            }
            fn spiSetClock(_: u8, _: u32) callconv(.c) u16 {
                return err.ok;
            }
            fn spiXfer(_: u8, _: ?[*]const u8, _: ?[*]u8, _: u32) callconv(.c) u16 {
                return err.ok;
            }
            fn spiInit(_: u8, _: ?*const anyopaque) callconv(.c) u16 {
                return err.ok;
            }
            fn sdInit(_: ?*const anyopaque) callconv(.c) u16 {
                return err.ok;
            }
            fn sdBind(_: ?*anyopaque) callconv(.c) u16 {
                return err.ok;
            }
            fn pfsRoute(_: u16, _: u8, _: [*:0]const u8) callconv(.c) u16 {
                return err.ok;
            }
            var dummy_pins: [7]usize = @splat(0);
            fn pinDefault() callconv(.c) *const anyopaque {
                return &dummy_pins;
            }
        };
        @export(&Stub.fsOpen, .{ .name = "ra8_fs_open", .linkage = .weak });
        @export(&Stub.fsRead, .{ .name = "ra8_fs_read", .linkage = .weak });
        @export(&Stub.fsClose, .{ .name = "ra8_fs_close", .linkage = .weak });
        @export(&Stub.fsWriteFile, .{ .name = "ra8_fs_write_file", .linkage = .weak });
        @export(&Stub.fsMount, .{ .name = "ra8_fs_mount", .linkage = .weak });
        @export(&Stub.fsUnmount, .{ .name = "ra8_fs_unmount", .linkage = .weak });
        @export(&Stub.spiSetClock, .{ .name = "ra8_sci_spi_set_clock", .linkage = .weak });
        @export(&Stub.spiXfer, .{ .name = "ra8_sci_spi_xfer", .linkage = .weak });
        @export(&Stub.spiInit, .{ .name = "ra8_sci_spi_init", .linkage = .weak });
        @export(&Stub.sdInit, .{ .name = "ra8_sdmmc_spi_init", .linkage = .weak });
        @export(&Stub.sdBind, .{ .name = "ra8_sdmmc_spi_bind_fs_backend", .linkage = .weak });
        @export(&Stub.pfsRoute, .{ .name = "ra8_pfs_route_peripheral", .linkage = .weak });
        @export(&Stub.pinDefault, .{ .name = "ra8_pin_interface_default", .linkage = .weak });
    }
}

test "ra8_sdfont_load validates null pointers and zero capacity before bus access" {
    const testing = std.testing;
    var buf: [32]u8 = @splat(0);
    var out_len: u32 = 99;
    var src: Source = .card;
    try testing.expectEqual(err.null_ptr, ra8_sdfont_load(null, &buf, buf.len, &out_len, &src));
    const cfg: Config = std.mem.zeroes(Config);
    try testing.expectEqual(err.null_ptr, ra8_sdfont_load(&cfg, null, buf.len, &out_len, &src));
    try testing.expectEqual(err.null_ptr, ra8_sdfont_load(&cfg, &buf, buf.len, null, &src));
    try testing.expectEqual(err.invalid_arg, ra8_sdfont_load(&cfg, &buf, 0, &out_len, &src));
    try testing.expectEqual(@as(u32, 99), out_len);
}
