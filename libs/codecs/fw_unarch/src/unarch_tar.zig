//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Streaming tar walker over the shared read seam: probe / open / next /
//! read. Pure-Zig implementation. (RA8FW-1197) behind the unchanged
//! declarations in unarch_tar -- the C ABI callers and the host tests
//! drive stays exactly as declared. Clean-room: no code from GNU tar /
//! libarchive / busybox.

const std = @import("std");
const fw_core = @import("fw_core");
const io = @import("unarch_io.zig");
const fields = @import("unarch_tar_fields.zig");
const core_err = fw_core.err;

// ---- unarch_tar_dims_t (unarch_tar, C23 enum : uint16_t) ------------

const tar_block: usize = 512;
const tar_meta_max: u32 = 4;
const tar_pax_max: usize = 2048;

// ---- The decompression-policy seam (libs/core/fw_core) ------------------------

pub const Limits = fw_core.decomp.Limits;
pub const Budget = fw_core.decomp.Budget;

// ---- The public types (unarch_tar, unarch_io) -----------------

/// ReadFn: the positioned byte reader the archive backs onto.
pub const ReadFn = io.ReadFn;

/// UnarchTar: one open archive plus the walk's running budget.
pub const UnarchTar = struct {
    read: ?ReadFn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
    budget: Budget = .{},
    live: bool = false,
};

/// UnarchTarEntry: one decoded member descriptor.
pub const UnarchTarEntry = struct {
    data_off: u64 = 0,
    size: u64 = 0,
    next_off: u64 = 0,
    name_len: u16 = 0,
    is_file: u8 = 0,
    is_dir: u8 = 0,
};

/// tar_meta_t: overrides accumulated over one member's pax / GNU prelude.
const Meta = struct {
    name_buf: []u8 = &.{},
    name_len: u16 = 0,
    have_path: bool = false,
    size_ovr: u64 = 0,
    have_size: bool = false,
};

/// Module-scope scratch for one meta block's data area; overwritten per block
/// by the single-threaded tar walker.
var tar_meta_scratch: [tar_pax_max]u8 = undefined;

// ---- Walk internals -------------------------------------------------------

/// Read one full header block at `off`, bounds-checked: a block that would
/// overrun the archive or a short read from the backing rejects the member.
fn readBlock(t: *UnarchTar, off: u64, block: *[tar_block]u8) u16 {
    if (t.size < tar_block or off > t.size - tar_block) {
        return core_err.validation_failed; // partial trailing block
    }
    const got = t.read.?(t.ctx, off, block, tar_block);
    if (got != tar_block) {
        return core_err.validation_failed; // backing truncated
    }
    return core_err.ok;
}

/// Compute the offset of the block after a member, overflow-checked:
/// `next = off + block + ceil(dsize / block) * block`. Any step that would
/// wrap u64 rejects the member; the walk strictly advances or dies.
fn nextOff(off: u64, dsize: u64, next: *u64) u16 {
    const blk: u64 = tar_block;
    if (dsize > std.math.maxInt(u64) - (blk - 1)) {
        return core_err.validation_failed; // rounding would wrap
    }
    const blocks = (dsize + (blk - 1)) / blk;
    if (blocks > (std.math.maxInt(u64) / blk) - 1) {
        return core_err.validation_failed; // span would wrap
    }
    const span = (blocks + 1) * blk;
    if (off > std.math.maxInt(u64) - span) {
        return core_err.validation_failed; // next offset would wrap
    }
    next.* = off + span;
    return core_err.ok;
}

/// Consume one pax / GNU-longname meta block's data area: bounds it to
/// tar_pax_max, reads it whole, and applies it. A pax header
/// contributes path / size overrides; a longname contributes the
/// NUL-stripped name. Skipped meta kinds ('g', 'K') never arrive here.
fn consumeMeta(t: *UnarchTar, type_tag: u8, doff: u64, dsize: u64, meta: *Meta) u16 {
    if (dsize > tar_pax_max) {
        return core_err.validation_failed; // meta flood: reject the member
    }
    const dlen: usize = @intCast(dsize);
    const got = t.read.?(t.ctx, doff, &tar_meta_scratch, dlen);
    if (got != dlen) {
        return core_err.validation_failed; // backing truncated
    }
    if (type_tag == fields.tar_type_pax) {
        return fields.parsePax(
            &tar_meta_scratch,
            dlen,
            if (meta.name_buf.len > 0) meta.name_buf.ptr else null,
            @intCast(meta.name_buf.len),
            &meta.name_len,
            &meta.have_path,
            &meta.size_ovr,
            &meta.have_size,
        );
    }
    // GNU longname: the data is the member name, usually NUL-padded.
    var nlen = dlen;
    while (nlen > 0) : (nlen -= 1) {
        if (tar_meta_scratch[nlen - 1] != 0) {
            break;
        }
    }
    const want = @min(nlen, meta.name_buf.len);
    if (want > 0) {
        @memcpy(meta.name_buf[0..want], tar_meta_scratch[0..want]);
    }
    meta.name_len = @intCast(want);
    meta.have_path = true;
    return core_err.ok;
}

