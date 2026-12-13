//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `port/esp-hosted`: host archive for `tests/`, ARM target
//! archive for CMake (`-Dwith-port-archive=true`), and standalone unit tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const esp_hosted_subdirs = [_][]const u8{
    "host",
    "host/api/include",
    "host/api/priv",
    "host/drivers/transport",
    "host/drivers/transport/spi",
    "host/drivers/transport/sdio",
    "host/drivers/serial",
    "host/drivers/virtual_serial_if",
    "host/drivers/bt",
    "host/drivers/power_save",
    "host/drivers/rpc/core",
    "host/drivers/rpc/slaveif",
    "host/drivers/rpc/wrap",
    "host/utils",
    "common",
    "common/log",
    "common/mempool/include",
    "common/proto",
    "common/rpc",
    "common/transport",
    "common/utils",
};

const UnitSpec = struct {
    name: []const u8,
    source: []const u8,
    headers: []const []const u8,
    needs_tx: bool = false,
    host: bool = true,
};

const units = [_]UnitSpec{
    .{
        .name = "pins",
        .source = "src/ra8_esp_hosted_pins.zig",
        .headers = &.{ "stdint.h", "ra8_board_ek_ra8d2_connectors.h", "ra8_port_constants.h", "ra8_esp_hosted_pins.h" },
    },
    .{
        .name = "fmt",
        .source = "src/ra8_esp_hosted_fmt.zig",
        .headers = &.{ "stdint.h", "stddef.h", "stdarg.h", "ra8_attributes.h", "ra8_esp_hosted_fmt_internal.h" },
    },
    .{
        .name = "log",
        .source = "src/ra8_esp_hosted_log.zig",
        .headers = &.{
            "stdint.h",  "stddef.h",                      "stdarg.h",                      "esp_log.h",             "ra8_attributes.h",
            "ra8_log.h", "ra8_esp_hosted_fmt_internal.h", "ra8_esp_hosted_log_internal.h", "ra8_esp_hosted_port.h", "ra8_esp_hosted_rtos_internal.h",
        },
    },
    .{
        .name = "osi_absent",
        .source = "src/ra8_esp_hosted_osi_absent.zig",
        .headers = &.{
            "stdint.h",                      "stddef.h",                  "esp_hosted_os_abstraction.h",   "esp_log.h",
            "port_esp_hosted_host_config.h", "port_esp_hosted_host_os.h", "ra8_esp_hosted_osi_internal.h",
        },
    },
    .{
        .name = "spi",
        .source = "src/ra8_esp_hosted_spi.zig",
        .headers = &.{
            "stdint.h",                        "transport_drv.h",      "port_esp_hosted_host_os.h", "port_esp_hosted_host_spi.h",
            "ra8_board_ek_ra8d2_connectors.h", "ra8_err.h",            "ra8_esp_hosted_pins.h",     "ra8_esp_hosted_spi_internal.h",
            "ra8_gpio_constants.h",            "ra8_io_spi_bus.h",     "ra8_io_spi_bus_sci_spi.h",  "ra8_log.h",
            "ra8_pin_interface.h",             "ra8_port_constants.h", "ra8_port_utils.h",          "ra8_sci_spi.h",
            "ra8_spi.h",
        },
    },
    .{
        .name = "gpio_edge",
        .source = "src/ra8_esp_hosted_gpio_edge.zig",
        .headers = &.{
            "stdint.h",  "ra8_err.h",           "ra8_esp_hosted_gpio_internal.h", "ra8_icu_regs.h",
            "ra8_log.h", "ra8_pin_interface.h", "ra8_port_constants.h",
        },
        .needs_tx = true,
    },
    .{
        .name = "gpio",
        .source = "src/ra8_esp_hosted_gpio.zig",
        .headers = &.{
            "stdint.h",    "esp_hosted_power_save.h",        "port_esp_hosted_host_config.h", "port_esp_hosted_host_os.h",
            "ra8_err.h",   "ra8_esp_hosted_gpio_internal.h", "ra8_esp_hosted_pins.h",         "ra8_icu_regs.h",
            "ra8_log.h",   "ra8_pin_interface.h",            "ra8_port_constants.h",          "ra8_port_utils.h",
            "ra8_reset.h",
        },
    },
    .{
        .name = "rtos_pool",
        .source = "src/ra8_esp_hosted_rtos_pool.zig",
        .headers = &.{
            "stdint.h",  "stddef.h",                  "ra8_err.h", "ra8_esp_hosted_port.h", "ra8_esp_hosted_rtos_internal.h",
            "ra8_log.h", "port_esp_hosted_host_os.h",
        },
        .needs_tx = true,
    },
    .{
        .name = "rtos_sync",
        .source = "src/ra8_esp_hosted_rtos_sync.zig",
        .headers = &.{
            "stdint.h",  "stddef.h",                  "ra8_err.h", "ra8_esp_hosted_port.h", "ra8_esp_hosted_rtos_internal.h",
            "ra8_log.h", "port_esp_hosted_host_os.h",
        },
        .needs_tx = true,
    },
    .{
        .name = "rtos",
        .source = "src/ra8_esp_hosted_rtos.zig",
        .headers = &.{
            "stdint.h",                  "stddef.h",              "fw_if_clock.h",                  "ra8_board_ek_ra8d2_clock_profile.h",
            "ra8_err.h",                 "ra8_esp_hosted_port.h", "ra8_esp_hosted_rtos_internal.h", "ra8_log.h",
            "port_esp_hosted_host_os.h",
        },
        .needs_tx = true,
    },
    .{
        .name = "osi",
        .source = "src/ra8_esp_hosted_osi.zig",
        .headers = &.{
            "stdint.h",                      "stddef.h",                      "stdarg.h",                  "esp_hosted_os_abstraction.h", "esp_hosted_transport_config.h",
            "esp_log.h",                     "port_esp_hosted_host_config.h", "port_esp_hosted_host_os.h", "port_esp_hosted_host_spi.h",  "ra8_esp_hosted_gpio_internal.h",
            "ra8_esp_hosted_log_internal.h", "ra8_esp_hosted_osi_internal.h", "ra8_esp_hosted_pins.h",     "ra8_esp_hosted_port.h",       "ra8_esp_hosted_rtos_internal.h",
            "ra8_esp_hosted_spi_internal.h", "ra8_log.h",
        },
    },
    .{
        .name = "port",
        .source = "src/ra8_esp_hosted_port.zig",
        .headers = &.{
            "stdint.h",                       "ra8_esp_hosted_port.h",          "esp_hosted_os_abstraction.h",   "port_esp_hosted_host_config.h",
            "port_esp_hosted_host_os.h",      "ra8_esp_hosted_gpio_internal.h", "ra8_esp_hosted_osi_internal.h", "ra8_esp_hosted_pins.h",
            "ra8_esp_hosted_port_internal.h", "ra8_esp_hosted_rtos_internal.h", "ra8_esp_hosted_spi_internal.h", "ra8_port_constants.h",
            "ra8_log.h",                      "esp_log.h",
        },
    },
    .{
        .name = "c6link",
        .source = "src/ra8_esp_hosted_c6link.zig",
        .headers = &.{
            "stdint.h",                  "ra8_esp_hosted_c6link.h",    "esp_hosted_os_abstraction.h", "port_esp_hosted_host_config.h",
            "port_esp_hosted_host_os.h", "port_esp_hosted_host_spi.h", "ra8_c6link.h",                "ra8_c6link_transport.h",
            "ra8_err.h",                 "ra8_esp_hosted_port.h",      "transport_drv.h",
        },
        .host = false,
    },
};

