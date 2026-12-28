//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary W5A->W5C C-ABI bridge for `ra8_tz_secure_boot` when built with
//! `build_options.emit_board_bridge = true`.
//!
//! `ra8_tz_secure_boot` is already archive-free and all callers in the tree
//! invoke `ra8_tz_secure_boot.abi.*` directly in Zig.
//!
//! W5C removal: drop `emit_board_bridge` and `pb.staticLib("ra8_tz_secure_boot", ...)`
//! from `build/workspace/ra8_pkgs.zig` and delete this file.

const build_options = @import("build_options");
const tz = @import("tz_secure_boot.zig");

const emit_board_bridge = @hasDecl(build_options, "emit_board_bridge") and build_options.emit_board_bridge;

fn cPartitionApply(cfg: ?*const tz.partition.Partition) callconv(.c) tz.regs.ErrCode {
    return tz.ra8_tz_partition_apply(cfg);
}

fn cPsarSetNs(psar_addr: usize, ns_mask: u32, out_seen: ?*u32) callconv(.c) tz.regs.ErrCode {
    return tz.ra8_tz_psar_set_ns(psar_addr, ns_mask, out_seen);
}

fn cSecureBootJumpNs(ns_vector_table: ?[*]const u32) callconv(.c) tz.regs.ErrCode {
    return tz.ra8_tz_secure_boot_jump_ns(ns_vector_table);
}

comptime {
    if (emit_board_bridge) {
        @export(&cPartitionApply, .{ .name = "ra8_tz_partition_apply" });
        @export(&cPsarSetNs, .{ .name = "ra8_tz_psar_set_ns" });
        @export(&cSecureBootJumpNs, .{ .name = "ra8_tz_secure_boot_jump_ns" });
    }
}