/// Measure one NUL-terminated-or-full ustar header field: scans no farther
/// than `capacity` bytes from `offset`. Pure, no header byte is modified.
fn fieldLength(block: *const [tar_block]u8, offset: usize, capacity: usize) usize {
    var length: usize = 0;
    while (length < capacity and block[offset + length] != 0) {
        length += 1;
    }
    return length;
}

/// Assemble a ustar member name (prefix + '/' + name), clamped. Used when
/// no pax path or longname override exists; a non-empty prefix contributes
/// `prefix '/'` before the name field.
fn ustarName(block: *const [tar_block]u8, meta: *Meta) void {
    const n_len = fieldLength(block, fields.tar_off_name, fields.tar_len_name);
    const p_len = fieldLength(block, fields.tar_off_prefix, fields.tar_len_prefix);
    var used: usize = 0;
    if (p_len > 0) {
        const pw = @min(p_len, meta.name_buf.len);
        if (pw > 0) {
            @memcpy(meta.name_buf[0..pw], block[fields.tar_off_prefix..][0..pw]);
        }
        used = pw;
        if (used < meta.name_buf.len) {
            meta.name_buf[used] = '/';
            used += 1;
        }
    }
    const room = meta.name_buf.len - used;
    const nw = @min(n_len, room);
    if (nw > 0) {
        @memcpy(meta.name_buf[used..][0..nw], block[fields.tar_off_name..][0..nw]);
    }
    meta.name_len = @intCast(used + nw);
}

/// Validate one header block and decode its size / type / next offset:
/// checksum, magic, numeric size field, and the overflow-checked advance.
/// Shared by the meta prelude and the real member.
fn decodeHeader(
    block: *[tar_block]u8,
    off: u64,
    type_tag: *u8,
    dsize: *u64,
    next: *u64,
) u16 {
    if (!fields.isChecksumOk(block)) {
        return core_err.validation_failed;
    }
    if (!fields.isMagicOk(block)) {
        return core_err.validation_failed;
    }
    const serr = fields.parseNum(block[fields.tar_off_size..], fields.tar_len_size, dsize);
    if (serr != core_err.ok) {
        return serr;
    }
    type_tag.* = fields.classifyType(block[fields.tar_off_type]);
    return nextOff(off, dsize.*, next);
}

/// Finish decoding the real member header into the caller entry: applies
/// the accumulated overrides (pax size wins over the header field and
/// re-derives the data span; pax path / longname wins over the ustar name
/// fields), bounds the data area against the archive and the policy's
/// output cap, and charges the entry budget.
fn finishMember(
    t: *UnarchTar,
    block: *[tar_block]u8,
    off: u64,
    type_tag: u8,
    dsize: u64,
    meta: *Meta,
    out: *UnarchTarEntry,
) u16 {
    var msize = dsize;
    if (meta.have_size) {
        msize = meta.size_ovr; // pax size record overrides the header field
    }
    var next: u64 = 0;
    const aerr = nextOff(off, msize, &next);
    if (aerr != core_err.ok) {
        return aerr;
    }
    const doff = off + tar_block;
    if (msize > t.size - doff) {
        return core_err.validation_failed; // lying size: data overruns archive
    }
    const derr = fw_core.decomp.checkDeclaredCode(&t.budget.limits, msize, msize);
    if (derr != 0) {
        return @intCast(derr);
    }
    const eerr = fw_core.decomp.budgetChargeEntry(&t.budget);
    if (eerr != 0) {
        return @intCast(eerr);
    }
    if (!meta.have_path) {
        ustarName(block, meta);
    }
    out.data_off = doff;
    out.size = msize;
    out.next_off = next;
    out.name_len = meta.name_len;
    out.is_file = if (type_tag == fields.tar_type_file) 1 else 0;
    out.is_dir = if (type_tag == fields.tar_type_dir) 1 else 0;
    return core_err.ok;
}

// ---- The public ABI ------------------------------------

/// probe: whether `len` bytes at `block` look like a tar header.
pub fn probe(block: ?[*]const u8, len: usize) bool {
    if (block == null) {
        return false;
    }
    if (len < tar_block) {
        return false;
    }
    if (!fields.isMagicOk(block)) {
        return false;
    }
    return fields.isChecksumOk(block);
}

