//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported entry points for `fw_update`: exposes the shared declarative
//! stage -> verify -> commit -> confirm/rollback session engine over caller-
//! injected storage, crypto, rollback, and commit interfaces.

const Err = @import("err").Err;
const pl = @import("pipeline");
const sess = @import("session");

const Cfg = sess.Cfg;
const VerifyReq = sess.VerifyReq;
const Session = sess.Session;
pub export fn fw_update_decl_canonical(transport_raw: u8, out_decl_opt: ?*pl.PipelineDecl) callconv(.c) u16 {
    const out = out_decl_opt orelse return Err.null_ptr.raw();
    const t = pl.Transport.fromRaw(transport_raw) orelse return Err.invalid_arg.raw();
    out.* = pl.canonicalDecl(t);
    return Err.ok.raw();
}

pub export fn fw_update_stage_is_terminal(stage_raw: u8) callconv(.c) bool {
    const st = pl.Stage.fromRaw(stage_raw) orelse return false;
    return pl.stageIsTerminal(st);
}

pub export fn fw_update_init(session_opt: ?*Session, cfg_opt: ?*const Cfg) callconv(.c) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    const cfg = cfg_opt orelse return Err.null_ptr.raw();
    return sess.init(session, cfg);
}

pub export fn fw_update_stage_begin(session_opt: ?*Session, total_bytes: u32) callconv(.c) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    return sess.stageBegin(session, total_bytes);
}

pub export fn fw_update_stage_write(
    session_opt: ?*Session,
    offset: u32,
    data_opt: ?[*]const u8,
    len: u32,
) callconv(.c) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    const data = data_opt orelse return Err.null_ptr.raw();
    return sess.stageWrite(session, offset, data, len);
}

pub export fn fw_update_stage_finish(session_opt: ?*Session) callconv(.c) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    return sess.stageFinish(session);
}

pub export fn fw_update_verify(
    session_opt: ?*Session,
    req_opt: ?*const VerifyReq,
    scratch_opt: ?[*]u8,
    scratch_cap: u32,
) callconv(.c) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    const req = req_opt orelse return Err.null_ptr.raw();
    const scratch_ptr = scratch_opt orelse return Err.null_ptr.raw();
    if (scratch_cap == 0) return Err.invalid_size.raw();
    return sess.verify(session, req, scratch_ptr[0..scratch_cap]);
}

pub export fn fw_update_commit(session_opt: ?*Session, seq_or_bank: u32) callconv(.c) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    return sess.commit(session, seq_or_bank);
}

pub export fn fw_update_confirm(session_opt: ?*Session) callconv(.c) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    return sess.confirm(session);
}

pub export fn fw_update_rollback(session_opt: ?*Session, reason: u16) callconv(.c) u16 {
    const session = session_opt orelse return Err.null_ptr.raw();
    return sess.rollback(session, reason);
}