const Roots = struct {
    ra8_root: ?[]const u8,
    esp_hosted: std.Build.LazyPath,
    protobuf_c: std.Build.LazyPath,
    threadx: ?std.Build.LazyPath,
    gcc_inc: ?[]const u8,
    libc_inc: ?[]const u8,

    fn repoPath(self: Roots, b: *std.Build, rel: []const u8) std.Build.LazyPath {
        if (self.ra8_root) |root| return .{ .cwd_relative = b.pathJoin(&.{ root, rel }) };
        return b.path(b.fmt("../../{s}", .{rel}));
    }
};

fn probeGccArg(b: *std.Build, arg: []const u8) []const u8 {
    var code: u8 = 0;
    const out = b.runAllowFail(&.{ "arm-none-eabi-gcc", arg }, &code, .ignore) catch
        std.debug.panic("arm-none-eabi-gcc {s} failed", .{arg});
    return std.mem.trim(u8, out, " \r\n");
}

fn resolveRoots(b: *std.Build, is_freestanding: bool) ?Roots {
    const ra8_root = b.option([]const u8, "ra8-root", "Repository root override");
    const esp_opt = b.option([]const u8, "esp-hosted-root", "Vendored esp-hosted root override");
    const pb_opt = b.option([]const u8, "protobuf-c-root", "Vendored protobuf-c root override");
    const tx_opt = b.option([]const u8, "threadx-root", "Vendored threadx root override");
    const gcc_opt = b.option([]const u8, "gcc-include", "GCC freestanding include dir override");
    const libc_opt = b.option([]const u8, "libc-include", "Newlib include dir override");

    const esp_path: std.Build.LazyPath = if (esp_opt) |p|
        .{ .cwd_relative = p }
    else
        (b.lazyDependency("esp_hosted", .{}) orelse return null).path(".");

    const pb_path: std.Build.LazyPath = if (pb_opt) |p|
        .{ .cwd_relative = p }
    else
        (b.lazyDependency("protobuf_c", .{}) orelse return null).path(".");

    var tx_path: ?std.Build.LazyPath = null;
    if (is_freestanding) {
        tx_path = if (tx_opt) |p|
            .{ .cwd_relative = p }
        else
            (b.lazyDependency("threadx", .{}) orelse return null).path(".");
    }

    return .{
        .ra8_root = ra8_root,
        .esp_hosted = esp_path,
        .protobuf_c = pb_path,
        .threadx = tx_path,
        .gcc_inc = if (is_freestanding) (gcc_opt orelse probeGccArg(b, "-print-file-name=include")) else gcc_opt,
        .libc_inc = if (is_freestanding) blk: {
            if (libc_opt) |p| break :blk p;
            break :blk b.pathJoin(&.{ probeGccArg(b, "-print-sysroot"), "include" });
        } else libc_opt,
    };
}

