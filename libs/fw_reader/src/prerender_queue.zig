//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1796: Dual-core CPU0 (Cortex-M85) <-> CPU1 (Cortex-M33) background
//! tile/page pre-render work queue. Uses lock-free SPSC ring buffers with
//! acquire/release atomic ordering, generation-based cancellation on fast
//! page flips, and shared-SRAM staging supplied by board code.
//! Tag: [Ring 2 / App Lib] {World: NS}

const std = @import("std");
const fmt = @import("format.zig");
const facade = @import("facade.zig");
const tile_cache = @import("tile_cache.zig");

pub const PixelFormat = fmt.PixelFormat;
pub const ReadingDirection = fmt.ReadingDirection;
pub const TileRequest = facade.TileRequest;
pub const DocumentProvider = facade.DocumentProvider;
pub const TileKey = tile_cache.TileKey;

/// Default shared-SRAM mailbox base (0 = caller-supplied buffer; board code injects the SoC address).
pub const k_default_mailbox_sram_addr: usize = 0;

/// Fixed 64-byte ABI descriptor placed in caller-supplied shared SRAM for CPU0/CPU1 handoff.
pub const SharedMailboxHeader = extern struct {
    magic: u32 = 0x5241_5052, // "RAPR" (RA8 Pre-Render)
    version: u16 = 1,
    queue_depth: u16 = 16,
    staging_slots: u16 = 4,
    _reserved0: u16 = 0,
    max_tile_bytes: u32 = 16 * 1024,
    cancel_generation: u32 = 1,
    req_head: u32 = 0,
    req_tail: u32 = 0,
    done_head: u32 = 0,
    done_tail: u32 = 0,
    cpu1_heartbeat: u32 = 0,
    cpu1_state: u32 = 0,
    _pad: [20]u8 = @splat(0),
};

comptime {
    if (@sizeOf(SharedMailboxHeader) != 64) {
        @compileError("SharedMailboxHeader must be exactly 64 bytes (one cache line)");
    }
}

/// Scheduling priority assigned by `PrefetchPlanner`.
pub const PrerenderPriority = enum(u8) {
    viewport_now = 0,
    next_page_1 = 1,
    prev_page_1 = 2,
    next_page_2 = 3,
    prefetch_low = 4,
};

/// Cross-core job descriptor sent from CPU0 (UI/M85) to CPU1 (worker/M33).
pub const PrerenderJob = extern struct {
    doc_id: u32 = 0,
    page_index: u32 = 0,
    generation: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    zoom_q8_8: u16 = 256,
    pixel_format: u8 = @backingInt(PixelFormat.gray8),
    margin_auto_crop: u8 = 0,
    priority: u8 = @backingInt(PrerenderPriority.next_page_1),
    staging_slot: u8 = 0,
    _pad: u16 = 0,

    pub fn toTileRequest(self: PrerenderJob) TileRequest {
        return .{
            .page_index = self.page_index,
            .tile_x = self.tile_x,
            .tile_y = self.tile_y,
            .tile_w = self.tile_w,
            .tile_h = self.tile_h,
            .zoom_q8_8 = self.zoom_q8_8,
            .pixel_format = std.enums.fromInt(PixelFormat, self.pixel_format) orelse .gray4,
            .margin_auto_crop = self.margin_auto_crop != 0,
        };
    }

    pub fn toTileKey(self: PrerenderJob) TileKey {
        return TileKey.fromRequest(self.doc_id, self.toTileRequest());
    }
};

/// Outcome status reported by CPU1 back to CPU0.
pub const PrerenderStatus = enum(u8) {
    ok = 0,
    cancelled = 1,
    render_error = 2,
    staging_overflow = 3,
};

/// Cross-core completion record sent from CPU1 back to CPU0.
pub const PrerenderCompletion = extern struct {
    job: PrerenderJob = .{},
    bytes_written: u32 = 0,
    crc32: u32 = 0,
    cpu1_cycles: u32 = 0,
    status: u8 = @backingInt(PrerenderStatus.ok),
    _pad: [3]u8 = @splat(0),
};

