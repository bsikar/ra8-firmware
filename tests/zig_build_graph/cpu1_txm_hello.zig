//! The hello-world ThreadX module for CPU1, the RA8D2's Cortex-M33 (RA8FW-430,
//! under RA8FW-290): the first module image a CPU1 Module Manager can load.
//!
//! It is built the way upstream's GNU module sample is
//! (`ports_module/cortex_m3/gnu/example_build/build_threadx_module_sample.bat`):
//! the module preamble and `gcc_setup` assembled position independent, the
//! module's own code, and the module library, linked with the module linker
//! script and entered at the thread shell. The M33 port ships the preamble
//! and `gcc_setup` but no script, so the linker script is the M3 sample's; its
//! FLASH/RAM origins are link addresses only, since `gcc_setup` rebases the
//! GOT and data on the addresses the manager loads the module at.
//!
//! The module's code is Zig, not C. Zig emits an `.ARM.exidx` cantunwind
//! entry the module script never places, so it is stripped from the entry
//! object before the link. `zig build txm-hello-m33` installs
//! `arm/txm_hello_m33.{elf,bin,map}`. A CPU1 image that names a module in
//! `txm_module` links that module's binary packed into `.txm_module` (`pack`,
//! RA8FW-431). Every module builds the same way and differs only in its name
//! and its Zig start thread (`Module`, RA8FW-458).

const std = @import("std");
const middleware = @import("middleware.zig");
const pkg_path = @import("pkg_path.zig");
const cpu1_image = @import("cpu1_image.zig");
const cpu1_txm_lib = @import("cpu1_txm_lib.zig");
const module_object = @import("txm_module_object.zig");
const zigcc_toolchain = @import("zigcc_toolchain.zig");

pub const step_description = "Build the hello-world ThreadX module for CPU1 (Cortex-M33) as arm/txm_hello_m33.elf";

/// One CPU1 module: the name its outputs carry and its Zig start thread.
pub const Module = struct {
    name: []const u8,
    entry_source: []const u8,
    /// Build the start thread through Zig's C backend and gcc with the
    /// module flags, and link the rebase pass and table (RA8FW-539). A
    /// module that keeps any address in its data, or whose code addresses
    /// its own data, needs this: the native recipe gives a data reference
    /// nothing to rebase (RA8FW-1023). One that keeps no data at all, like
    /// the two below, is built natively as before.
    through_c: bool = false,
    /// The core the module runs on. Only a module built through C can be
    /// for the M85 (RA8FW-820); the native recipe is M33 only.
    core: module_object.Core = .cortex_m33,
    /// The module binds the typed shims of `ra8_app_api_t`
    /// (libs/ra8_app/src/internal/api/module.zig) and drives the call
    /// table (RA8FW-1023).
    api: bool = false,
    /// The start-thread stack size the module's preamble declares, in
    /// bytes. The package's example preamble carries 1024; a module built
    /// through C runs gcc frames and the resident image's handlers on that
    /// thread, so it declares what it needs (RA8FW-1023).
    stack_size: ?u32 = null,
};

/// The hello-world module, and the one the `txm-hello-m33` step installs.
pub const hello_world = Module{
    .name = "txm_hello_m33",
    .entry_source = "apps/board/threadx_modules/txm_hello_m33/module_start.zig",
};

/// The negative case: a module whose start thread stores outside its MPU
/// regions, for txm_fault_cpu1 (RA8FW-459).
pub const fault = Module{
    .name = "txm_fault_m33",
    .entry_source = "apps/board/threadx_modules/txm_fault_m33/module_start.zig",
};

/// The module that keeps a table of function pointers in its data and
/// reports what it computes through it, for txm_table_cpu1 (RA8FW-539).
pub const table = Module{
    .name = "txm_table_m33",
    .entry_source = "tests/zig_build_graph/txm_module_probes/table.zig",
    .through_c = true,
};