fn translateUnitHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    roots: Roots,
    spec: UnitSpec,
    is_freestanding: bool,
) ?*std.Build.Module {
    const tc_dep = b.lazyDependency("translate_c", .{}) orelse return null;
    var text: std.ArrayList(u8) = .empty;
    text.appendSlice(b.allocator, "#include <stdbool.h>\n") catch @panic("OOM");
    var tx_emitted = false;
    for (spec.headers) |hdr| {
        if (spec.needs_tx and !tx_emitted and !std.mem.startsWith(u8, hdr, "std")) {
            tx_emitted = true;
            if (is_freestanding) {
                text.appendSlice(b.allocator, "#include \"tx_api.h\"\n") catch @panic("OOM");
            } else {
                text.appendSlice(b.allocator, "#include \"ra8_esp_hosted_tx_shim_internal.h\"\n#include \"ra8_esp_hosted_tx_shim_sync_internal.h\"\n") catch @panic("OOM");
            }
        }
        text.print(b.allocator, "#include \"{s}\"\n", .{hdr}) catch @panic("OOM");
    }

    const tr: Translator = .init(tc_dep, .{
        .c_source_file = b.addWriteFiles().add(b.fmt("{s}_c.h", .{spec.name}), text.items),
        .target = target,
        .optimize = optimize,
        .link_libc = !is_freestanding,
        .default_init = true,
    });
    tr.defineCMacro("static_assert", "_Static_assert");
    tr.defineCMacro("alignas", "_Alignas");
    tr.defineCMacro("alignof", "_Alignof");
    tr.defineCMacro("nullptr", "((void*)0)");

    if (is_freestanding) {
        tr.defineCMacro("RA8_FREESTANDING", "1");
        tr.defineCMacro("TX_INCLUDE_USER_DEFINE_FILE", "1");
        tr.defineCMacro("RA8_THREADX_PORT", "1");
        if (roots.gcc_inc) |p| tr.addIncludePath(.{ .cwd_relative = p });
        if (roots.libc_inc) |p| tr.addSystemIncludePath(.{ .cwd_relative = p });
    } else {
        tr.defineCMacro("RA8_OFF_TARGET", "1");
        tr.defineCMacro("UNIT_TEST", "1");
        tr.addIncludePath(b.path("tests/inc"));
    }

    tr.addIncludePath(b.path("inc"));
    tr.addIncludePath(b.path("inc/idf_compat"));
    tr.addIncludePath(b.path("src"));

    const repo_incs = [_][]const u8{
        "libs/ra8_io/inc",
        "libs/ra8_c6link/inc",
        "libs/ra8_hal/inc",
        "libs/if/inc",
        "libs/ra8_core/inc",
        "libs/ra8_check/inc",
        "libs/ra8_board_ek_ra8d2/inc",
        "arch/armv8m/inc",
        "soc/ra8/inc",
    };
    for (repo_incs) |rel| tr.addIncludePath(roots.repoPath(b, rel));

    if (roots.threadx) |tx| {
        tr.addIncludePath(roots.repoPath(b, "port/threadx/inc"));
        tr.addSystemIncludePath(tx.path(b, "common/inc"));
        tr.addSystemIncludePath(tx.path(b, "ports/cortex_m85/gnu/inc"));
    }

    for (esp_hosted_subdirs) |sub| tr.addSystemIncludePath(roots.esp_hosted.path(b, sub));
    tr.addSystemIncludePath(roots.protobuf_c);
    return tr.mod;
}