/// Lock-free single-producer single-consumer ring buffer using acquire/release atomics.
pub fn SpscRing(comptime T: type, comptime capacity_pow2: usize) type {
    comptime {
        if (capacity_pow2 < 2 or (capacity_pow2 & (capacity_pow2 - 1)) != 0) {
            @compileError("SpscRing capacity_pow2 must be a power of 2 >= 2");
        }
    }

    const mask: usize = capacity_pow2 - 1;

    return struct {
        const Self = @This();

        pub const capacity: usize = capacity_pow2;

        items: [capacity_pow2]T = @splat(std.mem.zeroes(T)),
        head: u32 = 0,
        tail: u32 = 0,

        pub fn len(self: *const Self) u32 {
            const h = @atomicLoad(u32, &self.head, .acquire);
            const t = @atomicLoad(u32, &self.tail, .acquire);
            return h -% t;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.len() == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.len() >= capacity_pow2;
        }

        pub fn push(self: *Self, item: T) bool {
            const h = @atomicLoad(u32, &self.head, .monotonic);
            const t = @atomicLoad(u32, &self.tail, .acquire);
            if ((h -% t) >= capacity_pow2) return false;
            self.items[@as(usize, h) & mask] = item;
            @atomicStore(u32, &self.head, h +% 1, .release);
            return true;
        }

        pub fn pop(self: *Self) ?T {
            const t = @atomicLoad(u32, &self.tail, .monotonic);
            const h = @atomicLoad(u32, &self.head, .acquire);
            if (h == t) return null;
            const item = self.items[@as(usize, t) & mask];
            @atomicStore(u32, &self.tail, t +% 1, .release);
            return item;
        }
    };
}

/// Telemetry counts for the dual-core pre-render mailbox.
pub const MailboxStats = struct {
    jobs_submitted: u64 = 0,
    jobs_completed: u64 = 0,
    jobs_cancelled: u64 = 0,
    jobs_failed: u64 = 0,
    jobs_dropped_full: u64 = 0,
    jobs_skipped_cached: u64 = 0,
    cpu1_steps: u64 = 0,
};

/// Result of draining completed CPU1 pre-render tiles into CPU0's `TileCache`.
pub const DrainSummary = struct {
    committed: usize = 0,
    discarded_stale: usize = 0,
    errors: usize = 0,
};