/// The module that calls a resident-image service through ra8_rpc over
/// ThreadX queues, for txm_rpc_cpu1 (RA8FW-544). Its client and transport
/// reach their queues through vtables in its data, so it goes through C.
pub const rpc = Module{
    .name = "txm_rpc_m33",
    .entry_source = "apps/board/threadx_modules/txm_rpc_cpu1/src/module_start.zig",
    .through_c = true,
};

/// The M85 module with MVE that checks its own Q0-Q7 and VPR across
/// preemption, for txm_helium_m85 (RA8FW-820, under RA8FW-428).
pub const helium = Module{
    .name = "txm_helium_m85",
    .entry_source = "apps/board/threadx_modules/txm_helium_m85/module_start.zig",
    .through_c = true,
    .core = .cortex_m85,
};

/// txm_dual_mailbox's CPU1 module (RA8FW-849): the `ra8_rpc` server the
/// M85's module calls over the mailbox. Like `rpc`, its server reaches its
/// queues through vtables in its data, so it goes through C.
pub const dual_server = Module{
    .name = "txm_dual_server_m33",
    .entry_source = "apps/board/threadx_modules/txm_dual_mailbox/src/server_module.zig",
    .through_c = true,
};

/// txm_dual_mailbox's M85 module (RA8FW-842): the client that calls
/// `dual_server` over the mailbox, then asks it to fault. Through C for the
/// same reason as `rpc`; M33 code, which the M85's manager runs as it ran
/// txm_rpc_m33.
pub const dual_client = Module{
    .name = "txm_dual_client_m33",
    .entry_source = "apps/board/threadx_modules/txm_dual_mailbox/src/client_module.zig",
    .through_c = true,
};

/// The tour of `ra8_app_api_t`: a module that binds the typed shims and
/// drives every request the table defines, then exits (RA8FW-1023). Its
/// pixels buffer lives in the module's data and its code addresses it
/// directly, so it goes through C for the rebase pass.
pub const tour = Module{
    .name = "txm_tour_m33",
    .entry_source = "apps/board/threadx_modules/txm_tour_m33/module_start.zig",
    .stack_size = 4096,
    .through_c = true,
    .api = true,
};

/// The translation module's shell (RA8FW-680): the module app the
/// translation job runs under, packaged with display and storage and no
/// network. Its shell keeps data statics and drives the typed shims, so it
/// builds through C like the tour.
pub const translate = Module{
    .name = "txm_translate_m33",
    .entry_source = "apps/board/threadx_modules/txm_translate_m33/module_start.zig",
    .stack_size = 4096,
    .through_c = true,
    .api = true,
};

/// The legible touch-to-LED demo module (RA8FW-1262): packed with
/// `display | led` capabilities.
pub const touch_led = Module{
    .name = "txm_touch_led_m33",
    .entry_source = "apps/board/threadx_modules/txm_touch_led_m33/module_start.zig",
    .stack_size = 4096,
    .through_c = true,
    .api = true,
};

/// Every module an image can name in `txm_module`.
pub const modules = [_]Module{ hello_world, fault, table, rpc, helium, dual_server, dual_client, tour, translate, touch_led };

pub const name = hello_world.name;
pub const entry_source = hello_world.entry_source;

/// The module called `wanted`, or null when there is none.
pub fn find(wanted: []const u8) ?Module {
    for (modules) |module| {
        if (std.mem.eql(u8, module.name, wanted)) return module;
    }
    return null;
}
pub const preamble = "pkg:threadx/ports_module/cortex_m33/gnu/example_build/txm_module_preamble.S";
pub const gcc_setup = "pkg:threadx/ports_module/cortex_m33/gnu/example_build/gcc_setup.s";
// The M33 module link script is the repo's own copy of ThreadX's sample
// module script: the module's data region must carry the manager's per-thread
// kernel stacks (RA8FW-1023), which the upstream sample does not size for.
pub const linker_script = "port/threadx/ld/sample_threadx_module.ld";

