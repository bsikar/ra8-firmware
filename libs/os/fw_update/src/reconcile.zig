//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pointer-style entry points (Zig API; C-ABI exports retired) for `fw_reconcile`: desired-state companion version
//! reconciliation over `"RA8U"` bundle descriptors and injected hooks.

const Err = @import("err").Err;
const bundle = @import("bundle");
const rec = @import("reconcile");

const Policy = rec.Policy;
const NvState = rec.NvState;
const Report = rec.Report;
const Ops = rec.Ops;
pub fn fw_reconcile_nv_init(
    bundle_version: u32,
    descs_opt: ?[*]const bundle.ImageDesc,
    image_count: u16,
    out_state_opt: ?*NvState,
) u16 {
    const out_state = out_state_opt orelse return Err.null_ptr.raw();
    const descs = descs_opt orelse return Err.null_ptr.raw();
    if (image_count == 0 or image_count > bundle.max_images) return Err.invalid_arg.raw();
    return rec.nvInit(bundle_version, descs[0..image_count], out_state);
}

pub fn fw_reconcile_nv_validate(state_opt: ?*const NvState) u16 {
    const state = state_opt orelse return Err.null_ptr.raw();
    return rec.validateNv(state);
}

pub fn fw_reconcile_compute_backoff_ms(
    policy_opt: ?*const Policy,
    retries_used: u8,
    out_delay_opt: ?*u32,
) u16 {
    const out_delay = out_delay_opt orelse return Err.null_ptr.raw();
    const policy = policy_opt orelse return Err.null_ptr.raw();
    const delay = rec.computeBackoffMs(policy, retries_used) catch return Err.invalid_arg.raw();
    out_delay.* = delay;
    return Err.ok.raw();
}

pub fn fw_reconcile_boot(
    bundle_hdr_opt: ?*const bundle.Header,
    descs_opt: ?[*]const bundle.ImageDesc,
    policy_opt: ?*const Policy,
    ops_opt: ?*const Ops,
    out_report_opt: ?*Report,
) u16 {
    const out_report = out_report_opt orelse return Err.null_ptr.raw();
    const bundle_hdr = bundle_hdr_opt orelse return Err.null_ptr.raw();
    const descs = descs_opt orelse return Err.null_ptr.raw();
    const policy = policy_opt orelse return Err.null_ptr.raw();
    const ops = ops_opt orelse return Err.null_ptr.raw();
    const count: usize = @min(bundle_hdr.image_count, bundle.max_images);
    return rec.boot(bundle_hdr, descs[0..count], policy, ops, out_report);
}

test "fw_reconcile entry points guard null pointers and invalid image counts" {
    const testing = @import("std").testing;
    var nv: NvState = undefined;
    var descs: [1]bundle.ImageDesc = undefined;
    var delay: u32 = 0;
    try testing.expectEqual(Err.null_ptr.raw(), fw_reconcile_nv_init(1, &descs, 1, null));
    try testing.expectEqual(Err.invalid_arg.raw(), fw_reconcile_nv_init(1, &descs, 0, &nv));
    try testing.expectEqual(Err.null_ptr.raw(), fw_reconcile_nv_validate(null));
    try testing.expectEqual(Err.null_ptr.raw(), fw_reconcile_compute_backoff_ms(null, 0, &delay));
}
