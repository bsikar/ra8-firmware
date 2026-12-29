//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig OTA orchestration state machine and signature-verification engine.
//!
//! Pipeline contract alignment (`docs/design/unified_update_pipeline.md`):
//! - `checkForUpdate` -> PREFLIGHT (HTTPS/RAM JSON manifest pull)
//! - `downloadToInactiveBank` -> STAGE (chunked flash writes)
//! - `verifySignature` -> VERIFY (rehash + bound metadata ECDSA; failure skips COMMIT)
//! - `commitAndReboot` -> COMMIT (bank swap + optional Zig reset hook)

const std = @import("std");
const Err = @import("err").Err;
const pl = @import("pipeline");
const sess = @import("session");
const bn = @import("bundle");
const impl = @import("internal/root.zig");
const ota_pl = @import("ota_pipeline.zig");

pub const parse = @import("ota_parse.zig");
pub const internal = impl;

const fw_core = @import("fw_core");

pub const ErrorLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
var error_log_hook: ?ErrorLogFn = null;

pub fn setErrorLogHook(hook: ?ErrorLogFn) void {
    error_log_hook = hook;
    parse.setErrorLogHook(hook);
}

fn emitError(tag_str: [*:0]const u8, message: [*:0]const u8) void {
    if (error_log_hook) |hook| {
        hook(tag_str, message);
        return;
    }
    fw_core.log.emitError(tag_str, message);
}
const tag = "fw_ota";

fn refuseNull(message: [:0]const u8) u16 {
    emitError(tag, message.ptr);
    return impl.err.null_ptr;
}

/// Encapsulated runtime state of the OTA state machine (no exported C globals).
pub const RuntimeState = struct {
    state: u8 = impl.state.idle,
    cfg: impl.Cfg = .{},
    initialized: bool = false,
    buf: [@as(usize, impl.chunk_bytes)]u8 = @splat(0),
    manifest: impl.Manifest = .{},
    manifest_valid: bool = false,
    bytes_done: u32 = 0,
    last_err: u16 = impl.err.ok,
    pipeline: ota_pl.State = .{},
    reset_hook: ?impl.ResetHook = null,
};

var runtime: RuntimeState = .{};

/// Return a read-only view of the current OTA runtime state.
pub fn stateView() *const RuntimeState {
    return &runtime;
}

/// Mutable access to OTA runtime state for white-box state-machine tests.
pub fn stateMut() *RuntimeState {
    return &runtime;
}

/// Expose shared-pipeline session diagnostics to tests.
pub fn pipelineState() *const ota_pl.State {
    return &runtime.pipeline;
}

/// Register or clear the Zig reset hook called by `commitAndReboot`.
pub fn setResetHook(hook: ?impl.ResetHook) void {
    runtime.reset_hook = hook;
}

/// Transition the OTA state machine and notify any registered progress callback.
pub fn setState(new_state: u8, e: u16) void {
    runtime.state = new_state;
    runtime.last_err = e;
    if (runtime.cfg.on_progress) |on_progress| {
        const snap = impl.Progress{
            .state = new_state,
            .bytes_done = runtime.bytes_done,
            .bytes_total = impl.progressTotal(runtime.manifest_valid, runtime.manifest.image_size_bytes),
            .last_err = e,
        };
        on_progress(&snap);
    }
}

fn drain(dst: []u8, out_n: *u32) u16 {
    const cap: u32 = @intCast(dst.len);
    var total: u32 = 0;
    var guard: u32 = 0;
    while (guard < cap +% 1) : (guard += 1) {
        if (impl.drainFilled(total, cap)) break;
        var got: u32 = 0;
        const e = runtime.cfg.net.read.?(
            runtime.cfg.net.ctx,
            dst[total..].ptr,
            cap - total,
            &got,
        );
        if (e != impl.err.ok) return e;
        if (got == 0) break;
        if (got > cap - total) return impl.err.invalid_size;
        total += got;
    }
    out_n.* = total;
    return impl.err.ok;
}

