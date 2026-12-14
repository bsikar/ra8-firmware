//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Reporting for the block sweep: machine-parseable rows, summary tables, and knee verdict.

const std = @import("std");
const c = @import("c");
const internal = @import("internal_types");

const s_cbs_pct_f: f64 = 100.0;
const s_cbs_mib_f: f64 = 1048576.0;
const s_cbs_ns_per_s_f: f64 = 1000000000.0;
const s_cbs_ns_per_us_f: f64 = 1000.0;

export fn priv_print_row(sink: [*c]internal.cb_sink_t, r: [*c]const internal.cbs_row_t) callconv(.c) c_int {
    if (r == null or r.*.reads == 0) {
        return 0;
    }
    const wall: u64 = if (r.*.wall_ns == 0) 1 else r.*.wall_ns;
    const mib_s: f64 = (@as(f64, @floatFromInt(r.*.reads)) * @as(f64, @floatFromInt(internal.k_cbs_req_bytes)) / s_cbs_mib_f) /
        (@as(f64, @floatFromInt(wall)) / s_cbs_ns_per_s_f);
    const ns_per_read: f64 = @as(f64, @floatFromInt(wall)) / @as(f64, @floatFromInt(r.*.reads));
    return if (internal.cb_sink_format(
        sink,
        "sweep-block backend=%s leg=%s block=%u frames=%u reads=%llu hits=%llu " ++
            "misses=%llu evictions=%llu backend_calls=%llu backend_bytes=%llu " ++
            "src_bytes=%llu backing_bytes=%llu wall_us=%llu mib_s=%.1f ns_per_read=%.1f\n",
        r.*.backend,
        r.*.leg,
        @as(c_uint, r.*.block_bytes),
        @as(c_uint, r.*.frames),
        @as(c_ulonglong, r.*.reads),
        @as(c_ulonglong, r.*.hits),
        @as(c_ulonglong, r.*.misses),
        @as(c_ulonglong, r.*.evictions),
        @as(c_ulonglong, r.*.be_calls),
        @as(c_ulonglong, r.*.be_bytes),
        @as(c_ulonglong, r.*.src_bytes),
        @as(c_ulonglong, r.*.backing_bytes),
        @as(c_ulonglong, wall / @as(u64, internal.k_cbs_ns_per_us)),
        mib_s,
        ns_per_read,
    ) == internal.k_cb_io_ok) 0 else 1;
}

fn internalBlockLabel(block: u32, out: []u8) void {
    if (out.len == 0) {
        return;
    }
    const printed = if (block >= internal.k_cbs_kib)
        std.fmt.bufPrint(out[0 .. out.len - 1], "{d}K", .{block / internal.k_cbs_kib})
    else
        std.fmt.bufPrint(out[0 .. out.len - 1], "{d}B", .{block});
    if (printed) |slice| {
        out[slice.len] = 0;
    } else |_| {
        out[out.len - 1] = 0;
    }
}

fn internalFindRow(
    rows: [*c]const internal.cbs_row_t,
    n: u32,
    be: [*c]const u8,
    leg: [*c]const u8,
    block: u32,
) ?*const internal.cbs_row_t {
    if (rows == null or be == null or leg == null) {
        return null;
    }
    const be_slice = std.mem.span(@as([*:0]const u8, @ptrCast(be)));
    const leg_slice = std.mem.span(@as([*:0]const u8, @ptrCast(leg)));
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        if (rows[i].block_bytes == block) {
            const row_be = std.mem.span(@as([*:0]const u8, @ptrCast(rows[i].backend)));
            const row_leg = std.mem.span(@as([*:0]const u8, @ptrCast(rows[i].leg)));
            if (std.mem.eql(u8, row_be, be_slice) and std.mem.eql(u8, row_leg, leg_slice)) {
                return &rows[i];
            }
        }
    }
    return null;
}

fn internalRowMibs(r: ?*const internal.cbs_row_t) f64 {
    const row = r orelse return 0.0;
    if (row.reads == 0) {
        return 0.0;
    }
    const wall: u64 = if (row.wall_ns == 0) 1 else row.wall_ns;
    return (@as(f64, @floatFromInt(row.reads)) * @as(f64, @floatFromInt(internal.k_cbs_req_bytes)) / s_cbs_mib_f) /
        (@as(f64, @floatFromInt(wall)) / s_cbs_ns_per_s_f);
}

