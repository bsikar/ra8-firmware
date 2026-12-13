// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Single-core TrustZone bring-up for a RAM-resident NS image.

const k_ra8_ok: u16 = 0;
const k_ra8_sau_attr_ns: u8 = 0;

const k_sbns_ns_load_base: usize = 0x02080000;
const k_sbns_ns_run_base: usize = 0x32100000;
const k_sbns_ns_copy_size: usize = 0x00010000;

const k_tz_ns_code_base: usize = 0x10000000;
const k_tz_ns_code_size: u32 = 0x10000000;
const k_tz_ns_sram_base: usize = 0x30000000;
const k_tz_ns_sram_size: u32 = 0x10000000;
const k_tz_ns_per_base: usize = 0x50000000;
const k_tz_ns_per_size: u32 = 0x90000000;
const k_tz_sramsabar0_val: u32 = 0x00080000;
const k_tz_sramsabar1_val: u32 = 0x00100000;
const k_tz_sramsabar2_val: u32 = 0x00100000;
const k_tz_sramsabar3_val: u32 = 0x001A0000;

const ra8_sau_region_t = extern struct {
    base: usize = 0,
    size: u32 = 0,
    attr: u8 = 0,
};

const ra8_tz_partition_t = extern struct {
    sau_regions: [*]const ra8_sau_region_t,
    sram_boundary: *const [4]u32,
    sau_region_count: u8,
    sau_all_ns: bool,
};

extern fn ra8_tz_partition_apply(partition: *const ra8_tz_partition_t) callconv(.c) u16;

const k_regions = [3]ra8_sau_region_t{
    .{ .base = k_tz_ns_code_base, .size = k_tz_ns_code_size, .attr = k_ra8_sau_attr_ns },
    .{ .base = k_tz_ns_sram_base, .size = k_tz_ns_sram_size, .attr = k_ra8_sau_attr_ns },
    .{ .base = k_tz_ns_per_base, .size = k_tz_ns_per_size, .attr = k_ra8_sau_attr_ns },
};

const k_sram_boundary = [4]u32{
    k_tz_sramsabar0_val,
    k_tz_sramsabar1_val,
    k_tz_sramsabar2_val,
    k_tz_sramsabar3_val,
};

fn tzPartitionApply() u16 {
    const partition = ra8_tz_partition_t{
        .sau_regions = &k_regions,
        .sram_boundary = &k_sram_boundary,
        .sau_region_count = k_regions.len,
        .sau_all_ns = false,
    };
    return ra8_tz_partition_apply(&partition);
}

fn tzCopyNsImage() void {
    var src = k_sbns_ns_load_base;
    const src_end = k_sbns_ns_load_base + k_sbns_ns_copy_size;
    var dst = k_sbns_ns_run_base;
    while (src < src_end) : ({
        src += @sizeOf(u32);
        dst += @sizeOf(u32);
    }) {
        const dst_ptr: *volatile u32 = @ptrFromInt(dst);
        const src_ptr: *const volatile u32 = @ptrFromInt(src);
        dst_ptr.* = src_ptr.*;
    }
}

pub export fn ra8_trustzone_init() callconv(.c) void {
    if (tzPartitionApply() != k_ra8_ok) return;
    tzCopyNsImage();
}