fn fetchManifestPayload(out_got: *u32) u16 {
    var content_len: u32 = 0;
    var e = runtime.cfg.net.open.?(
        runtime.cfg.net.ctx,
        @ptrCast(&runtime.cfg.manifest_url),
        &content_len,
    );
    if (e != impl.err.ok) return e;
    if (impl.manifestPayloadTooLarge(content_len)) {
        _ = runtime.cfg.net.close.?(runtime.cfg.net.ctx);
        return impl.err.invalid_size;
    }
    var got: u32 = 0;
    e = drain(runtime.buf[0..impl.manifest_max_bytes], &got);
    _ = runtime.cfg.net.close.?(runtime.cfg.net.ctx);
    if (e != impl.err.ok) return e;
    if (got >= impl.manifest_max_bytes) return impl.err.invalid_size;
    runtime.buf[got] = 0;
    out_got.* = got;
    return impl.err.ok;
}

pub fn init(cfg_or_null: ?*const impl.Cfg) u16 {
    if (runtime.initialized) return impl.err.invalid_state;
    const e = parse.validateCfg(cfg_or_null);
    if (e != impl.err.ok) return e;
    const cfg_ptr = cfg_or_null.?;
    if (std.mem.indexOfScalar(u8, &cfg_ptr.manifest_url, 0) == null) return impl.err.invalid_arg;
    runtime.cfg = cfg_ptr.*;
    const pl_err = runtime.pipeline.initSession(&runtime.cfg);
    if (pl_err != impl.err.ok) {
        runtime.cfg = .{};
        return pl_err;
    }
    runtime.state = impl.state.idle;
    runtime.manifest_valid = false;
    runtime.bytes_done = 0;
    runtime.last_err = impl.err.ok;
    runtime.initialized = true;
    return impl.err.ok;
}

pub fn deinit() u16 {
    runtime.initialized = false;
    runtime.state = impl.state.idle;
    runtime.manifest_valid = false;
    runtime.bytes_done = 0;
    runtime.last_err = impl.err.ok;
    runtime.pipeline.reset();
    runtime.cfg = .{};
    return impl.err.ok;
}

pub fn getState() u8 {
    return runtime.state;
}

pub fn checkForUpdate(out_manifest_or_null: ?*impl.Manifest) u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    const out_manifest = out_manifest_or_null orelse return refuseNull("out_manifest");
    if (runtime.state != impl.state.idle) return impl.err.invalid_state;
    setState(impl.state.checking, impl.err.ok);

    var got: u32 = 0;
    var e = fetchManifestPayload(&got);
    if (e != impl.err.ok) {
        setState(impl.state.failed, e);
        return e;
    }

    e = parse.manifestDecode(runtime.buf[0..got], out_manifest);
    if (e != impl.err.ok) {
        setState(impl.state.failed, e);
        return e;
    }
    runtime.manifest = out_manifest.*;
    runtime.manifest_valid = true;
    setState(impl.state.idle, impl.err.ok);
    return impl.err.ok;
}

fn downloadChunk(total: u32) u16 {
    const want = impl.chunkWant(total - runtime.bytes_done);
    var got: u32 = 0;
    var e = drain(runtime.buf[0..want], &got);
    if (e != impl.err.ok) return e;
    if (got == 0) return impl.err.hw_error;
    const bundle_start = (runtime.bytes_done == 0 and
        total >= bn.header_bytes and
        got >= 4 and
        std.mem.readInt(u32, runtime.buf[0..4], .little) == bn.magic);
    if (!runtime.pipeline.bundle_mode and !bundle_start) {
        e = runtime.cfg.crypto.sha256_update.?(runtime.cfg.crypto.ctx, &runtime.buf, got);
        if (e != impl.err.ok) return e;
    }
    e = sess.stageWrite(&runtime.pipeline.session, runtime.bytes_done, runtime.buf[0..got]);
    if (e != impl.err.ok) return e;
    runtime.bytes_done += got;
    return impl.err.ok;
}

fn prepareBank(manifest: *const impl.Manifest) u16 {
    if (manifest.image_size_bytes > 0) {
        const begin_err = sess.stageBegin(&runtime.pipeline.session, manifest.image_size_bytes);
        if (begin_err != impl.err.ok) return begin_err;
    } else {
        const erase_err = runtime.cfg.flash.erase.?(
            runtime.cfg.flash.ctx,
            runtime.cfg.flash.inactive_bank_addr,
            0,
        );
        if (erase_err != impl.err.ok) return erase_err;
    }
    return runtime.cfg.crypto.sha256_init.?(runtime.cfg.crypto.ctx);
}