/// The module's entry: the shell that sets up the GOT, then runs the start
/// thread the preamble names.
pub const entry_symbol = "_txm_module_thread_shell_entry";

/// The first word of every module image, upstream's preamble ID ("MODU").
pub const preamble_id: u32 = 0x4D4F4455;

/// The section a CPU1 image's linker script places the packed module in.
pub const module_section = ".txm_module";

/// What objcopy removes from the Zig entry object.
pub const strip_args = [_][]const u8{ "-R", ".ARM.exidx", "-R", ".rel.ARM.exidx" };

/// The module link: the M33 target, no start files or libraries, the shell
/// as the entry.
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

/// The CPU1 target flags with the module PIC flags appended, for the
/// preamble and `gcc_setup`.
pub fn asmFlags(allocator: std.mem.Allocator) []const []const u8 {
    var flags: std.ArrayList([]const u8) = .empty;
    flags.appendSlice(allocator, &cpu1_image.target_flags) catch @panic("OOM");
    flags.appendSlice(allocator, &cpu1_txm_lib.pic_flags) catch @panic("OOM");
    return flags.toOwnedSlice(allocator) catch @panic("OOM");
}

/// The module's link outputs. A module built through C has no map.
pub const Artifacts = struct {
    elf: std.Build.LazyPath,
    bin: std.Build.LazyPath,
    map: ?std.Build.LazyPath,
};

