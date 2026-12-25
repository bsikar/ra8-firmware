//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig middleware (`USES`) registry for the root build graph.

const std = @import("std");
const workspace = @import("workspace/all.zig");
const lld_toolchain = @import("lld_toolchain.zig");
const arm_flags = @import("arm_flags.zig");
const pkg_path = @import("pkg_path.zig");

pub const ZigArchive = struct {
    dep: []const u8,
    artifact: []const u8,
};

pub const ZigSource = struct {
    path: []const u8,
    cpu: *const std.Target.Cpu.Model,
};

pub const Middleware = struct {
    name: []const u8,
    public_defines: []const []const u8 = &.{},
    public_include_dirs: []const []const u8 = &.{},
    public_system_include_dirs: []const []const u8 = &.{},
    link_options: []const []const u8 = &.{},
    requires: []const []const u8 = &.{},
    link_objects: bool = false,
    zig_archives: []const ZigArchive = &.{},
    zig_sources: []const ZigSource = &.{},
    zig_libraries: []const []const u8 = &.{},
    app_sources: []const []const u8 = &.{},
};

pub const fw_rtos = Middleware{
    .name = "fw_rtos",
    .zig_sources = &.{
        .{ .path = "libs/os/fw_rtos/src/runtime.zig", .cpu = &std.Target.arm.cpu.cortex_m85 },
    },
    .public_defines = &.{"-DTX_INCLUDE_USER_DEFINE_FILE"},
    .link_options = &.{
        "-Wl,--undefined=_tx_timer_interrupt",
        "-Wl,--undefined=g_ra8_rtos_systick_ready",
        "-Wl,--undefined=g_ra8_threadx_systick_ready",
    },
};

pub const usbx = Middleware{
    .name = "usbx",
    .public_defines = &.{ "-DUX_MAX_SLAVE_LUN=2", "-DUX_DEVICE_SIDE_ONLY", "-DUX_SLAVE_REQUEST_DATA_MAX_LENGTH=4096" },
    .requires = &.{"fw_rtos"},
    .zig_archives = &.{.{ .dep = "ra8_usb_core", .artifact = "ra8_usb_core_runtime" }},
    .app_sources = &.{
        "libs/drivers/ra8_usb_core/src/ux_dcd_ra8_usb.zig",
        "libs/drivers/ra8_usb_core/src/ux_device_class_storage_inquiry.zig",
    },
};

pub const levelx_standalone = Middleware{
    .name = "levelx_standalone",
    .public_defines = &.{"-DLX_STANDALONE_ENABLE"},
    .link_objects = true,
    .zig_archives = &.{.{ .dep = "ra8_wear_level", .artifact = "ra8_wear_level_nor" }},
};

pub const levelx = Middleware{
    .name = "levelx",
    .requires = &.{"fw_rtos"},
    .link_objects = true,
    .zig_archives = &.{.{ .dep = "ra8_wear_level", .artifact = "ra8_wear_level_nor" }},
    .zig_sources = &.{.{
        .path = "libs/drivers/ra8_wear_level/src/lx_nor_driver_ra8_xspi.zig",
        .cpu = &std.Target.arm.cpu.cortex_m85,
    }},
};

pub const netxduo = Middleware{
    .name = "netxduo",
    .requires = &.{"fw_rtos"},
    .link_objects = true,
    .zig_archives = &.{.{ .dep = "ra8_tcpip", .artifact = "ra8_tcpip_runtime" }},
    .app_sources = &.{"libs/net/ra8_tcpip/src/nx_ether_driver_ra8_eth.zig"},
};

pub const mbedtls = Middleware{
    .name = "mbedtls",
    .link_objects = true,
    .zig_archives = &.{.{ .dep = "fw_tls", .artifact = "fw_tls_crypto" }},
};

pub const esp_hosted = Middleware{
    .name = "esp_hosted",
    .requires = &.{"fw_rtos"},
    .link_objects = true,
    .zig_archives = &.{
        .{ .dep = "ra8_c6proto", .artifact = "ra8_c6proto" },
        .{ .dep = "ra8_c6proto", .artifact = "ra8_esp_hosted_port" },
    },
    .zig_libraries = &.{"ra8_io"},
};

pub const nimble = Middleware{
    .name = "nimble",
    .public_defines = &.{"-DRA8_TARGET_BUILD"},
    .requires = &.{"fw_rtos"},
    .zig_archives = &.{.{ .dep = "ra8_ble_host", .artifact = "ra8_ble_host_runtime" }},
    .zig_sources = &.{
        .{ .path = "libs/net/ra8_ble_host/src/ble_hci_ra8_ble.zig", .cpu = &std.Target.arm.cpu.cortex_m85 },
        .{ .path = "libs/net/ra8_ble_host/src/nimble_npl_threadx.zig", .cpu = &std.Target.arm.cpu.cortex_m85 },
    },
    .link_objects = true,
};

