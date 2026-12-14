const std = @import("std");
const graph = @import("build_graph");
const hello = graph.cpu1_txm_hello;

fn mentions(items: []const []const u8, needle: []const u8) bool {
    for (items) |item| {
        if (std.mem.indexOf(u8, item, needle) != null) return true;
    }
    return false;
}

test "modules link with zmod_module.ld and enter at demo_module_start" {
    try std.testing.expect(std.mem.endsWith(u8, hello.linker_script, "zmod_module.ld"));
    try std.testing.expect(mentions(&hello.link_flags, "-Wl,-e,demo_module_start"));
    try std.testing.expect(mentions(&hello.link_flags, "-nostartfiles"));
    try std.testing.expect(mentions(&hello.link_flags, "-mcpu=cortex-m33"));
    try std.testing.expectEqual(@as(u32, 0x444F4D5A), hello.preamble_id);
    try std.testing.expectEqualStrings(".txm_module", hello.module_section);
}

test "the module code is Zig" {
    try std.testing.expect(std.mem.endsWith(u8, hello.entry_source, ".zig"));
    try std.testing.expect(std.mem.startsWith(u8, hello.entry_source, "apps/board/threadx_modules/"));
}

test "every module a CPU1 image names is one the build knows" {
    for (graph.cross_apps) |app| {
        const image = app.cpu1 orelse continue;
        const wanted = image.txm_module orelse continue;
        const module = hello.find(wanted) orelse return error.UnknownModule;
        try std.testing.expectEqualStrings(wanted, module.name);
        try std.testing.expect(std.mem.endsWith(u8, module.entry_source, ".zig"));
    }
}

test "txm_manager_cpu1 packs the hello-world module and an unknown name finds nothing" {
    try std.testing.expectEqualStrings(hello.hello_world.entry_source, hello.find("txm_hello_m33").?.entry_source);
    try std.testing.expect(hello.find("txm_missing_m33") == null);
    for (graph.cross_apps) |app| {
        if (!std.mem.eql(u8, app.name, "txm_manager_cpu1")) continue;
        try std.testing.expectEqualStrings(hello.hello_world.name, app.cpu1.?.txm_module.?);
    }
}

test "txm_rpc_cpu1 packs the RPC module and only the two RPC images import ra8_rpc" {
    try std.testing.expectEqualStrings("txm_rpc_m33", hello.find("txm_rpc_m33").?.name);
    for (graph.cross_apps) |app| {
        const image = app.cpu1 orelse continue;
        const is_rpc = std.mem.eql(u8, app.name, "txm_rpc_cpu1");
        const refuses = std.mem.eql(u8, app.name, "txm_dual_mailbox");
        try std.testing.expectEqual(is_rpc or refuses, image.rpc);
        if (is_rpc) try std.testing.expectEqualStrings(hello.rpc.name, image.txm_module.?);
    }
}

test "txm_dual_mailbox packs client and server modules and helium sets use_fp" {
    try std.testing.expectEqualStrings("txm_dual_server_m33", hello.find("txm_dual_server_m33").?.name);
    try std.testing.expectEqualStrings("txm_dual_client_m33", hello.find("txm_dual_client_m33").?.name);
    try std.testing.expect(hello.helium.use_fp);
    try std.testing.expectEqual(graph.txm_module_target.Core.cortex_m85, hello.helium.core);
}
