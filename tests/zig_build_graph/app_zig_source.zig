//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compile a first-party `.zig` source listed in an app's `app_sources`,
//! `extra_sources`, or `NsImage.zig_sources` using `translate-c` over the
//! target's exact `-I`, `-isystem`, and `-D` view.

const std = @import("std");
const middleware = @import("middleware.zig");
const pkg_path = @import("pkg_path.zig");

/// C headers translated for `.zig` port files wired via `app_sources` / `zig_sources`.
fn headersFor(path: []const u8) []const []const u8 {
    if (std.mem.endsWith(u8, path, "lx_fs_backend.zig")) {
        return &.{ "lx_fs_backend.h", "ra8_log.h" };
    }
    if (std.mem.endsWith(u8, path, "nx_ether_driver_ra8_eth.zig")) {
        return &.{
            "nx_ether_driver_ra8_eth.h",
            "nx_api.h",
            "nx_arp.h",
            "nx_ip.h",
            "nx_rarp.h",
            "ra8_attributes.h",
            "ra8_err.h",
            "ra8_eth.h",
            "tx_api.h",
        };
    }
    if (std.mem.endsWith(u8, path, "nx_ether_driver_c6.zig")) {
        return &.{
            "nx_ether_driver_c6.h",
            "nx_api.h",
            "nx_arp.h",
            "nx_ip.h",
            "nx_rarp.h",
            "ra8_attributes.h",
            "ra8_c6link.h",
            "ra8_esp_hosted_port.h",
            "tx_api.h",
        };
    }
    if (std.mem.endsWith(u8, path, "ra8_ipif.zig")) {
        return &.{"ra8_ipif.h"};
    }
    if (std.mem.endsWith(u8, path, "ra8_ipif_wifi.zig")) {
        return &.{"ra8_ipif_wifi.h"};
    }
    if (std.mem.endsWith(u8, path, "ux_dcd_ra8_usb.zig")) {
        return &.{
            "stdint.h",
            "string.h",
            "ra8_check.h",
            "ra8_elc_regs.h",
            "ra8_isr.h",
            "ra8_log.h",
            "ra8_usb_regs.h",
            "tx_api.h",
            "ux_api.h",
            "ux_dcd_ra8_usb.h",
            "ux_dcd_ra8_usb_internal.h",
            "ux_device_port.h",
            "ux_device_stack.h",
            "ux_system.h",
            "ux_utility.h",
        };
    }
    if (std.mem.endsWith(u8, path, "ux_device_class_storage_inquiry.zig")) {
        return &.{
            "stdint.h",
            "ra8_attributes.h",
            "ux_api.h",
            "ux_device_class_storage.h",
            "ux_device_stack.h",
            "ux_utility.h",
        };
    }
    return &.{};
}

