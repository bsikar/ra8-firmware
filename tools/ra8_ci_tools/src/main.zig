//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const tools = @import("ra8_ci_tools");

fn printUsage(w: *std.Io.Writer) !void {
    try w.writeAll(
        \\usage: ra8_ci_tools <subcommand> [args...]
        \\subcommands:
        \\  ci-config         Validate/resolve ci/ci-config.json & HIL lanes
        \\  partition         Compute & emit disjoint main CI build sets
        \\  affected          Compute affected host tests & EIL apps from git diff
        \\  dfu-enc-key       Provision/verify P-256 Extra-MRAM DFU key records
        \\  rot-patch-pubkey  Patch root_public_key in libs/security/ra8_rot/src/rot.zig
        \\  rot-keystore      Local versioned root-of-trust PEM keystore
        \\  wifi-provision    Emit pipe-only RA8NET1 Wi-Fi provisioning frame
        \\  --selftest        Run all built-in selftests
        \\
    );
    try w.flush();
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const alloc = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(alloc);

    var stdout_buf: [4096]u8 = undefined;
    var stderr_buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(io, &stdout_buf);
    var stderr = std.Io.File.stderr().writer(io, &stderr_buf);

    const repo_root = try tools.fs_util.resolveRepoRoot(alloc, io, init.environ_map.get("RA8_REPO_ROOT"));

    if (argv.len < 2) {
        try printUsage(&stdout.interface);
        return 0;
    }
    const sub = argv[1];
    const rest = argv[2..];

    if (std.mem.eql(u8, sub, "--selftest")) {
        var rc: u8 = 0;
        rc = @max(rc, try tools.ci_config.runSelftest(alloc, io, repo_root, &stdout.interface, &stderr.interface));
        rc = @max(rc, try tools.partition.runSelftest(alloc, io, repo_root, &stdout.interface, &stderr.interface));
        rc = @max(rc, try tools.affected.runSelftest(alloc, io, repo_root, &stdout.interface, &stderr.interface));
        rc = @max(rc, try tools.dfu_enc_key.runSelftest(alloc, io, &stdout.interface, &stderr.interface));
        rc = @max(rc, try tools.rot_keystore.runSelftest(alloc, io, &stdout.interface, &stderr.interface));
        rc = @max(rc, try tools.wifi_provision.runSelftest(alloc, &stdout.interface, &stderr.interface));
        return rc;
    }

    if (std.mem.eql(u8, sub, "ci-config")) {
        return try tools.ci_config.run(alloc, io, repo_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "partition")) {
        return try tools.partition.run(alloc, io, repo_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "affected")) {
        return try tools.affected.run(alloc, io, repo_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "dfu-enc-key")) {
        return try tools.dfu_enc_key.run(alloc, io, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "rot-patch-pubkey")) {
        return try tools.rot_keystore.runPatchPubkey(alloc, io, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "rot-keystore")) {
        return try tools.rot_keystore.runKeystore(alloc, io, init.environ_map, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "wifi-provision")) {
        return try tools.wifi_provision.run(alloc, io, init.environ_map, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "-h") or std.mem.eql(u8, sub, "--help")) {
        try printUsage(&stdout.interface);
        return 0;
    }

    try stderr.interface.print("ra8_ci_tools: unknown subcommand '{s}'\n", .{sub});
    try stderr.interface.flush();
    return 2;
}