/// Builds `module`, installs its ELF, binary and map under `arm/`, and
/// returns them for a later step (txm_ra8app.zig packs the binary).
pub fn add(
    b: *std.Build,
    step: *std.Build.Step,
    base: middleware.Toolchain,
    objcopy: []const u8,
    link_zigcc: ?zigcc_toolchain.Config,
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

/// Links `module` and converts it to a raw binary.
pub fn image(
    b: *std.Build,
    base: middleware.Toolchain,
    objcopy: []const u8,
    link_zigcc: ?zigcc_toolchain.Config,
    module: Module,
) Artifacts {
    if (module.through_c) return imageThroughC(b, base, objcopy, link_zigcc, module);
    if (module.core != .cortex_m33) @panic("a module for the M85 must be built through C");
    const archive = middleware.add(b, cpu1_txm_lib.txm_m33, cpu1_txm_lib.toolchain(b.allocator, base));
    const flags = asmFlags(b.allocator);

    const link = if (link_zigcc != null) blk: {
        const r = b.addSystemCommand(&.{ b.graph.zig_exe, "ld.lld" });
        r.addArgs(&.{ "-e", entry_symbol, "-z", "noexecstack", "--no-check-sections" });
        break :blk r;
    } else blk: {
        const r = b.addSystemCommand(&.{base.gcc});
        r.addArgs(&link_flags);
        break :blk r;
    };
    link.addPrefixedFileArg("-T", pkg_path.lazy(b, linker_script));
    const map = link.addPrefixedOutputFileArg(zigcc_toolchain.mapPrefix(link_zigcc), b.fmt("{s}.map", .{module.name}));
    link.addArg("-o");
    const elf = link.addOutputFileArg(b.fmt("{s}.elf", .{module.name}));
    link.addFileArg(assemble(b, base.gcc, flags, preamble, "txm_module_preamble.o"));
    link.addFileArg(assemble(b, base.gcc, flags, gcc_setup, "gcc_setup.o"));
    link.addFileArg(zigEntry(b, link_zigcc, objcopy, module));
    link.addFileArg(archive);

    const bin = zigcc_toolchain.objcopyTo(b, link_zigcc, objcopy, "binary", &.{}, elf, b.fmt("{s}.bin", .{module.name}));
    return .{ .elf = elf, .bin = bin, .map = map };
}

/// The same, for a module whose Zig goes through C: txm_module_object.zig's
/// recipe, with the toolchain this graph already drives.
fn imageThroughC(
    b: *std.Build,
    base: middleware.Toolchain,
    objcopy: []const u8,
    link_zigcc: ?zigcc_toolchain.Config,
    module: Module,
) Artifacts {
    const ctx: module_object.Context = .{
        .gnu = .{ .gcc = base.gcc, .ar = base.ar, .objcopy = objcopy },
        .core = module.core,
        .base = base,
        .link_with_lld = link_zigcc != null,
    };
    const root = module_object.rootModule(b, ctx.core, module.entry_source);
    if (module.api) root.addImport("ra8_app_api", appApiModuleCore(b, ctx.core));
    const entry = module_object.object(b, ctx, module.name, root);
    const elf = module_object.link(b, ctx, module.name, entry, null, module.stack_size);
    const bin = zigcc_toolchain.objcopyTo(b, link_zigcc, objcopy, "binary", &.{}, elf, b.fmt("{s}.bin", .{module.name}));
    return .{ .elf = elf, .bin = bin, .map = null };
}

/// `module`'s binary as a relocatable object whose one section is
/// `module_section`, for a CPU1 image to link.
pub fn pack(
    b: *std.Build,
    link_zigcc: ?zigcc_toolchain.Config,
    objcopy: []const u8,
    module: Module,
    bin: std.Build.LazyPath,
) std.Build.LazyPath {
    return zigcc_toolchain.packBinaryObject(
        b,
        link_zigcc,
        objcopy,
        module_section,
        bin,
        b.fmt("{s}_module.o", .{module.name}),
    );
}

fn assemble(b: *std.Build, gcc: []const u8, flags: []const []const u8, source: []const u8, object: []const u8) std.Build.LazyPath {
    const run = if (gcc.len > 0)
        b.addSystemCommand(&.{gcc})
    else blk: {
        const r = b.addSystemCommand(&.{
            b.graph.zig_exe,
            "cc",
            "--target=thumb-freestanding-eabihf",
            zigcc_toolchain.cpuTargetArg(.cortex_m33),
        });
        break :blk r;
    };
    if (gcc.len > 0) {
        run.addArgs(flags);
    } else {
        for (flags) |flag| {
            if (std.mem.startsWith(u8, flag, "-mcpu=") or
                std.mem.eql(u8, flag, "-mthumb") or
                std.mem.eql(u8, flag, "-mfloat-abi=hard") or
                std.mem.eql(u8, flag, "-mfpu=fpv5-sp-d16"))
            {
                continue;
            }
            run.addArg(flag);
        }
    }
    run.addArg("-c");
    run.addFileArg(pkg_path.lazy(b, source));
    run.addArg("-o");
    return run.addOutputFileArg(object);
}

/// The Zig start thread as one object for the M33, its unwind index removed.
fn zigEntry(
    b: *std.Build,
    link_zigcc: ?zigcc_toolchain.Config,
    objcopy: []const u8,
    module: Module,
) std.Build.LazyPath {
    const root = b.createModule(.{
        .root_source_file = b.path(module.entry_source),
        .target = b.resolveTargetQuery(cpu1_image.zig_target_query),
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    });
    if (module.api) root.addImport("ra8_app_api", appApiModule(b));
    const object = b.addObject(.{ .name = b.fmt("{s}_entry", .{module.name}), .root_module = root });
    return zigcc_toolchain.stripSections(
        b,
        link_zigcc,
        objcopy,
        &.{ ".ARM.exidx", ".rel.ARM.exidx" },
        object.getEmittedBin(),
        b.fmt("{s}_entry.o", .{module.name}),
    );
}

/// The module's side of `ra8_app_api_t`: the typed shims a module binds,
/// built for the M33 like the module itself (RA8FW-1023).
fn appApiModule(b: *std.Build) *std.Build.Module {
    return appApiModuleCore(b, .cortex_m33);
}

/// The same shims built for `core`, the way a module built through C is
/// (RA8FW-1023).
fn appApiModuleCore(b: *std.Build, core: module_object.Core) *std.Build.Module {
    _ = core;
    return b.dependency("ra8_app", .{}).module("app_api");
}
