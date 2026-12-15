//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package providing:
//!   - ESP-Hosted SPI transport framing & fixed-schema RPC protobuf codec (`ra8_zig_c6proto`)
//!   - C-ABI protobuf-c + esp-hosted RPC compatibility archive (`ra8_zig_c6proto_compat`)
//!   - RA8D2 + ThreadX SPI/GPIO/RTOS port archives (`ra8_esp_hosted_host`, `ra8_esp_hosted_port`)
//!   - Generated header directories (`c6proto_headers`, `c6proto_idf_headers`) from `.h.in` templates

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const HeaderCopy = struct { src: []const u8, dst: []const u8 };

const wire_header_copies = [_]HeaderCopy{
    .{ .src = "c6proto_inc/esp_hosted_header.h.in", .dst = "esp_hosted_header.h" },
    .{ .src = "c6proto_inc/esp_hosted_host_fw_ver.h.in", .dst = "esp_hosted_host_fw_ver.h" },
    .{ .src = "c6proto_inc/esp_hosted_interface.h.in", .dst = "esp_hosted_interface.h" },
    .{ .src = "c6proto_inc/esp_hosted_os_abstraction.h.in", .dst = "esp_hosted_os_abstraction.h" },
    .{ .src = "c6proto_inc/esp_hosted_power_save.h.in", .dst = "esp_hosted_power_save.h" },
    .{ .src = "c6proto_inc/esp_hosted_rpc.pb-c.h.in", .dst = "esp_hosted_rpc.pb-c.h" },
    .{ .src = "c6proto_inc/esp_hosted_transport.h.in", .dst = "esp_hosted_transport.h" },
    .{ .src = "c6proto_inc/esp_hosted_transport_config.h.in", .dst = "esp_hosted_transport_config.h" },
    .{ .src = "c6proto_inc/esp_hosted_transport_init.h.in", .dst = "esp_hosted_transport_init.h" },
    .{ .src = "c6proto_inc/protobuf_c.h.in", .dst = "protobuf-c/protobuf-c.h" },
    .{ .src = "c6proto_inc/transport_drv.h.in", .dst = "transport_drv.h" },
};

const port_header_copies = [_]HeaderCopy{
    .{ .src = "inc/port_esp_hosted_host_bt_config.h.in", .dst = "port_esp_hosted_host_bt_config.h" },
    .{ .src = "inc/port_esp_hosted_host_config.h.in", .dst = "port_esp_hosted_host_config.h" },
    .{ .src = "inc/port_esp_hosted_host_config_features.h.in", .dst = "port_esp_hosted_host_config_features.h" },
    .{ .src = "inc/port_esp_hosted_host_config_transports.h.in", .dst = "port_esp_hosted_host_config_transports.h" },
    .{ .src = "inc/port_esp_hosted_host_log.h.in", .dst = "port_esp_hosted_host_log.h" },
    .{ .src = "inc/port_esp_hosted_host_openthread.h.in", .dst = "port_esp_hosted_host_openthread.h" },
    .{ .src = "inc/port_esp_hosted_host_os.h.in", .dst = "port_esp_hosted_host_os.h" },
    .{ .src = "inc/port_esp_hosted_host_sdio.h.in", .dst = "port_esp_hosted_host_sdio.h" },
    .{ .src = "inc/port_esp_hosted_host_spi.h.in", .dst = "port_esp_hosted_host_spi.h" },
    .{ .src = "inc/port_esp_hosted_host_spi_hd.h.in", .dst = "port_esp_hosted_host_spi_hd.h" },
    .{ .src = "inc/port_esp_hosted_host_uart.h.in", .dst = "port_esp_hosted_host_uart.h" },
    .{ .src = "inc/port_esp_hosted_host_wifi_config.h.in", .dst = "port_esp_hosted_host_wifi_config.h" },
    .{ .src = "inc/ra8_esp_hosted_c6link.h.in", .dst = "ra8_esp_hosted_c6link.h" },
    .{ .src = "inc/ra8_esp_hosted_fmt_internal.h.in", .dst = "ra8_esp_hosted_fmt_internal.h" },
    .{ .src = "inc/ra8_esp_hosted_gpio_internal.h.in", .dst = "ra8_esp_hosted_gpio_internal.h" },
    .{ .src = "inc/ra8_esp_hosted_log_internal.h.in", .dst = "ra8_esp_hosted_log_internal.h" },
    .{ .src = "inc/ra8_esp_hosted_osi_internal.h.in", .dst = "ra8_esp_hosted_osi_internal.h" },
    .{ .src = "inc/ra8_esp_hosted_pins.h.in", .dst = "ra8_esp_hosted_pins.h" },
    .{ .src = "inc/ra8_esp_hosted_port.h.in", .dst = "ra8_esp_hosted_port.h" },
    .{ .src = "inc/ra8_esp_hosted_port_internal.h.in", .dst = "ra8_esp_hosted_port_internal.h" },
    .{ .src = "inc/ra8_esp_hosted_rtos_internal.h.in", .dst = "ra8_esp_hosted_rtos_internal.h" },
    .{ .src = "inc/ra8_esp_hosted_spi_internal.h.in", .dst = "ra8_esp_hosted_spi_internal.h" },
    .{ .src = "inc/ra8_esp_hosted_tx_shim_internal.h.in", .dst = "ra8_esp_hosted_tx_shim_internal.h" },
    .{ .src = "inc/ra8_esp_hosted_tx_shim_sync_internal.h.in", .dst = "ra8_esp_hosted_tx_shim_sync_internal.h" },
};