/// Dual-core pre-render mailbox owning request/completion SPSC rings and
/// lock-free shared-SRAM staging buffers.
pub fn PrerenderMailbox(
    comptime queue_depth: usize,
    comptime staging_slots: usize,
    comptime max_tile_bytes: usize,
) type {
    comptime {
        if (staging_slots == 0 or staging_slots > 32) {
            @compileError("staging_slots must be in 1..32");
        }
    }

    return struct {
        const Self = @This();

        pub const max_staging_slots: usize = staging_slots;
        pub const staging_tile_bytes: usize = max_tile_bytes;

        header: SharedMailboxHeader = .{
            .queue_depth = queue_depth,
            .staging_slots = staging_slots,
            .max_tile_bytes = max_tile_bytes,
        },
        req_ring: SpscRing(PrerenderJob, queue_depth) = .{},
        done_ring: SpscRing(PrerenderCompletion, queue_depth) = .{},
        cancel_generation: u32 = 1,
        staging_in_use: [staging_slots]u8 = @splat(0),
        staging_buffers: [staging_slots][max_tile_bytes]u8 = undefined,
        stats: MailboxStats = .{},

        /// Return the active cancellation generation tag.
        pub fn currentGeneration(self: *const Self) u32 {
            return @atomicLoad(u32, &self.cancel_generation, .acquire);
        }

        /// Bump cancellation generation (called by CPU0 on rapid page-flip or document switch).
        pub fn bumpGeneration(self: *Self) u32 {
            const next = self.currentGeneration() +% 1;
            @atomicStore(u32, &self.cancel_generation, next, .release);
            self.header.cancel_generation = next;
            return next;
        }

        /// Reserve a free staging slot on CPU0 (`null` if all staging buffers are in flight).
        pub fn acquireStagingSlot(self: *Self) ?u8 {
            for (&self.staging_in_use, 0..) |*flag, i| {
                if (@atomicLoad(u8, flag, .acquire) == 0) {
                    @atomicStore(u8, flag, 1, .release);
                    return @intCast(i);
                }
            }
            return null;
        }

        /// Release a staging slot after CPU0 drains the completion record.
        pub fn releaseStagingSlot(self: *Self, slot: u8) void {
            if (slot < staging_slots) {
                @atomicStore(u8, &self.staging_in_use[slot], 0, .release);
            }
        }

        /// Submit a single pre-render job from CPU0 to CPU1.
        pub fn submit(self: *Self, doc_id: u32, req: TileRequest, priority: PrerenderPriority) bool {
            if (req.requiredBytes() > max_tile_bytes or self.req_ring.isFull()) {
                self.stats.jobs_dropped_full += 1;
                return false;
            }
            const slot = self.acquireStagingSlot() orelse {
                self.stats.jobs_dropped_full += 1;
                return false;
            };
            const job: PrerenderJob = .{
                .doc_id = doc_id,
                .page_index = req.page_index,
                .generation = self.currentGeneration(),
                .tile_x = req.tile_x,
                .tile_y = req.tile_y,
                .tile_w = req.tile_w,
                .tile_h = req.tile_h,
                .zoom_q8_8 = req.zoom_q8_8,
                .pixel_format = @backingInt(req.pixel_format),
                .margin_auto_crop = @intFromBool(req.margin_auto_crop),
                .priority = @backingInt(priority),
                .staging_slot = slot,
            };
            if (!self.req_ring.push(job)) {
                self.releaseStagingSlot(slot);
                self.stats.jobs_dropped_full += 1;
                return false;
            }
            self.stats.jobs_submitted += 1;
            return true;
        }

        /// Execute one CPU1 background worker step (pop 1 job, render into staging, emit completion).
        pub fn stepCpu1Once(self: *Self, provider: DocumentProvider) bool {
            const job = self.req_ring.pop() orelse return false;
            self.stats.cpu1_steps += 1;
            self.header.cpu1_heartbeat +%= 1;

            if (job.generation != self.currentGeneration()) {
                self.stats.jobs_cancelled += 1;
                _ = self.done_ring.push(.{
                    .job = job,
                    .status = @backingInt(PrerenderStatus.cancelled),
                });
                return true;
            }

            if (job.staging_slot >= staging_slots) {
                self.stats.jobs_failed += 1;
                _ = self.done_ring.push(.{
                    .job = job,
                    .status = @backingInt(PrerenderStatus.staging_overflow),
                });
                return true;
            }

            const req = job.toTileRequest();
            const staging = self.staging_buffers[job.staging_slot][0..];
            const res = provider.renderTile(req, staging) catch {
                self.stats.jobs_failed += 1;
                _ = self.done_ring.push(.{
                    .job = job,
                    .status = @backingInt(PrerenderStatus.render_error),
                });
                return true;
            };

            const still_valid = (job.generation == self.currentGeneration());
            const status: PrerenderStatus = if (still_valid) .ok else .cancelled;
            if (still_valid) {
                self.stats.jobs_completed += 1;
            } else {
                self.stats.jobs_cancelled += 1;
            }
            _ = self.done_ring.push(.{
                .job = job,
                .bytes_written = @intCast(res.bytes_written),
                .crc32 = res.crc32,
                .status = @backingInt(status),
            });
            return true;
        }

        /// Run up to `max_steps` CPU1 worker iterations (returns steps executed).
        pub fn runCpu1Batch(self: *Self, provider: DocumentProvider, max_steps: usize) usize {
            var count: usize = 0;
            while (count < max_steps) : (count += 1) {
                if (!self.stepCpu1Once(provider)) break;
            }
            return count;
        }

        /// Drain all completed CPU1 tiles into `cache` on CPU0 and release staging slots.
        pub fn drainCompletions(self: *Self, cache: anytype) DrainSummary {
            var summary: DrainSummary = .{};
            const gen = self.currentGeneration();
            while (self.done_ring.pop()) |comp| {
                defer self.releaseStagingSlot(comp.job.staging_slot);
                const status: PrerenderStatus = std.enums.fromInt(PrerenderStatus, comp.status) orelse .render_error;
                if (status == .cancelled or comp.job.generation != gen) {
                    summary.discarded_stale += 1;
                    continue;
                }
                if (status != .ok or comp.job.staging_slot >= staging_slots or comp.bytes_written > max_tile_bytes) {
                    summary.errors += 1;
                    continue;
                }
                const pixels = self.staging_buffers[comp.job.staging_slot][0..comp.bytes_written];
                cache.put(comp.job.toTileKey(), pixels, comp.crc32, true) catch {
                    summary.errors += 1;
                    continue;
                };
                summary.committed += 1;
            }
            return summary;
        }
    };
}

/// Planned neighbor page request generated by `PrefetchPlanner`.
pub const PlannedPrefetch = struct {
    request: TileRequest,
    priority: PrerenderPriority,
};

