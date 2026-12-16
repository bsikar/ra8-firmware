//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package providing:
//!   - ESP-Hosted SPI transport framing & fixed-schema RPC protobuf codec (`ra8_c6proto`)
//!   - C-ABI protobuf-c + esp-hosted RPC compatibility archive (`ra8_c6proto_compat`)
//!   - RA8D2 + ThreadX SPI/GPIO/RTOS pure-Zig port archives (`ra8_esp_hosted_host`, `ra8_esp_hosted_port`)
//!   - Generated header directories (`c6proto_headers`, `c6proto_idf_headers`) from `.h.in` templates

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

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
    needs_tx: bool = false,
    host: bool = true,
};

const units = [_]UnitSpec{
    .{ .name = "pins", .source = "src/ra8_esp_hosted_pins.zig" },
    .{ .name = "fmt", .source = "src/ra8_esp_hosted_fmt.zig" },
    .{ .name = "log", .source = "src/ra8_esp_hosted_log.zig" },
    .{ .name = "osi_absent", .source = "src/ra8_esp_hosted_osi_absent.zig" },
    .{ .name = "spi", .source = "src/ra8_esp_hosted_spi.zig" },
    .{ .name = "gpio_edge", .source = "src/ra8_esp_hosted_gpio_edge.zig", .needs_tx = true },
    .{ .name = "gpio", .source = "src/ra8_esp_hosted_gpio.zig" },
    .{ .name = "rtos_pool", .source = "src/ra8_esp_hosted_rtos_pool.zig", .needs_tx = true },
    .{ .name = "rtos_sync", .source = "src/ra8_esp_hosted_rtos_sync.zig", .needs_tx = true },
    .{ .name = "rtos", .source = "src/ra8_esp_hosted_rtos.zig", .needs_tx = true },
    .{ .name = "osi", .source = "src/ra8_esp_hosted_osi.zig" },
    .{ .name = "port", .source = "src/ra8_esp_hosted_port.zig" },
    .{ .name = "c6link", .source = "src/ra8_esp_hosted_c6link.zig", .host = false },
};

const PortModules = struct {
    abi: *std.Build.Module,
    tx: *std.Build.Module,
};

fn createPortModules(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    unwind: ?std.lang.UnwindTables,
) PortModules {
    const err_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("err");
    const soc_mod = b.dependency("soc_ra8", .{ .target = target, .optimize = optimize }).module("soc_ra8");

    const abi_mod = b.createModule(.{
        .root_source_file = b.path("src/esp_hosted_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    abi_mod.addImport("err", err_mod);
    abi_mod.addImport("soc_ra8", soc_mod);

    const tx_mod = b.createModule(.{
        .root_source_file = b.path("src/esp_hosted_tx.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });

    return .{ .abi = abi_mod, .tx = tx_mod };
}

fn addUnitModule(
    b: *std.Build,
    spec: UnitSpec,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    unwind: ?std.lang.UnwindTables,
    port_mods: PortModules,
) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = b.path(spec.source),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    mod.addImport("esp_hosted_abi", port_mods.abi);
    if (spec.needs_tx) mod.addImport("esp_hosted_tx", port_mods.tx);
    return mod;
}

fn addPortArchive(
    b: *std.Build,
    name: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    include_target_only: bool,
) *std.Build.Step.Compile {
    const is_freestanding = target.result.os.tag == .freestanding;
    const unwind: ?std.lang.UnwindTables = if (is_freestanding) .none else null;
    const port_mods = createPortModules(b, target, optimize, unwind);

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
        const mod = addUnitModule(b, spec, target, optimize, unwind, port_mods);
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

fn registerHeaders(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.OptimizeMode) void {
    const c6link = b.dependency("fw_c6link", .{ .target = target, .optimize = optimize });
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
}

fn registerTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    mod: *std.Build.Module,
    compat_mod: *std.Build.Module,
) void {
    const test_step = b.step("test", "Run ra8_c6proto unit, compat, and esp_hosted_port tests");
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
        test_mod.addImport("ra8_c6proto", mod);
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
    const host_mods = createPortModules(b, target, optimize, null);
    for ([_][]const u8{ "pins", "fmt", "rtos", "port" }) |uname| {
        for (units) |spec| {
            if (std.mem.eql(u8, spec.name, uname)) {
                esph_test_mod.addImport(uname, addUnitModule(b, spec, target, optimize, null, host_mods));
            }
        }
    }
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = esph_test_mod })).step);
}

fn installStaticLib(
    b: *std.Build,
    name: []const u8,
    root_mod: *std.Build.Module,
) void {
    const lib = b.addLibrary(.{
        .name = name,
        .linkage = .static,
        .root_module = root_mod,
    });
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    lib.bundle_compiler_rt = false;
    b.installArtifact(lib);
}

fn registerFreestandingCheck(b: *std.Build) void {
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
        .name = "ra8_c6proto_m85",
        .linkage = .static,
        .root_module = m85_mod,
    });
    m85_lib.link_function_sections = true;
    m85_lib.link_data_sections = true;
    m85_lib.bundle_compiler_rt = false;
    const check_m85 = b.step("check-freestanding", "Verify freestanding thumb/cortex_m85 compilation");
    check_m85.dependOn(&m85_lib.step);
    check_m85.dependOn(&addPortArchive(b, "ra8_esp_hosted_port_m85", m85_target, .ReleaseSmall, true).step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;
    const unwind: ?std.lang.UnwindTables = if (is_freestanding) .none else null;

    registerHeaders(b, target, optimize);

    const mod = b.addModule("ra8_c6proto", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    installStaticLib(b, "ra8_c6proto", mod);

    const compat_mod = b.createModule(.{
        .root_source_file = b.path("src/rpc_compat.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    compat_mod.addImport("ra8_c6proto", mod);
    installStaticLib(b, "ra8_c6proto_compat", compat_mod);

    if (is_freestanding) {
        b.installArtifact(addPortArchive(b, "ra8_esp_hosted_port", target, optimize, true));
    } else {
        b.installArtifact(addPortArchive(b, "ra8_esp_hosted_host", target, optimize, false));
    }

    registerFreestandingCheck(b);
    if (!is_freestanding) {
        registerTests(b, target, optimize, mod, compat_mod);
    }
}
