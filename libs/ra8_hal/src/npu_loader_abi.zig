//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for `.npub` Vela blob loader (RA8FW-1530), replacing
//! ra8_npu_loader.c.

const common = @import("abi_common.zig");
const loader = @import("internal/npu_loader.zig");
const npu = @import("internal/npu.zig");

const tag = "NPU-LOAD";

const Ops = struct {
    pub fn err(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
};

export fn ra8_npu_load(blob: ?*const anyopaque, blob_bytes: u32, arena: ?*const loader.NpuArena, out_job: ?*npu.NpuJob) u16 {
    return loader.load(Ops{}, blob, blob_bytes, arena, out_job);
}

export fn ra8_npu_arena_bytes(blob: ?*const anyopaque, blob_bytes: u32, out_bytes: ?*u32) u16 {
    return loader.arenaBytes(Ops{}, blob, blob_bytes, out_bytes);
}

export fn ra8_npu_model_from_flash(window: ?*const loader.NpuFlashWindow, xip_offset: u32, blob_bytes: u32, out_entry: ?*loader.NpuModelEntry) u16 {
    return loader.modelFromFlash(Ops{}, window, xip_offset, blob_bytes, out_entry);
}

export fn ra8_npu_shared_arena_bytes(table: ?*const loader.NpuModelTable, out_bytes: ?*u32) u16 {
    return loader.sharedArenaBytes(Ops{}, table, out_bytes);
}

export fn ra8_npu_table_load(table: ?*const loader.NpuModelTable, model_index: u32, shared_arena: ?*const loader.NpuArena, out_job: ?*npu.NpuJob) u16 {
    return loader.tableLoad(Ops{}, table, model_index, shared_arena, out_job);
}