/// Generates prioritized next/prev page lookahead requests around `current_page`.
pub const PrefetchPlanner = struct {
    lookahead_next: u8 = 2,
    lookahead_prev: u8 = 1,

    /// Populate `out_plan` in priority order: `next +1`, `prev -1`, `next +2`, ...
    pub fn planNeighbors(
        self: PrefetchPlanner,
        current_page: u32,
        total_pages: u32,
        template: TileRequest,
        out_plan: []PlannedPrefetch,
    ) usize {
        var n: usize = 0;
        if (total_pages == 0 or current_page >= total_pages or out_plan.len == 0) return 0;
        const pages_after = total_pages - 1 - current_page;

        if (self.lookahead_next >= 1 and pages_after >= 1 and n < out_plan.len) {
            var r = template;
            r.page_index = current_page + 1;
            out_plan[n] = .{ .request = r, .priority = .next_page_1 };
            n += 1;
        }
        if (self.lookahead_prev >= 1 and current_page > 0 and n < out_plan.len) {
            var r = template;
            r.page_index = current_page - 1;
            out_plan[n] = .{ .request = r, .priority = .prev_page_1 };
            n += 1;
        }
        var step: u32 = 2;
        while (step <= self.lookahead_next and n < out_plan.len) : (step += 1) {
            if (step <= pages_after) {
                var r = template;
                r.page_index = current_page + step;
                out_plan[n] = .{
                    .request = r,
                    .priority = if (step == 2) .next_page_2 else .prefetch_low,
                };
                n += 1;
            }
        }
        return n;
    }

    /// Enqueue only uncached neighbor tiles into `mailbox`.
    pub fn submitMissing(
        self: PrefetchPlanner,
        doc_id: u32,
        current_page: u32,
        total_pages: u32,
        template: TileRequest,
        cache: anytype,
        mailbox: anytype,
    ) usize {
        var plan: [8]PlannedPrefetch = undefined;
        const count = self.planNeighbors(current_page, total_pages, template, &plan);
        var submitted: usize = 0;
        for (plan[0..count]) |item| {
            const key = TileKey.fromRequest(doc_id, item.request);
            if (cache.contains(key)) {
                mailbox.stats.jobs_skipped_cached += 1;
                continue;
            }
            if (mailbox.submit(doc_id, item.request, item.priority)) {
                submitted += 1;
            }
        }
        return submitted;
    }
};

/// Default dual-core mailbox sized for compact EK-RA8D2 shared SRAM (4 x 16 KiB staging = 64 KiB).
pub const CompactPrerenderMailbox = PrerenderMailbox(16, 4, 16 * 1024);

const adapters = @import("adapters.zig");

test "SpscRing push/pop ordering and wraparound" {
    var ring: SpscRing(u32, 4) = .{};
    try std.testing.expect(ring.isEmpty());
    for (0..4) |i| {
        try std.testing.expect(ring.push(@intCast(i + 10)));
    }
    try std.testing.expect(ring.isFull());
    try std.testing.expect(!ring.push(99));

    try std.testing.expectEqual(@as(?u32, 10), ring.pop());
    try std.testing.expectEqual(@as(?u32, 11), ring.pop());
    try std.testing.expect(ring.push(42));
    try std.testing.expectEqual(@as(?u32, 12), ring.pop());
    try std.testing.expectEqual(@as(?u32, 13), ring.pop());
    try std.testing.expectEqual(@as(?u32, 42), ring.pop());
    try std.testing.expect(ring.isEmpty());
}

test "PrerenderMailbox CPU1 background render, prefetch hit, and generation cancel" {
    var comic = adapters.ComicAdapter.init(.cbz, .{ .page_count = 10 });
    const provider = comic.provider();

    const TestCache = tile_cache.TileCache(8, 256);
    const TestMailbox = PrerenderMailbox(8, 4, 256);

    var cache = TestCache.init();
    var mailbox: TestMailbox = .{};
    const planner: PrefetchPlanner = .{ .lookahead_next = 2, .lookahead_prev = 1 };

    const tmpl: TileRequest = .{
        .page_index = 2,
        .tile_x = 0,
        .tile_y = 0,
        .tile_w = 16,
        .tile_h = 16,
        .pixel_format = .gray8,
    };

    const submitted = planner.submitMissing(101, 2, 10, tmpl, &cache, &mailbox);
    try std.testing.expectEqual(@as(usize, 3), submitted);

    const steps = mailbox.runCpu1Batch(provider, 8);
    try std.testing.expectEqual(@as(usize, 3), steps);
    const drained = mailbox.drainCompletions(&cache);
    try std.testing.expectEqual(@as(usize, 3), drained.committed);
    try std.testing.expectEqual(@as(usize, 0), drained.errors);

    var p3_req = tmpl;
    p3_req.page_index = 3;
    try std.testing.expect(cache.get(TileKey.fromRequest(101, p3_req)) != null);
    try std.testing.expectEqual(@as(u64, 1), cache.stats.prefetch_hits);

    var p5_req = tmpl;
    p5_req.page_index = 5;
    try std.testing.expect(mailbox.submit(101, p5_req, .next_page_1));
    _ = mailbox.bumpGeneration();
    _ = mailbox.runCpu1Batch(provider, 4);
    const cancelled_drain = mailbox.drainCompletions(&cache);
    try std.testing.expectEqual(@as(usize, 0), cancelled_drain.committed);
    try std.testing.expectEqual(@as(usize, 1), cancelled_drain.discarded_stale);
    try std.testing.expectEqual(@as(u64, 1), mailbox.stats.jobs_cancelled);
}
