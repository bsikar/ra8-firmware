//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package root for `fw_imgdec`: exports stateless decoding, mux,
//! scratch, sniffing, and pure-Zig codec modules directly.

const fw_mem = @import("fw_mem");

pub const abi = @import("internal/types.zig");
pub const codec = @import("codec/root.zig");
pub const codec_backend = @import("imgdec_codec.zig");
pub const bindCodec = codec_backend.bind;
pub const arena = @import("internal/arena.zig");
pub const dims = @import("internal/dims.zig");
pub const fabric = @import("internal/fabric.zig");
pub const mux = @import("internal/mux.zig");
pub const name = @import("internal/name.zig");
pub const scratch = @import("internal/scratch.zig");
pub const sniff = @import("internal/sniff.zig");
pub const vocab = @import("internal/vocab.zig");

pub const Caps = abi.Caps;
pub const Req = abi.Req;
pub const Image = abi.Image;
pub const Geom = abi.Geom;
pub const Iface = abi.Iface;
pub const CapsFn = abi.CapsFn;
pub const DecodeFn = abi.DecodeFn;
pub const Handle = abi.Handle;
pub const Name = abi.Name;
pub const Scratch = abi.Scratch;
pub const Mux = abi.Mux;
pub const mux_max = abi.mux_max;
pub const Limits = vocab.Limits;
pub const Err = vocab.Err;
pub const Format = vocab.Format;
pub const Pixel = vocab.Pixel;

fn arenaRemaining(arena_ptr: ?*anyopaque, out: *u32) u16 {
    const self: *const fw_mem.arena.Arena = @ptrCast(@alignCast(arena_ptr orelse
        return Err.null_ptr));
    out.* = fw_mem.arena.remaining(self);
    return Err.ok;
}

fn arenaCarve(arena_ptr: ?*anyopaque, bytes: u32, alignment: u32, out: *?*anyopaque) u16 {
    const self: *fw_mem.arena.Arena = @ptrCast(@alignCast(arena_ptr orelse
        return Err.null_ptr));
    return fw_mem.arena.carve(self, bytes, alignment, out).code();
}

pub const arena_ops = arena.Ops{ .remaining = arenaRemaining, .carve = arenaCarve };

pub fn pixelBytes(pixel: u32) u32 {
    return vocab.pixelBytes(pixel);
}

pub fn sniffBytes(bytes: []const u8) vocab.Fault!u32 {
    return sniff.sniff(bytes);
}

pub fn probeDims(bytes: []const u8) vocab.Fault!Geom {
    return dims.dims(bytes);
}

pub fn scratchCarve(slot: *Scratch, arena_handle: *fw_mem.arena.Arena, bytes: u32, alignment: u32) u16 {
    slot.* = .{};
    const want = switch (scratch.carveAlign(bytes, alignment)) {
        .fault => |code| return code,
        .ok => |value| value,
    };
    var block: ?*anyopaque = null;
    const err = fw_mem.arena.carve(arena_handle, bytes, want, &block).code();
    if (err != Err.ok) return err;
    const raw: [*]u8 = @ptrCast(block orelse return Err.no_mem);
    return scratch.init(slot, raw[0..bytes]);
}

pub fn dimsCode(bytes: ?[*]const u8, byte_count: u32, out: ?*Geom) u16 {
    const slot = out orelse return Err.null_ptr;
    slot.* = .{};
    const raw = bytes orelse return Err.null_ptr;
    slot.* = dims.dims(raw[0..byte_count]) catch |fault| {
        slot.* = .{};
        return vocab.faultCode(fault);
    };
    return Err.ok;
}