export fn priv_print_seq_table(
    sink: [*c]internal.cb_sink_t,
    rows: [*c]const internal.cbs_row_t,
    nrows: u32,
    be: [*c]const u8,
    blocks: [*c]const u32,
    nblocks: u32,
) callconv(.c) c_int {
    if (internal.cb_sink_format(sink, "\n### `%s` -- sequential whole-object scan (leg a)\n\n", be) != internal.k_cb_io_ok or
        internal.cb_sink_format(
            sink,
            "| block | frames | MiB/s | ns/read | est us/miss | backend calls | " ++
                "src MiB | backing MiB |\n",
        ) != internal.k_cb_io_ok or
        internal.cb_sink_format(
            sink,
            "|------:|-------:|------:|--------:|------------:|--------------:|" ++
                "--------:|------------:|\n",
        ) != internal.k_cb_io_ok)
    {
        return 1;
    }
    var i: u32 = 0;
    while (i < nblocks) : (i += 1) {
        const s = internalFindRow(rows, nrows, be, "seq", blocks[i]) orelse continue;
        const h = internalFindRow(rows, nrows, be, "hot", blocks[i]) orelse continue;
        if (s.reads == 0 or h.reads == 0) {
            continue;
        }
        const hit_ns = @as(f64, @floatFromInt(h.wall_ns)) / @as(f64, @floatFromInt(h.reads));
        var miss_ns = @as(f64, @floatFromInt(s.wall_ns)) - (hit_ns * @as(f64, @floatFromInt(s.reads)));
        miss_ns = if (s.misses == 0) 0.0 else miss_ns / @as(f64, @floatFromInt(s.misses));
        if (miss_ns < 0.0) {
            miss_ns = 0.0;
        }
        var label: [16]u8 = @splat(0);
        internalBlockLabel(blocks[i], &label);
        if (internal.cb_sink_format(
            sink,
            "| %5s | %6u | %5.0f | %7.1f | %11.1f | %13llu | %7.2f | %11.2f |\n",
            @as([*c]const u8, &label),
            @as(c_uint, s.frames),
            internalRowMibs(s),
            @as(f64, @floatFromInt(s.wall_ns)) / @as(f64, @floatFromInt(s.reads)),
            miss_ns / s_cbs_ns_per_us_f,
            @as(c_ulonglong, s.be_calls),
            @as(f64, @floatFromInt(s.src_bytes)) / s_cbs_mib_f,
            @as(f64, @floatFromInt(s.backing_bytes)) / s_cbs_mib_f,
        ) != internal.k_cb_io_ok) {
            return 1;
        }
    }
    return 0;
}

export fn priv_print_hot_table(
    sink: [*c]internal.cb_sink_t,
    rows: [*c]const internal.cbs_row_t,
    nrows: u32,
    be: [*c]const u8,
    blocks: [*c]const u32,
    nblocks: u32,
) callconv(.c) c_int {
    if (internal.cb_sink_format(sink, "\n### `%s` -- same-block re-read (leg b, pure hit path)\n\n", be) != internal.k_cb_io_ok or
        internal.cb_sink_format(sink, "| block | ns/read | hits | misses |\n") != internal.k_cb_io_ok or
        internal.cb_sink_format(sink, "|------:|--------:|-----:|-------:|\n") != internal.k_cb_io_ok)
    {
        return 1;
    }
    var i: u32 = 0;
    while (i < nblocks) : (i += 1) {
        const h = internalFindRow(rows, nrows, be, "hot", blocks[i]) orelse continue;
        if (h.reads == 0) {
            continue;
        }
        var label: [16]u8 = @splat(0);
        internalBlockLabel(blocks[i], &label);
        if (internal.cb_sink_format(
            sink,
            "| %5s | %7.1f | %llu | %6llu |\n",
            @as([*c]const u8, &label),
            @as(f64, @floatFromInt(h.wall_ns)) / @as(f64, @floatFromInt(h.reads)),
            @as(c_ulonglong, h.hits),
            @as(c_ulonglong, h.misses),
        ) != internal.k_cb_io_ok) {
            return 1;
        }
    }
    return 0;
}

const CbsKnee = struct {
    peak_mibs: f64 = 0.0,
    peak_block: u32 = 0,
    knee_mibs: f64 = 0.0,
    knee_block: u32 = 0,
};

