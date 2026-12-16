//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compile a first-party `.zig` source listed in an app's `app_sources`,
//! `extra_sources`, or `NsImage.zig_sources` using `translate-c` over the
//! target's exact `-I`, `-isystem`, and `-D` view.

const std = @import("std");
const middleware = @import("middleware.zig");
const pkg_path = @import("pkg_path.zig");

fn hasDefine(defines: []const []const u8, name: []const u8) bool {
    for (defines) |flag| {
        if (middleware.splitDefine(flag)) |d| {
            if (std.mem.eql(u8, d.name, name)) return true;
        }
    }
    return false;
}

fn addPureZigImports(
    b: *std.Build,
    module: *std.Build.Module,
    source: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    defines: []const []const u8,
) void {
    const root = @import("root");
    if (!comptime @hasDecl(root, "dependencies")) return;
    const dep_args = .{ .target = target, .optimize = optimize };

    if (std.mem.endsWith(u8, source, "lx_fs_backend.zig")) {
        module.addImport("fw_core", b.dependency("fw_core", dep_args).module("fw_core"));
        module.addImport("fw_fs", b.dependency("fw_fs", dep_args).module("fw_fs"));
        return;
    }
    if (std.mem.endsWith(u8, source, "ux_dcd_ra8_usb.zig")) {
        module.addImport("fw_core", b.dependency("fw_core", dep_args).module("fw_core"));
        module.addImport("ra8_hal", b.dependency("ra8_hal", dep_args).module("ra8_hal"));
        module.addImport("soc_ra8", b.dependency("soc_ra8", dep_args).module("soc_ra8"));
        module.addImport("ra8_usb_pal", b.dependency("ra8_usb_pal", dep_args).module("ra8_usb_pal"));
        module.addImport("ux_compat_types", b.dependency("ra8_usb_core", dep_args).module("ux_compat_types"));
        const opts = b.addOptions();
        opts.addOption(bool, "polled_only", hasDefine(defines, "RA8_USB_POLLED_ONLY"));
        opts.addOption(bool, "ns_alias", hasDefine(defines, "RA8_PERIPH_NS_ALIAS"));
        opts.addOption(bool, "log_info", hasDefine(defines, "RA8_LOG_INFO"));
        module.addImport("usb_dcd_options", opts.createModule());
        return;
    }
    if (std.mem.endsWith(u8, source, "ux_device_class_storage_inquiry.zig")) {
        module.addImport("ux_compat_types", b.dependency("ra8_usb_core", dep_args).module("ux_compat_types"));
        return;
    }
    if (std.mem.startsWith(u8, source, "libs/ra8_tcpip/src/")) {
        const tcpip_dep = b.dependency("ra8_tcpip", dep_args);
        module.addImport("fw_core", b.dependency("fw_core", dep_args).module("fw_core"));
        module.addImport("fw_wifi", b.dependency("fw_wifi", dep_args).module("fw_wifi"));
        module.addImport("fw_c6link", b.dependency("fw_c6link", dep_args).module("fw_c6link"));
        module.addImport("ra8_hal", b.dependency("ra8_hal", dep_args).module("ra8_hal"));
        module.addImport("ra8_io", b.dependency("ra8_io", dep_args).module("ra8_io"));
        module.addImport("ra8_net_pal", b.dependency("ra8_net_pal", dep_args).module("ra8_net_pal"));
        module.addImport("netx_compat_types", tcpip_dep.module("netx_compat_types"));
        module.addImport("nx_ether_common", tcpip_dep.module("nx_ether_common"));
    }
}

/// C headers translated for `.zig` port files wired via `app_sources` / `zig_sources`.
fn headersFor(_: []const u8) []const []const u8 {
    return &.{};
}

fn addTranslatedCImport(
    b: *std.Build,
    module: *std.Build.Module,
    app_name: []const u8,
    source: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    gcc_path: []const u8,
    include_dirs: []const []const u8,
    middleware_system_dirs: []const []const u8,
    local_system_dirs: []const []const u8,
    defines: []const []const u8,
) void {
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
                    if (std.mem.startsWith(u8, source, "libs/ra8_usb_core/")) {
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
    addPureZigImports(b, module, source, target, optimize, defines);
    addTranslatedCImport(b, module, app_name, source, target, optimize, gcc_path, include_dirs, middleware_system_dirs, local_system_dirs, defines);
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