fn addPortArchive(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    roots: Roots,
    include_target_only: bool,
) *std.Build.Step.Compile {
    const is_freestanding = target.result.os.tag == .freestanding;
    const unwind: ?std.lang.UnwindTables = if (is_freestanding) .none else null;

    const lib = b.addLibrary(.{
        .name = name,
        .linkage = .static,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
            .pic = true,
            .unwind_tables = unwind,
        }),
    });
    lib.bundle_compiler_rt = false;
    lib.link_function_sections = true;
    lib.link_data_sections = true;

    for (units) |spec| {
        if (!include_target_only and !spec.host) continue;
        const mod = b.createModule(.{
            .root_source_file = b.path(spec.source),
            .target = target,
            .optimize = optimize,
            .pic = true,
            .unwind_tables = unwind,
        });
        if (translateUnitHeaders(b, target, optimize, roots, spec, is_freestanding)) |c_mod| {
            mod.addImport("c", c_mod);
        }
        const obj = b.addObject(.{
            .name = b.fmt("{s}_{s}", .{ name, spec.name }),
            .root_module = mod,
        });
        obj.bundle_compiler_rt = false;
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        lib.root_module.addObject(obj);
    }
    return lib;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const with_port_archive = b.option(bool, "with-port-archive", "Build and install target ra8_esp_hosted_port archive") orelse false;
    const is_freestanding = target.result.os.tag == .freestanding;

    const roots = resolveRoots(b, is_freestanding) orelse return;

    if (!is_freestanding) {
        const host_lib = addPortArchive(b, "ra8_esp_hosted_host", target, optimize, roots, false);
        host_lib.installHeadersDirectory(b.path("inc"), "", .{});
        b.installArtifact(host_lib);

        const test_step = b.step("test", "Run Zig port/esp-hosted unit tests");
        const test_mod = b.createModule(.{
            .root_source_file = b.path("tests/esp_hosted_unit_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        for ([_][]const u8{ "pins", "fmt", "rtos", "port" }) |uname| {
            for (units) |spec| {
                if (std.mem.eql(u8, spec.name, uname)) {
                    const umod = b.createModule(.{
                        .root_source_file = b.path(spec.source),
                        .target = target,
                        .optimize = optimize,
                    });
                    if (translateUnitHeaders(b, target, optimize, roots, spec, false)) |c_mod| {
                        umod.addImport("c", c_mod);
                    }
                    test_mod.addImport(uname, umod);
                }
            }
        }
        const tests = b.addTest(.{ .root_module = test_mod });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }

    if (with_port_archive) {
        const port_lib = addPortArchive(b, "ra8_esp_hosted_port", target, optimize, roots, true);
        port_lib.installHeadersDirectory(b.path("inc"), "", .{});
        b.installArtifact(port_lib);
    }
}