fn internalFindKnee(
    rows: [*c]const internal.cbs_row_t,
    nrows: u32,
    blocks: [*c]const u32,
    nblocks: u32,
    out: *CbsKnee,
) bool {
    if (blocks == null) {
        return false;
    }
    out.* = .{};
    var i: u32 = 0;
    while (i < nblocks) : (i += 1) {
        const s = internalFindRow(rows, nrows, "rbkc-z9", "seq", blocks[i]);
        const m = internalRowMibs(s);
        if (m > out.peak_mibs) {
            out.peak_mibs = m;
            out.peak_block = blocks[i];
        }
    }
    if (out.peak_mibs <= 0.0) {
        return false;
    }
    const bar = out.peak_mibs * (@as(f64, @floatFromInt(internal.k_cbs_knee_pct)) / s_cbs_pct_f);
    out.knee_block = out.peak_block;
    out.knee_mibs = out.peak_mibs;
    i = 0;
    while (i < nblocks) : (i += 1) {
        const s = internalFindRow(rows, nrows, "rbkc-z9", "seq", blocks[i]);
        const m = internalRowMibs(s);
        if (m >= bar) {
            out.knee_block = blocks[i];
            out.knee_mibs = m;
            break;
        }
    }
    return true;
}

fn internalPrintVerdict(
    sink: [*c]internal.cb_sink_t,
    knee: *const CbsKnee,
    knee_label: [*c]const u8,
    default_label: [*c]const u8,
    knee_pct: f64,
) c_int {
    if (knee.knee_block == internal.k_cbs_default_chunk) {
        return if (internal.cb_sink_format(
            sink,
            "The measured knee lands on the current %s `.rabook` chunk default: keep it.\n",
            default_label,
        ) == internal.k_cb_io_ok) 0 else 1;
    }
    if (knee.knee_block < internal.k_cbs_default_chunk) {
        return if (internal.cb_sink_format(
            sink,
            "The knee sits BELOW the current %s default: %s already reaches " ++
                "%.1f%% of peak on this backend, at a smaller per-miss inflate " ++
                "latency and less RAM per frame.\n",
            default_label,
            knee_label,
            knee_pct,
        ) == internal.k_cb_io_ok) 0 else 1;
    }
    return if (internal.cb_sink_format(
        sink,
        "The knee sits ABOVE the current %s default: sequential throughput " ++
            "is still climbing past it; consider a larger chunk if per-miss " ++
            "latency allows.\n",
        default_label,
    ) == internal.k_cb_io_ok) 0 else 1;
}

export fn priv_print_crossover(
    sink: [*c]internal.cb_sink_t,
    rows: [*c]const internal.cbs_row_t,
    nrows: u32,
    blocks: [*c]const u32,
    nblocks: u32,
) callconv(.c) c_int {
    var k: CbsKnee = .{};
    if (!internalFindKnee(rows, nrows, blocks, nblocks, &k)) {
        return if (internal.cb_sink_format(
            sink,
            "\n(no rbkc-z9 sequential rows; crossover not computed)\n",
        ) == internal.k_cb_io_ok) 0 else 1;
    }
    const knee_pct = s_cbs_pct_f * k.knee_mibs / k.peak_mibs;
    var peak_l: [16]u8 = @splat(0);
    var knee_l: [16]u8 = @splat(0);
    var def_l: [16]u8 = @splat(0);
    internalBlockLabel(k.peak_block, &peak_l);
    internalBlockLabel(k.knee_block, &knee_l);
    internalBlockLabel(internal.k_cbs_default_chunk, &def_l);
    if (internal.cb_sink_format(sink, "\n### Measured crossover (rbkc-z9, sequential)\n\n") != internal.k_cb_io_ok or
        internal.cb_sink_format(
            sink,
            "Peak %.0f MiB/s at %s; knee (first size within %u%% of peak) at %s " ++
                "(%.0f MiB/s, %.1f%% of peak).\n",
            k.peak_mibs,
            @as([*c]const u8, &peak_l),
            @as(c_uint, internal.k_cbs_knee_pct),
            @as([*c]const u8, &knee_l),
            k.knee_mibs,
            knee_pct,
        ) != internal.k_cb_io_ok)
    {
        return 1;
    }
    if (internalPrintVerdict(sink, &k, &knee_l, &def_l, knee_pct) != 0) {
        return 1;
    }
    return if (internal.cb_sink_format(
        sink,
        "Caveat: these are host numbers -- per-request cost here is only the " ++
            "chunk lookup + zlib stream setup. SD-over-SPI adds real per-command " ++
            "overhead (CMD17 loops), which pushes the knee toward larger " ++
            "blocks; the hardware leg must re-run this sweep on the bench " ++
            "before shrinking the chunk size below the default.\n",
    ) == internal.k_cb_io_ok) 0 else 1;
}
