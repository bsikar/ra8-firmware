//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for `fw_jof`, composing `jof_parse`, `jof_png`, `jof_audit`,
//! and `jof_produce` as pure-Zig modules.

pub const types = @import("jof_types.zig");
pub const parse = @import("jof_parse.zig");
pub const png = @import("jof_png.zig");
pub const audit = @import("jof_audit.zig");
pub const produce = @import("jof_produce.zig");

pub const bpp = produce.bpp;
pub const auditHash = audit.auditHash;
pub const auditRdU32 = audit.auditRdU32;
pub const internal_finish = produce.internal_finish;
pub const jof_audit = audit.jof_audit;
pub const jof_audit_requirements = audit.jof_audit_requirements;
pub const jof_memstore_pread = parse.jof_memstore_pread;
pub const jof_memstore_sink = parse.jof_memstore_sink;
pub const jof_parse = parse.jof_parse;
pub const jof_probe_dims = produce.jof_probe_dims;
pub const jof_produce = produce.jof_produce;
pub const jof_read_tile = parse.jof_read_tile;
pub const jof_stored_bound = parse.jof_stored_bound;
pub const jof_tile_dims = parse.jof_tile_dims;
pub const jof_webp_work_bytes = produce.jof_webp_work_bytes;
pub const jof_work_bytes = parse.jof_work_bytes;
pub const priv_jof_bump_take = parse.priv_jof_bump_take;
pub const priv_jof_on_geom = produce.priv_jof_on_geom;
pub const priv_jof_on_rows = produce.priv_jof_on_rows;
pub const priv_jof_prefix_pull = produce.priv_jof_prefix_pull;

comptime {
    _ = parse;
    _ = png;
    _ = audit;
    _ = produce;
}

test {
    _ = parse;
    _ = png;
    _ = audit;
    _ = produce;
}