pub const c_abi = struct {
    pub fn fw_imgdec_sniff(bytes: ?[*]const u8, byte_count: u32, out_format: ?*u32) u16 {
        const slot = out_format orelse return Err.null_ptr;
        slot.* = Format.none;
        const raw = bytes orelse return Err.null_ptr;
        slot.* = sniff.sniff(raw[0..byte_count]) catch |fault| {
            slot.* = Format.none;
            return vocab.faultCode(fault);
        };
        return Err.ok;
    }

    pub fn fw_imgdec_dims(bytes: ?[*]const u8, byte_count: u32, out: ?*Geom) u16 {
        return dimsCode(bytes, byte_count, out);
    }

    pub fn fw_imgdec_pixel_bytes(pixel: u32) u32 {
        return vocab.pixelBytes(pixel);
    }

    pub fn fw_imgdec_probe(dec: ?*const Handle, bytes: ?[*]const u8, byte_count: u32, out: ?*Geom) u16 {
        const slot = out orelse return Err.null_ptr;
        const handle = dec orelse return Err.null_ptr;
        const raw = bytes orelse return Err.null_ptr;
        slot.* = .{};
        return fabric.probe(handle, raw[0..byte_count], slot);
    }

    pub fn fw_imgdec_mux_init(mux_ptr: ?*anyopaque) u16 {
        const set: *Mux = @ptrCast(@alignCast(mux_ptr orelse return Err.null_ptr));
        return mux.init(set);
    }

    pub fn fw_imgdec_mux_add(mux_ptr: ?*anyopaque, dec: ?*const anyopaque) u16 {
        const set: *Mux = @ptrCast(@alignCast(mux_ptr orelse return Err.null_ptr));
        const handle: *const Handle = @ptrCast(@alignCast(dec orelse return Err.null_ptr));
        return mux.add(set, handle);
    }

    pub fn fw_imgdec_mux_formats(mux_ptr: ?*const anyopaque, pixel: u32, out_formats: ?*u32) u16 {
        const slot = out_formats orelse return Err.null_ptr;
        const set: *const Mux = @ptrCast(@alignCast(mux_ptr orelse return Err.null_ptr));
        return mux.formats(set, pixel, slot);
    }

    pub fn fw_imgdec_mux_supports(mux_ptr: ?*const anyopaque, format: u32, pixel: u32, out_ok: ?*bool) u16 {
        const slot = out_ok orelse return Err.null_ptr;
        const set: *const Mux = @ptrCast(@alignCast(mux_ptr orelse {
            slot.* = false;
            return Err.null_ptr;
        }));
        return mux.supports(set, format, pixel, slot);
    }

    pub fn fw_imgdec_mux_route(mux_ptr: ?*const anyopaque, format: u32, pixel: u32, out_member: ?*?*const Handle) u16 {
        const slot = out_member orelse return Err.null_ptr;
        const set: *const Mux = @ptrCast(@alignCast(mux_ptr orelse {
            slot.* = null;
            return Err.null_ptr;
        }));
        return mux.route(set, format, pixel, slot);
    }

    pub fn fw_imgdec_mux_probe(
        mux_ptr: ?*const anyopaque,
        bytes: ?[*]const u8,
        byte_count: u32,
        pixel: u32,
        out_geom: ?*anyopaque,
        out_member: ?*?*const anyopaque,
    ) u16 {
        const geom_slot: *Geom = @ptrCast(@alignCast(out_geom orelse return Err.null_ptr));
        geom_slot.* = .{};
        const member_slot: ?*?*const Handle = if (out_member) |p| @ptrCast(@alignCast(p)) else null;
        if (member_slot) |slot| slot.* = null;
        const raw = bytes orelse return Err.null_ptr;
        const set: *const Mux = @ptrCast(@alignCast(mux_ptr orelse return Err.null_ptr));
        return mux.probe(set, raw[0..byte_count], pixel, geom_slot, member_slot);
    }

    pub fn fw_imgdec_mux_decode(mux_ptr: ?*const anyopaque, req: ?*const anyopaque, out: ?*anyopaque) u16 {
        const slot: *Image = @ptrCast(@alignCast(out orelse return Err.null_ptr));
        const request: *const Req = @ptrCast(@alignCast(req orelse {
            slot.* = .{};
            return Err.null_ptr;
        }));
        const set: *const Mux = @ptrCast(@alignCast(mux_ptr orelse {
            slot.* = .{};
            return Err.null_ptr;
        }));
        return mux.decode(set, request, slot, arena_ops);
    }

    pub fn fw_imgdec_mux_scratch_budget(mux_ptr: ?*const anyopaque, out_bytes: ?*u32, out_align: ?*u32) u16 {
        const bytes_slot = out_bytes orelse return Err.null_ptr;
        const align_slot = out_align orelse return Err.null_ptr;
        bytes_slot.* = 0;
        align_slot.* = 0;
        const set: *const Mux = @ptrCast(@alignCast(mux_ptr orelse return Err.null_ptr));
        return mux.scratchBudget(set, bytes_slot, align_slot);
    }

    pub fn fw_imgdec_mux_carve(mux_ptr: ?*const anyopaque, arena_ptr: ?*anyopaque, out: ?*Scratch) u16 {
        if (arena_ptr == null) return Err.null_ptr;
        const slot = out orelse return Err.null_ptr;
        slot.* = .{};
        const set: *const Mux = @ptrCast(@alignCast(mux_ptr orelse return Err.null_ptr));
        var bytes: u32 = 0;
        var alignment: u32 = 0;
        const budget = mux.scratchBudget(set, &bytes, &alignment);
        if (budget != Err.ok) return budget;
        if (bytes == 0) return Err.ok;
        return fw_imgdec_scratch_carve(slot, arena_ptr, bytes, alignment);
    }

    pub fn fw_imgdec_scratch_init(s: ?*Scratch, base: ?[*]u8, cap: usize) u16 {
        const slot = s orelse return Err.invalid_arg;
        const raw = base orelse return Err.invalid_arg;
        if (cap == 0) return Err.invalid_size;
        return scratch.init(slot, raw[0..cap]);
    }

    pub fn fw_imgdec_scratch_reset(s: ?*Scratch) void {
        const slot = s orelse return;
        scratch.reset(slot);
    }

    pub fn fw_imgdec_scratch_alloc(s: ?*Scratch, bytes: usize) ?[*]u8 {
        const slot = s orelse return null;
        return scratch.alloc(slot, bytes);
    }

    pub fn fw_imgdec_scratch_calloc(s: ?*Scratch, count: usize, size: usize) ?*anyopaque {
        const slot = s orelse return null;
        return @ptrCast(scratch.calloc(slot, count, size));
    }

    pub fn fw_imgdec_scratch_realloc(s: ?*Scratch, ptr: ?*anyopaque, old_bytes: usize, new_bytes: usize) ?*anyopaque {
        const slot = s orelse return null;
        const old: ?[*]u8 = if (ptr) |raw| @ptrCast(raw) else null;
        return @ptrCast(scratch.realloc(slot, old, old_bytes, new_bytes));
    }

    pub fn fw_imgdec_scratch_free(s: ?*Scratch, ptr: ?*anyopaque) void {
        const slot = s orelse return;
        const block: ?[*]u8 = if (ptr) |raw| @ptrCast(raw) else null;
        scratch.free(slot, block);
    }

    pub fn fw_imgdec_scratch_high_water(s: ?*const Scratch) usize {
        const slot = s orelse return 0;
        return scratch.highWater(slot);
    }

    pub fn fw_imgdec_scratch_carve(out: ?*Scratch, arena_ptr: ?*anyopaque, bytes: u32, alignment: u32) u16 {
        const slot = out orelse return Err.invalid_arg;
        slot.* = .{};
        const arena_handle: *fw_mem.arena.Arena = @ptrCast(@alignCast(arena_ptr orelse return Err.invalid_arg));
        return scratchCarve(slot, arena_handle, bytes, alignment);
    }
};