const idf_compat_names = [_][]const u8{
    "endian.h",
    "esp_check.h",
    "esp_err.h",
    "esp_event_base.h",
    "esp_heap_caps.h",
    "esp_idf_version.h",
    "esp_log.h",
    "esp_mac.h",
    "sdkconfig.h",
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
    headers: std.Build.LazyPath,
    idf_headers: std.Build.LazyPath,
    tx_headers: ?std.Build.LazyPath,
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
    }

    tr.addIncludePath(roots.headers);
    tr.addIncludePath(roots.idf_headers);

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

    if (roots.tx_headers) |tx_inc| {
        tr.addSystemIncludePath(tx_inc);
    }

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
            .root_source_file = b.path("src/esp_hosted_root.zig"),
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
    const is_freestanding = target.result.os.tag == .freestanding;
    const unwind: ?std.lang.UnwindTables = if (is_freestanding) .none else null;

    const c6link = b.dependency("ra8_c6link", .{ .target = target, .optimize = optimize });
    const c6proto_headers = b.addNamedWriteFiles("c6proto_headers");
    for (wire_header_copies) |hc| {
        _ = c6proto_headers.addCopyFile(c6link.path(hc.src), hc.dst);
    }
    for (port_header_copies) |hc| {
        _ = c6proto_headers.addCopyFile(b.path(hc.src), hc.dst);
    }
    const c6proto_idf_headers = b.addNamedWriteFiles("c6proto_idf_headers");
    for (idf_compat_names) |nm| {
        const src = c6link.path(b.fmt("c6proto_inc/idf_compat/{s}.in", .{nm}));
        _ = c6proto_headers.addCopyFile(src, b.fmt("idf_compat/{s}", .{nm}));
        _ = c6proto_idf_headers.addCopyFile(src, nm);
    }

    const mod = b.addModule("ra8_zig_c6proto", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    const lib = b.addLibrary(.{
        .name = "ra8_zig_c6proto",
        .linkage = .static,
        .root_module = mod,
    });
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    lib.bundle_compiler_rt = false;
    b.installArtifact(lib);

    const compat_mod = b.createModule(.{
        .root_source_file = b.path("src/rpc_compat.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    compat_mod.addImport("ra8_zig_c6proto", mod);
    const compat_lib = b.addLibrary(.{
        .name = "ra8_zig_c6proto_compat",
        .linkage = .static,
        .root_module = compat_mod,
    });
    compat_lib.link_function_sections = true;
    compat_lib.link_data_sections = true;
    compat_lib.bundle_compiler_rt = false;
    b.installArtifact(compat_lib);

    const ra8_root = b.option([]const u8, "ra8-root", "Repository root override");
    const gcc_opt = b.option([]const u8, "gcc-include", "GCC freestanding include dir override");
    const libc_opt = b.option([]const u8, "libc-include", "Newlib include dir override");

    var tx_headers_path: ?std.Build.LazyPath = null;
    if (is_freestanding) {
        const tx_wf = b.addWriteFiles();
        const rtos_hdrs = [_][]const u8{
            "tx_api.h",
            "tx_port.h",
            "tx_thread.h",
            "tx_timer.h",
            "tx_trace.h",
            "tx_user.h",
        };
        for (rtos_hdrs) |hdr| {
            const rel = b.fmt("libs/ra8_zig_rtos/inc/{s}.in", .{hdr});
            const src_lp: std.Build.LazyPath = if (ra8_root) |root|
                .{ .cwd_relative = b.pathJoin(&.{ root, rel }) }
            else
                b.path(b.fmt("../../{s}", .{rel}));
            _ = tx_wf.addCopyFile(src_lp, hdr);
        }
        tx_headers_path = tx_wf.getDirectory();
    }
    const roots = Roots{
        .ra8_root = ra8_root,
        .headers = c6proto_headers.getDirectory(),
        .idf_headers = c6proto_idf_headers.getDirectory(),
        .tx_headers = tx_headers_path,
        .gcc_inc = if (is_freestanding) (gcc_opt orelse probeGccArg(b, "-print-file-name=include")) else gcc_opt,
        .libc_inc = if (is_freestanding) blk: {
            if (libc_opt) |p| break :blk p;
            break :blk b.pathJoin(&.{ probeGccArg(b, "-print-sysroot"), "include" });
        } else libc_opt,
    };

    if (is_freestanding) {
        const port_lib = addPortArchive(b, "ra8_esp_hosted_port", target, optimize, roots, true);
        b.installArtifact(port_lib);
    } else {
        const host_lib = addPortArchive(b, "ra8_esp_hosted_host", target, optimize, roots, false);
        b.installArtifact(host_lib);
    }

    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const m85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    });
    const m85_lib = b.addLibrary(.{
        .name = "ra8_zig_c6proto_m85",
        .linkage = .static,
        .root_module = m85_mod,
    });
    m85_lib.link_function_sections = true;
    m85_lib.link_data_sections = true;
    m85_lib.bundle_compiler_rt = false;
    const check_m85 = b.step("check-freestanding", "Verify freestanding thumb/cortex_m85 compilation");
    check_m85.dependOn(&m85_lib.step);

    if (!is_freestanding) {
        const test_step = b.step("test", "Run ra8_zig_c6proto unit, compat, and esp_hosted_port tests");
        const test_files = [_][]const u8{
            "tests/spi_frame_test.zig",
            "tests/wire_test.zig",
            "tests/rpc_codec_test.zig",
            "tests/fuzz_test.zig",
        };
        for (test_files) |path| {
            const test_mod = b.createModule(.{
                .root_source_file = b.path(path),
                .target = target,
                .optimize = optimize,
            });
            test_mod.addImport("ra8_zig_c6proto", mod);
            test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_mod })).step);
        }

        const compat_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/rpc_compat_test.zig"),
            .target = target,
            .optimize = optimize,
        });
        compat_test_mod.addImport("rpc_compat", compat_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = compat_test_mod })).step);

        const esph_test_mod = b.createModule(.{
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
                    esph_test_mod.addImport(uname, umod);
                }
            }
        }
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = esph_test_mod })).step);
    }
}