fn downloadLoop(manifest: *const impl.Manifest) u16 {
    var chunks: u32 = 0;
    var e: u16 = impl.err.ok;
    while (runtime.bytes_done < manifest.image_size_bytes) {
        if (chunks >= impl.max_chunks) {
            e = impl.err.hw_error;
            break;
        }
        e = downloadChunk(manifest.image_size_bytes);
        if (e != impl.err.ok) break;
        chunks += 1;
    }
    return e;
}

pub fn downloadToInactiveBank(manifest_or_null: ?*const impl.Manifest) u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    const manifest = manifest_or_null orelse return refuseNull("manifest");
    if (impl.downloadStateInvalid(impl.state.idle, impl.state.downloading, runtime.state)) {
        return impl.err.invalid_state;
    }
    if (std.mem.indexOfScalar(u8, &manifest.image_url, 0) == null) {
        setState(impl.state.failed, impl.err.invalid_arg);
        return impl.err.invalid_arg;
    }
    const sz_err = impl.manifestSizeStatus(manifest.image_size_bytes);
    if (sz_err != impl.err.ok) {
        setState(impl.state.failed, sz_err);
        return sz_err;
    }
    if (impl.imageExceedsBank(manifest.image_size_bytes, runtime.cfg.flash.bank_size_bytes)) {
        setState(impl.state.failed, impl.err.invalid_size);
        return impl.err.invalid_size;
    }
    if (runtime.bytes_done > manifest.image_size_bytes) {
        runtime.bytes_done = 0;
    }

    if (impl.freshDownload(runtime.bytes_done)) {
        const prepared = prepareBank(manifest);
        if (prepared != impl.err.ok) {
            runtime.bytes_done = 0;
            setState(impl.state.failed, prepared);
            return prepared;
        }
    }

    var content_len: u32 = 0;
    var e = runtime.cfg.net.open.?(
        runtime.cfg.net.ctx,
        @ptrCast(&manifest.image_url),
        &content_len,
    );
    if (e != impl.err.ok) {
        runtime.bytes_done = 0;
        setState(impl.state.failed, e);
        return e;
    }
    setState(impl.state.downloading, impl.err.ok);

    e = downloadLoop(manifest);
    _ = runtime.cfg.net.close.?(runtime.cfg.net.ctx);

    if (e != impl.err.ok) {
        runtime.bytes_done = 0;
        setState(impl.state.failed, e);
        return e;
    }
    if (manifest.image_size_bytes > 0) {
        const fin_err = sess.stageFinish(&runtime.pipeline.session);
        if (fin_err != impl.err.ok) {
            setState(impl.state.failed, fin_err);
            return fin_err;
        }
    }
    setState(impl.state.verifying, impl.err.ok);
    return impl.err.ok;
}

