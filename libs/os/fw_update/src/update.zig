//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pointer-style entry points for `fw_update` (Zig API only; the C-ABI export
//! surface was retired, no archive is built): exposes the shared declarative
//! stage -> verify -> commit -> confirm/rollback session engine over caller-
//! injected storage, crypto, rollback, and commit interfaces.

const Err = @import("err").Err;
const pl = @import("pipeline");
const sess = @import("session");

const Cfg = sess.Cfg;
const VerifyReq = sess.VerifyReq;
const Session = sess.Session;
pub fn fw_update_decl_canonical(transport_raw: u8, out_decl_opt: ?*pl.PipelineDecl) u16 {
    const out = out_decl_opt orelse return Err.null_ptr.raw();
    const t = pl.Transport.fromRaw(transport_raw) orelse return Err.invalid_arg.raw();
    out.* = pl.canonicalDecl(t);
    return Err.ok.raw();
}

pub fn fw_update_stage_is_terminal(stage_raw: u8) bool {
    const st = pl.Stage.fromRaw(stage_raw) orelse return false;
    return pl.stageIsTerminal(st);
}

pub fn fw_update_init(session_opt: ?*Session, cfg_opt: ?*const Cfg) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    const cfg = cfg_opt orelse return Err.null_ptr.raw();
    return sess.init(session, cfg);
}

pub fn fw_update_stage_begin(session_opt: ?*Session, total_bytes: u32) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    return sess.stageBegin(session, total_bytes);
}

pub fn fw_update_stage_write(
    session_opt: ?*Session,
    offset: u32,
    data_opt: ?[*]const u8,
    len: u32,
) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    const data = data_opt orelse return Err.null_ptr.raw();
    return sess.stageWrite(session, offset, data[0..len]);
}

pub fn fw_update_stage_finish(session_opt: ?*Session) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    return sess.stageFinish(session);
}

pub fn fw_update_verify(
    session_opt: ?*Session,
    req_opt: ?*const VerifyReq,
    scratch_opt: ?[*]u8,
    scratch_cap: u32,
) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    const req = req_opt orelse return Err.null_ptr.raw();
    const scratch_ptr = scratch_opt orelse return Err.null_ptr.raw();
    if (scratch_cap == 0) return Err.invalid_size.raw();
    return sess.verify(session, req, scratch_ptr[0..scratch_cap]);
}

pub fn fw_update_commit(session_opt: ?*Session, seq_or_bank: u32) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    return sess.commit(session, seq_or_bank);
}

pub fn fw_update_confirm(session_opt: ?*Session) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    return sess.confirm(session);
}

pub fn fw_update_rollback(session_opt: ?*Session, reason: u16) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    return sess.rollback(session, reason);
}

test "fw_update entry points guard null session and buffer pointers" {
    const testing = @import("std").testing;
    var byte = [_]u8{0x42};
    try testing.expectEqual(Err.null_ptr.raw(), fw_update_stage_write(null, 0, &byte, 1));
    try testing.expectEqual(Err.null_ptr.raw(), fw_update_stage_finish(null));
}