const known = [_]Middleware{ fw_rtos, usbx, levelx_standalone, levelx, netxduo, mbedtls, esp_hosted, nimble };

pub fn find(name: []const u8) ?Middleware {
    for (known) |mw| {
        if (std.mem.eql(u8, mw.name, name)) return mw;
    }
    return null;
}

pub fn resolve(allocator: std.mem.Allocator, uses: []const []const u8) []const Middleware {
    var out: std.ArrayList(Middleware) = .empty;
    for (uses) |name| {
        const mw = find(name) orelse std.debug.panic("ra8: unknown middleware '{s}' in USES", .{name});
        appendWithRequires(allocator, &out, mw);
    }
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

fn appendWithRequires(allocator: std.mem.Allocator, out: *std.ArrayList(Middleware), mw: Middleware) void {
    for (mw.requires) |req_name| {
        const req = find(req_name) orelse std.debug.panic("ra8: unknown required middleware '{s}'", .{req_name});
        appendWithRequires(allocator, out, req);
    }
    for (out.items) |existing| {
        if (std.mem.eql(u8, existing.name, mw.name)) return;
    }
    out.append(allocator, mw) catch @panic("OOM");
}

pub fn appDefines(allocator: std.mem.Allocator, mws: []const Middleware) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (mws) |mw| out.appendSlice(allocator, mw.public_defines) catch @panic("OOM");
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

pub fn appIncludeDirs(_: std.mem.Allocator, _: []const Middleware) []const []const u8 {
    return &.{};
}

pub fn appSystemIncludeDirs(_: std.mem.Allocator, _: []const Middleware) []const []const u8 {
    return &.{};
}

pub fn appSources(allocator: std.mem.Allocator, mws: []const Middleware) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (mws) |mw| out.appendSlice(allocator, mw.app_sources) catch @panic("OOM");
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

pub fn appLinkOptions(allocator: std.mem.Allocator, mws: []const Middleware) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (mws) |mw| out.appendSlice(allocator, mw.link_options) catch @panic("OOM");
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

pub const Define = struct { name: []const u8, value: []const u8 };

pub fn splitDefine(flag: []const u8) ?Define {
    if (!std.mem.startsWith(u8, flag, "-D")) return null;
    const body = flag[2..];
    if (body.len == 0 or body[0] == '=') return null;
    if (std.mem.indexOfScalar(u8, body, '=')) |eq| {
        return .{ .name = body[0..eq], .value = body[eq + 1 ..] };
    }
    return .{ .name = body, .value = "1" };
}

pub const Toolchain = struct {
    gcc: []const u8,
    gxx: []const u8 = "",
    ar: []const u8,
    global_defines: []const []const u8,
    c_flags: []const []const u8,
    cxx_flags: []const []const u8 = &.{},
    asm_flags: []const []const u8,
    zigcc: ?lld_toolchain.Config = null,
};

pub fn add(b: *std.Build, mw: Middleware, tc: Toolchain) std.Build.LazyPath {
    const archive_step = lld_toolchain.startAr(b, tc.zigcc, tc.ar);
    const archive = archive_step.addOutputFileArg(b.fmt("lib{s}.a", .{mw.name}));
    for (addObjects(b, mw, tc)) |object| archive_step.addFileArg(object);
    return archive;
}

pub fn addObjects(b: *std.Build, mw: Middleware, tc: Toolchain) []const std.Build.LazyPath {
    var objects: std.ArrayList(std.Build.LazyPath) = .empty;
    for (mw.zig_sources) |source| {
        objects.append(b.allocator, addZigObject(b, mw, tc, source)) catch @panic("OOM");
    }
    return objects.items;
}

fn addZigObject(b: *std.Build, mw: Middleware, tc: Toolchain, source: ZigSource) std.Build.LazyPath {
    const target = b.resolveTargetQuery(arm_flags.hardFloatQuery(source.cpu, null));
    const module = b.createModule(.{
        .root_source_file = pkg_path.lazy(b, source.path),
        .target = target,
        .optimize = .ReleaseSmall,
        .single_threaded = true,
    });
    _ = .{ mw, tc };
    if (std.mem.endsWith(u8, source.path, "lx_nor_driver_ra8_xspi.zig")) {
        const root = @import("root");
        if (comptime @hasDecl(root, "dependencies")) {
            const dep_args: workspace.Options = .{ .target = target, .optimize = .ReleaseSmall };
            module.addImport("fw_core", workspace.dependency(b, "fw_core", dep_args).module("fw_core"));
            module.addImport("ra8_hal", workspace.dependency(b, "ra8_hal", dep_args).module("ra8_hal"));
            module.addImport("ra8_regs", workspace.dependency(b, "ra8_hal", dep_args).module("ra8_regs"));
        }
    }
    const object = b.addObject(.{ .name = std.fs.path.stem(source.path), .root_module = module });
    object.bundle_compiler_rt = false;
    return object.getEmittedBin();
}