/// Compile one `.zig` file inside an ARM cross image's own preprocessor view.
pub fn build(
    b: *std.Build,
    app_name: []const u8,
    source: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    gcc_path: []const u8,
    include_dirs: []const []const u8,
    middleware_system_dirs: []const []const u8,
    local_system_dirs: []const []const u8,
    defines: []const []const u8,
) std.Build.LazyPath {
    const module = b.createModule(.{
        .root_source_file = pkg_path.lazy(b, source),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
        .single_threaded = true,
    });
    addAppSiblingImports(b, module, source, target, optimize);
    const headers = headersFor(source);
    if (headers.len != 0) {
        const root = @import("root");
        if (comptime @hasDecl(root, "dependencies")) {
            if (b.lazyImport(@This(), "translate_c")) |translate_c| {
                if (b.lazyDependency("translate_c", .{})) |translate_c_dep| {
                    var text: std.ArrayList(u8) = .empty;
                    for (headers) |h| {
                        text.print(b.allocator, "#include \"{s}\"\n", .{h}) catch @panic("OOM");
                    }
                    const hdr_name = b.fmt("{s}_{s}_c.h", .{ app_name, std.fs.path.stem(source) });
                    const translator: translate_c.Translator = .init(translate_c_dep, .{
                        .c_source_file = b.addWriteFiles().add(hdr_name, text.items),
                        .target = target,
                        .optimize = optimize,
                        .link_libc = false,
                    });
                    translator.defineCMacro("static_assert", "_Static_assert");
                    translator.defineCMacro("alignas", "_Alignas");
                    translator.defineCMacro("alignof", "_Alignof");
                    translator.defineCMacro("nullptr", "((void*)0)");
                    if (std.mem.startsWith(u8, source, "libs/ra8_zig_usb/")) {
                        translator.defineCMacro("UX_SOURCE_CODE", "1");
                        translator.defineCMacro("UX_DEVICE_SIDE_ONLY", "1");
                    }
                    for (include_dirs) |dir| translator.addIncludePath(pkg_path.lazy(b, dir));
                    var seen_sys: std.ArrayList([]const u8) = .empty;
                    for (middleware_system_dirs) |dir| {
                        if (containsPath(include_dirs, dir) or containsPath(seen_sys.items, dir)) continue;
                        seen_sys.append(b.allocator, dir) catch @panic("OOM");
                        translator.addSystemIncludePath(pkg_path.lazy(b, dir));
                    }
                    for (local_system_dirs) |dir| {
                        if (containsPath(include_dirs, dir) or containsPath(seen_sys.items, dir)) continue;
                        seen_sys.append(b.allocator, dir) catch @panic("OOM");
                        translator.addSystemIncludePath(pkg_path.lazy(b, dir));
                    }
                    if (gcc_path.len > 0) {
                        translator.addSystemIncludePath(.{ .cwd_relative = gccInclude(b, gcc_path) });
                        translator.addSystemIncludePath(.{ .cwd_relative = libcInclude(b, gcc_path) });
                    } else {
                        translator.addSystemIncludePath(std.Build.LazyPath.zig_lib.path(b, "include"));
                    }
                    for (defines) |flag| {
                        if (middleware.splitDefine(flag)) |d| translator.defineCMacro(d.name, d.value);
                    }
                    module.addImport("c", translator.mod);
                }
            }
        }
    }
    const obj = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app_name, std.fs.path.stem(source) }),
        .root_module = module,
    });
    obj.bundle_compiler_rt = false;
    obj.link_function_sections = true;
    obj.link_data_sections = true;
    return obj.getEmittedBin();
}

fn gccInclude(b: *std.Build, gcc: []const u8) []const u8 {
    var code: u8 = 0;
    const out = b.runAllowFail(&.{ gcc, "-print-file-name=include" }, &code, .ignore) catch
        std.debug.panic("{s} -print-file-name=include failed", .{gcc});
    return std.mem.trim(u8, out, " \r\n");
}

fn libcInclude(b: *std.Build, gcc: []const u8) []const u8 {
    var code: u8 = 0;
    const out = b.runAllowFail(&.{ gcc, "-print-sysroot" }, &code, .ignore) catch
        std.debug.panic("{s} -print-sysroot failed", .{gcc});
    return b.pathJoin(&.{ std.mem.trim(u8, out, " \r\n"), "include" });
}

fn containsPath(haystack: []const []const u8, needle: []const u8) bool {
    for (haystack) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

pub fn addAppSiblingImports(
    b: *std.Build,
    module: *std.Build.Module,
    source: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const ereader_prefix = "apps/board/stand_alone/ereader/src/";
    if (!std.mem.startsWith(u8, source, ereader_prefix)) return;

    const er_types = b.createModule(.{
        .root_source_file = pkg_path.lazy(b, ereader_prefix ++ "er_types.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
        .single_threaded = true,
    });
    const er_nsc_guard = b.createModule(.{
        .root_source_file = pkg_path.lazy(b, ereader_prefix ++ "er_nsc_guard.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
        .single_threaded = true,
    });
    const er_figure_fixture = b.createModule(.{
        .root_source_file = pkg_path.lazy(b, ereader_prefix ++ "er_figure_fixture.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
        .single_threaded = true,
    });
    const lp_options_file = b.addWriteFiles().add(
        "lp_options.zig",
        "pub const emu_soak: bool = false;\npub const ns_xip: bool = false;\n",
    );
    const lp_options = b.createModule(.{
        .root_source_file = lp_options_file,
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
        .single_threaded = true,
    });
    const ns_reader = b.createModule(.{
        .root_source_file = pkg_path.lazy(b, ereader_prefix ++ "ns_reader.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
        .single_threaded = true,
    });
    ns_reader.addImport("lp_options", lp_options);
    ns_reader.addImport("er_types", er_types);
    ns_reader.addImport("er_nsc_guard", er_nsc_guard);
    ns_reader.addImport("er_figure_fixture", er_figure_fixture);

    module.addImport("er_types", er_types);
    module.addImport("er_nsc_guard", er_nsc_guard);
    module.addImport("er_figure_fixture", er_figure_fixture);
    module.addImport("lp_options", lp_options);
    module.addImport("ns_reader", ns_reader);
}