/// open: bind a backing to a walker and probe its first block.
/// The policy is validated and the walk's budget initialised here; the
/// budget then accumulates across every next call.
pub fn open(
    t: ?*UnarchTar,
    read: ?ReadFn,
    ctx: ?*anyopaque,
    size: u64,
    limits: ?*const Limits,
) u16 {
    if (t == null) {
        return core_err.null_ptr;
    }
    t.?.* = .{};
    if (read == null) {
        return core_err.null_ptr;
    }
    if (size < tar_block) {
        return core_err.invalid_size;
    }
    const berr = fw_core.decomp.budgetInit(&t.?.budget, limits);
    if (berr != 0) {
        return @intCast(berr);
    }
    var block = @as([tar_block]u8, @splat(0));
    const got = read.?(ctx, 0, &block, tar_block);
    if (got != tar_block) {
        return core_err.invalid_size;
    }
    if (!probe(&block, tar_block)) {
        return core_err.not_supported;
    }
    t.?.read = read;
    t.?.ctx = ctx;
    t.?.size = size;
    t.?.live = true;
    return core_err.ok;
}

/// next: decode the member at `off` and advance. Consumes the
/// member's bounded pax / GNU meta prelude and its real header, charging
/// the walker's embedded budget one iteration per examined block and one
/// entry per returned member, so the whole enumeration is policy-bounded.
/// All offset arithmetic is overflow-checked: a hostile size field cannot
/// wrap the walk backwards.
pub fn tarNext(
    t: ?*UnarchTar,
    off: u64,
    name_buf: ?[*]u8,
    name_cap: u16,
    out: ?*UnarchTarEntry,
) u16 {
    if (t == null or out == null) {
        return core_err.null_ptr;
    }
    out.?.* = .{};
    const walker = t.?;
    if (!walker.live or walker.read == null) {
        return core_err.invalid_state;
    }
    if (name_cap > 0 and name_buf == null) {
        return core_err.null_ptr;
    }
    var meta = Meta{ .name_buf = if (name_cap > 0) name_buf.?[0..name_cap] else &.{} };
    var cur = off;
    var m: u32 = 0;
    while (m <= tar_meta_max) : (m += 1) {
        const ierr = fw_core.decomp.budgetChargeIter(&walker.budget);
        if (ierr != 0) {
            return @intCast(ierr);
        }
        if (cur >= walker.size) {
            return core_err.not_found; // clean EOF without an end marker
        }
        var block = @as([tar_block]u8, @splat(0));
        const rerr = readBlock(walker, cur, &block);
        if (rerr != core_err.ok) {
            return rerr;
        }
        if (fields.isBlockZero(&block)) {
            return core_err.not_found; // end-of-archive marker
        }
        var type_tag: u8 = fields.tar_type_other;
        var dsize: u64 = 0;
        var next: u64 = 0;
        const herr = decodeHeader(&block, cur, &type_tag, &dsize, &next);
        if (herr != core_err.ok) {
            return herr;
        }
        if (type_tag == fields.tar_type_pax or type_tag == fields.tar_type_longname) {
            const doff = cur + tar_block;
            if (dsize > walker.size - doff) {
                return core_err.validation_failed; // meta data overruns archive
            }
            const merr = consumeMeta(walker, type_tag, doff, dsize, &meta);
            if (merr != core_err.ok) {
                return merr;
            }
            cur = next;
            continue;
        }
        if (type_tag == fields.tar_type_meta) {
            cur = next; // skipped meta ('g' global, 'K' longlink)
            continue;
        }
        const ferr = finishMember(walker, &block, cur, type_tag, dsize, &meta, out.?);
        if (ferr != core_err.ok) {
            out.?.* = .{};
            return ferr;
        }
        return core_err.ok;
    }
    return core_err.validation_failed; // meta prelude longer than the cap
}

/// read: fetch one member's whole data area. A forged entry
/// (data area outside the archive), a too-small buffer, or a truncated
/// backing is rejected fail-closed; an empty member reads as ok with zero
/// bytes.
pub fn tarRead(
    t: ?*const UnarchTar,
    ent: ?*const UnarchTarEntry,
    buf: ?*anyopaque,
    cap: usize,
    got: ?*usize,
) u16 {
    if (t == null or ent == null or buf == null or got == null) {
        return core_err.null_ptr;
    }
    got.?.* = 0;
    const walker = t.?;
    const entry = ent.?;
    if (!walker.live or walker.read == null) {
        return core_err.invalid_state;
    }
    if (entry.is_file == 0) {
        return core_err.not_supported;
    }
    if (@as(u64, cap) < entry.size) {
        return core_err.no_mem;
    }
    if (entry.data_off > walker.size) {
        return core_err.invalid_size; // forged entry: data area outside archive
    }
    if (entry.size > walker.size - entry.data_off) {
        return core_err.invalid_size; // forged entry: data area overruns archive
    }
    if (entry.size == 0) {
        return core_err.ok; // empty member: nothing to fetch
    }
    const want: usize = @intCast(entry.size);
    const n = walker.read.?(walker.ctx, entry.data_off, buf, want);
    if (@as(u64, n) != entry.size) {
        return core_err.invalid_size; // backing truncated
    }
    got.?.* = n;
    return core_err.ok;
}
