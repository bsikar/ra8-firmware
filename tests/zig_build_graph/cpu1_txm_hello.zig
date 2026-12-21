//! ZMOD relocatable modules for CPU1 (Cortex-M33) and CPU0 (Cortex-M85)
//! (`RA8FW-1621`). All modules link against `zmod_module.ld` and pack via
//! `zmod_pack`.

const std = @import("std");
const workspace = @import("workspace/all.zig");
const middleware = @import("middleware.zig");
const module_object = @import("txm_module_object.zig");
const target = @import("txm_module_target.zig");
const lld_toolchain = @import("lld_toolchain.zig");

pub const step_description = "Build the hello-world ZMOD module for CPU1 (Cortex-M33) as arm/txm_hello_m33.elf";

pub const Module = struct {
    name: []const u8,
    entry_source: []const u8,
    core: module_object.Core = .cortex_m33,
    api: bool = false,
    use_fp: bool = false,
    stack_size: ?u32 = null,
};

pub const hello_world = Module{
    .name = "txm_hello_m33",
    .entry_source = "apps/board/threadx_modules/txm_hello_m33/module_start.zig",
};

pub const fault = Module{
    .name = "txm_fault_m33",
    .entry_source = "apps/board/threadx_modules/txm_fault_m33/module_start.zig",
};

pub const table = Module{
    .name = "txm_table_m33",
    .entry_source = "tests/zig_build_graph/txm_module_probes/table.zig",
};

pub const rpc = Module{
    .name = "txm_rpc_m33",
    .entry_source = "apps/board/threadx_modules/txm_rpc_cpu1/src/module_start.zig",
};

pub const helium = Module{
    .name = "txm_helium_m85",
    .entry_source = "apps/board/threadx_modules/txm_helium_m85/module_start.zig",
    .core = .cortex_m85,
    .use_fp = true,
};

pub const dual_server = Module{
    .name = "txm_dual_server_m33",
    .entry_source = "apps/board/threadx_modules/txm_dual_mailbox/src/server_module.zig",
};

pub const dual_client = Module{
    .name = "txm_dual_client_m33",
    .entry_source = "apps/board/threadx_modules/txm_dual_mailbox/src/client_module.zig",
};

pub const tour = Module{
    .name = "txm_tour_m33",
    .entry_source = "apps/board/threadx_modules/txm_tour_m33/module_start.zig",
    .stack_size = 4096,
    .api = true,
};

pub const translate = Module{
    .name = "txm_translate_m33",
    .entry_source = "apps/board/threadx_modules/txm_translate_m33/module_start.zig",
    .stack_size = 4096,
    .api = true,
};

pub const touch_led = Module{
    .name = "txm_touch_led_m33",
    .entry_source = "apps/board/threadx_modules/txm_touch_led_m33/module_start.zig",
    .stack_size = 4096,
    .api = true,
};

pub const modules = [_]Module{ hello_world, fault, table, rpc, helium, dual_server, dual_client, tour, translate, touch_led };

pub const name = hello_world.name;
pub const entry_source = hello_world.entry_source;

pub fn find(wanted: []const u8) ?Module {
    for (modules) |module| {
        if (std.mem.eql(u8, module.name, wanted)) return module;
    }
    return null;
}

pub const linker_script = module_object.linker_script;
pub const entry_symbol = module_object.entry_symbol;
pub const preamble_id: u32 = 0x444F4D5A; // "ZMOD"
pub const module_section = ".txm_module";

pub const link_flags = [_][]const u8{
    "-mcpu=cortex-m33",
    "-mthumb",
    "-mfloat-abi=hard",
    "-mfpu=fpv5-sp-d16",
    "-nostdlib",
    "-nostartfiles",
    "-Wl,-e," ++ entry_symbol,
    "-Wl,-z,noexecstack",
    "-Wl,--no-warn-rwx-segments",
};

pub const Artifacts = struct {
    elf: std.Build.LazyPath,
    bin: std.Build.LazyPath,
    map: ?std.Build.LazyPath,
};

pub fn add(
    b: *std.Build,
    step: *std.Build.Step,
    base: middleware.Toolchain,
    objcopy: []const u8,
    link_zigcc: ?lld_toolchain.Config,
    module: Module,
) Artifacts {
    const built = image(b, base, objcopy, link_zigcc, module);
    const outputs = [_]struct { ?std.Build.LazyPath, []const u8 }{
        .{ built.elf, "elf" }, .{ built.bin, "bin" }, .{ built.map, "map" },
    };
    for (outputs) |artifact| {
        const path = artifact[0] orelse continue;
        step.dependOn(&b.addInstallFileWithDir(
            path,
            .{ .custom = "arm" },
            b.fmt("{s}.{s}", .{ module.name, artifact[1] }),
        ).step);
    }
    return built;
}

pub fn image(
    b: *std.Build,
    base: middleware.Toolchain,
    objcopy: []const u8,
    link_zigcc: ?lld_toolchain.Config,
    module: Module,
) Artifacts {
    const ctx: module_object.Context = .{
        .gnu = .{ .gcc = base.gcc, .ar = base.ar, .objcopy = objcopy },
        .core = module.core,
        .base = base,
        .link_with_lld = link_zigcc != null,
    };
    const root = module_object.rootModule(b, ctx.core, module.entry_source);
    if (module.api) root.addImport("fw_app_api", workspace.dependency(b, "fw_app", .{}).module("app_api"));
    const entry = module_object.object(b, ctx, module.name, root);
    const elf = module_object.link(b, ctx, module.name, entry, null, module.stack_size);
    const bin = module_object.packZmod(b, elf, b.fmt("{s}.bin", .{module.name}), module.stack_size, module.use_fp);
    return .{ .elf = elf, .bin = bin, .map = null };
}

pub fn pack(
    b: *std.Build,
    link_zigcc: ?lld_toolchain.Config,
    objcopy: []const u8,
    module: Module,
    bin: std.Build.LazyPath,
) std.Build.LazyPath {
    return lld_toolchain.packBinaryObject(
        b,
        link_zigcc,
        objcopy,
        module_section,
        bin,
        b.fmt("{s}_module.o", .{module.name}),
    );
}