pub fn verifySignature(manifest_or_null: ?*const impl.Manifest) u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    const manifest = manifest_or_null orelse return refuseNull("manifest");
    if (runtime.state != impl.state.verifying) return impl.err.invalid_state;

    runtime.pipeline.session.cfg.pubkey_handle = runtime.cfg.pubkey_handle;

    if (runtime.pipeline.bundle_mode) {
        var hdr: bn.Header = undefined;
        var descs: [bn.max_images]bn.ImageDesc = undefined;
        const b_err = bn.verifyBundleSession(
            &runtime.pipeline.session,
            0,
            &runtime.buf,
            &hdr,
            &descs,
        );
        if (b_err != impl.err.ok) {
            setState(impl.state.failed, b_err);
            return b_err;
        }
        setState(impl.state.committing, impl.err.ok);
        return impl.err.ok;
    }

    if (runtime.pipeline.session.stage != @backingInt(pl.Stage.staged)) {
        setState(impl.state.failed, impl.err.invalid_state);
        return impl.err.invalid_state;
    }

    const parsed_version = parseManifestVersion(&manifest.version) orelse {
        setState(impl.state.failed, impl.err.invalid_arg);
        return impl.err.invalid_arg;
    };
    if (manifest.signature_len == 0 or manifest.signature_len > impl.signature_max_bytes) {
        setState(impl.state.failed, impl.err.invalid_size);
        return impl.err.invalid_size;
    }

    const size_le = impl.sizeLe(manifest.image_size_bytes);
    const meta_len = impl.version_str_bytes + impl.url_max_bytes + impl.size_field_bytes;
    var meta_prefix: [meta_len]u8 = undefined;
    @memcpy(meta_prefix[0..impl.version_str_bytes], &manifest.version);
    @memcpy(meta_prefix[impl.version_str_bytes..][0..impl.url_max_bytes], &manifest.image_url);
    @memcpy(
        meta_prefix[impl.version_str_bytes + impl.url_max_bytes ..][0..impl.size_field_bytes],
        &size_le,
    );

    const req = sess.VerifyReq{
        .expected_version = parsed_version,
        .sig_len = manifest.signature_len,
        .meta_prefix_len = meta_len,
        .reserved0 = 0,
        .meta_prefix = &meta_prefix,
        .expected_sha256 = &manifest.image_sha256,
        .sig = @ptrCast(&manifest.signature),
    };
    const v_err = sess.verify(&runtime.pipeline.session, &req, &runtime.buf);
    if (v_err != impl.err.ok) {
        const out_err: u16 = if (v_err == Err.validation_failed.raw())
            impl.err.hw_error
        else
            v_err;
        setState(impl.state.failed, out_err);
        return out_err;
    }
    setState(impl.state.committing, impl.err.ok);
    return impl.err.ok;
}

fn parseManifestVersion(raw_ver: *const [impl.version_str_bytes]u8) ?u32 {
    var parts = [3]u32{ 0, 0, 0 };
    var part_idx: usize = 0;
    var saw_digit = false;
    var cur_has_digit = false;
    for (raw_ver.*) |c| {
        if (c == 0) break;
        if (c >= '0' and c <= '9') {
            saw_digit = true;
            cur_has_digit = true;
            const scaled = std.math.mul(u32, parts[part_idx], 10) catch return null;
            parts[part_idx] = std.math.add(u32, scaled, @as(u32, c - '0')) catch return null;
        } else if (c == '.' and cur_has_digit and part_idx < 2) {
            part_idx += 1;
            cur_has_digit = false;
        } else {
            break;
        }
    }
    if (!saw_digit) return null;
    if (parts[0] > 0xFFFF or parts[1] > 0xFF or parts[2] > 0xFF) return null;
    const packed_ver: u32 = (parts[0] << 16) | (parts[1] << 8) | parts[2];
    return if (packed_ver > 0) packed_ver else null;
}

pub fn commitAndReboot() u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    if (runtime.state != impl.state.committing) return impl.err.invalid_state;
    if (runtime.pipeline.session.stage != @backingInt(pl.Stage.verified) or runtime.pipeline.session.verified == 0) {
        setState(impl.state.failed, impl.err.invalid_state);
        return impl.err.invalid_state;
    }
    const e = sess.commit(&runtime.pipeline.session, runtime.cfg.flash.inactive_bank_index);
    if (e != impl.err.ok) {
        setState(impl.state.failed, e);
        return e;
    }
    runtime.bytes_done = 0;
    setState(impl.state.done, impl.err.ok);
    if (runtime.cfg.reset_hook orelse runtime.reset_hook) |hook| {
        hook();
    }
    return impl.err.ok;
}

fn stepDispatch() u16 {
    return switch (impl.stepAction(runtime.state, runtime.manifest_valid)) {
        .check => blk: {
            var m: impl.Manifest = .{};
            break :blk checkForUpdate(&m);
        },
        .download => downloadToInactiveBank(&runtime.manifest),
        .verify => verifySignature(&runtime.manifest),
        .commit => commitAndReboot(),
        .refuse => impl.err.invalid_state,
        .settle => impl.err.ok,
    };
}

pub fn runStep() u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    return stepDispatch();
}

pub fn runFullUpdate() u16 {
    if (!runtime.initialized) return impl.err.not_initialized;
    var i: u32 = 0;
    while (i < impl.state.count) : (i += 1) {
        if (impl.isTerminal(runtime.state)) break;
        const e = runStep();
        if (e != impl.err.ok) return e;
    }
    return runtime.last_err;
}
