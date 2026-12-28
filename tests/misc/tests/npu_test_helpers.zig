// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig NPU test fixture types, constants, and fake blob for `tests/misc/tests/ra8_npu*.zig`.

const soc = @import("ra8_regs");
const err = @import("fw_core").err;
pub const Ra8Err = err.Err;
pub const ra8_mstp = soc.mstp.ra8_mstp;
// ---- NPU registers (ra8_regs.npu) & HAL/loader/blob -------------------------
pub const ra8_mem_mram_base: u32 = 0x0200_0000;
pub const ra8_mem_ospi_cs0_base: u32 = 0x8000_0000;
pub const ra8_mem_ospi_cs1_base: u32 = 0x9000_0000;

pub const ra8_npu_base_addr = soc.npu.ra8_npu_base_addr;
pub const ra8_npu_off_id = soc.npu.ra8_npu_off_id;
pub const ra8_npu_off_status = soc.npu.ra8_npu_off_status;
pub const ra8_npu_off_cmd = soc.npu.ra8_npu_off_cmd;
pub const ra8_npu_off_reset = soc.npu.ra8_npu_off_reset;
pub const ra8_npu_off_qbase_lo = soc.npu.ra8_npu_off_qbase_lo;
pub const ra8_npu_off_qbase_hi = soc.npu.ra8_npu_off_qbase_hi;
pub const ra8_npu_off_qread = soc.npu.ra8_npu_off_qread;
pub const ra8_npu_off_qsize = soc.npu.ra8_npu_off_qsize;
pub const ra8_npu_off_prot = soc.npu.ra8_npu_off_prot;
pub const ra8_npu_off_config = soc.npu.ra8_npu_off_config;
pub const ra8_npu_off_basep0_lo = soc.npu.ra8_npu_off_basep0_lo;
pub const Ra8NpuRegionIdx = soc.npu.Ra8NpuRegionIdx;
pub const ra8_npu_region_0 = soc.npu.ra8_npu_region_0;
pub const ra8_npu_region_1 = soc.npu.ra8_npu_region_1;
pub const ra8_npu_region_2 = soc.npu.ra8_npu_region_2;
pub const ra8_npu_region_count = soc.npu.ra8_npu_region_count;
pub const ra8_npu_reg_hi_offset = soc.npu.ra8_npu_reg_hi_offset;
pub const ra8_npu_basep_stride_bytes = soc.npu.ra8_npu_basep_stride_bytes;
pub const ra8_npu_cmd_run_bit = soc.npu.ra8_npu_cmd_run_bit;
pub const ra8_npu_cmd_clear_irq_bit = soc.npu.ra8_npu_cmd_clear_irq_bit;
pub const ra8_npu_status_state_bit = soc.npu.ra8_npu_status_state_bit;
pub const ra8_npu_status_irq_raised_bit = soc.npu.ra8_npu_status_irq_raised_bit;
pub const ra8_npu_status_bus_error_bit = soc.npu.ra8_npu_status_bus_error_bit;
pub const ra8_npu_status_reset_bit = soc.npu.ra8_npu_status_reset_bit;
pub const ra8_npu_status_cmd_parse_bit = soc.npu.ra8_npu_status_cmd_parse_bit;
pub const ra8_npu_status_cmd_end_bit = soc.npu.ra8_npu_status_cmd_end_bit;
pub const ra8_npu_status_ecc_fault_bit = soc.npu.ra8_npu_status_ecc_fault_bit;
pub const ra8_npu_reg = soc.npu.ra8_npu_reg;

pub const Ra8NpuJob = extern struct {
    cmd_stream: ?*const anyopaque = null,
    cmd_stream_bytes: u32 = 0,
    region_count: u8 = 0,
    region_base: [ra8_npu_region_count]u64 = @splat(0),
};

pub const Ra8NpuStatus = extern struct {
    raw: u32 = 0,
    running: bool = false,
    irq_raised: bool = false,
    cmd_end: bool = false,
    fault: bool = false,
};

pub const ra8_npu_fake_magic: u32 = 0x5E55_0000;
pub const ra8_npu_fake_magic_mask: u32 = 0xFFFF_0000;
pub const ra8_npu_fake_op_mask: u32 = 0x0000_FFFF;
pub const ra8_npu_fake_op_copy: u32 = 0x0001;
pub const ra8_npu_fake_op_addk: u32 = 0x0002;
pub const ra8_npu_fake_word_op: u32 = 0;
pub const ra8_npu_fake_word_src: u32 = 1;
pub const ra8_npu_fake_word_dst: u32 = 2;
pub const ra8_npu_fake_word_count: u32 = 3;
pub const ra8_npu_fake_word_const: u32 = 4;
pub const ra8_npu_fake_word_num: u32 = 5;
pub const ra8_npu_fake_header_bytes: u32 = 20;
pub const ra8_npu_fake_max_bytes: u32 = 4096;
pub const ra8_npu_fake_byte_mask: u32 = 0xFF;

pub const ra8_npu_blob_magic: u32 = 0x3155_504E;
pub const ra8_npu_blob_version: u32 = 1;
pub const ra8_npu_blob_word_magic: u32 = 0;
pub const ra8_npu_blob_word_version: u32 = 1;
pub const ra8_npu_blob_word_total_bytes: u32 = 2;
pub const ra8_npu_blob_word_region_count: u32 = 3;
pub const ra8_npu_blob_word_cmd_offset: u32 = 4;
pub const ra8_npu_blob_word_cmd_bytes: u32 = 5;
pub const ra8_npu_blob_word_accel: u32 = 6;
pub const ra8_npu_blob_word_checksum: u32 = 7;
pub const ra8_npu_blob_header_words: u32 = 8;

pub const Ra8NpuBlobRdesc = u32;
pub const ra8_npu_blob_rdesc_role: Ra8NpuBlobRdesc = 0;
pub const ra8_npu_blob_rdesc_flags: Ra8NpuBlobRdesc = 1;
pub const ra8_npu_blob_rdesc_size: Ra8NpuBlobRdesc = 2;
pub const ra8_npu_blob_rdesc_data_offset: Ra8NpuBlobRdesc = 3;
pub const ra8_npu_blob_region_words: Ra8NpuBlobRdesc = 4;

pub const ra8_npu_blob_header_bytes: u32 = 32;
pub const ra8_npu_blob_region_desc_bytes: u32 = 16;
pub const ra8_npu_blob_word_bytes: u32 = 4;
pub const ra8_npu_blob_arena_align: u32 = 16;

pub const ra8_npu_blob_role_weights: u32 = 0;
pub const ra8_npu_blob_role_scratch: u32 = 1;
pub const ra8_npu_blob_role_input: u32 = 2;
pub const ra8_npu_blob_role_output: u32 = 3;
pub const ra8_npu_blob_role_other: u32 = 4;

pub const ra8_npu_blob_rflag_baked: u32 = 0x1;
pub const ra8_npu_blob_rflag_alias: u32 = 0x2;
pub const ra8_npu_blob_accel_ethos_u55_256: u32 = 256;
pub const ra8_npu_blob_fnv_offset: u32 = 0x811C_9DC5;
pub const ra8_npu_blob_fnv_prime: u32 = 0x0100_0193;

pub fn ra8_npu_blob_read_word(buf: ?[*]const u8, byte_off: u32) u32 {
    var value: u32 = 0;
    for (0..4) |i| {
        value |= @as(u32, buf.?[byte_off + @as(u32, @intCast(i))]) << @intCast(i * 8);
    }
    return value;
}

pub const ra8_npu_max_models: u32 = 16;
pub const ra8_npu_xip_ospi_cs0_min: u32 = 0x8000_0000;
pub const ra8_npu_xip_ospi_cs1_min: u32 = 0x9000_0000;
pub const ra8_npu_xip_ospi_cs_size: u32 = 0x1000_0000;

pub const Ra8NpuArena = extern struct {
    base: ?[*]u8 = null,
    bytes: u32 = 0,
};

pub const Ra8NpuFlashWindow = extern struct {
    mapped_base: ?*const anyopaque = null,
    xip_base: u32 = 0,
    window_bytes: u32 = 0,
};

pub const Ra8NpuModelEntry = extern struct {
    blob: ?*const anyopaque = null,
    blob_bytes: u32 = 0,
    xip_addr: u32 = 0,
};

pub const Ra8NpuModelTable = extern struct {
    models: ?[*]const Ra8NpuModelEntry = null,
    count: u32 = 0,
};

const s_ra8_npu_model_addk_fake_data align(4) = [_]u8{
    0x4E, 0x50, 0x55, 0x31, 0x01, 0x00, 0x00, 0x00, 0xE4, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00,
    0x50, 0x00, 0x00, 0x00, 0x14, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x47, 0x1D, 0x0E, 0x41,
    0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0x64, 0x00, 0x00, 0x00,
    0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0xA4, 0x00, 0x00, 0x00,
    0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x02, 0x00, 0x55, 0x5E, 0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00,
    0x11, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x03, 0x0A, 0x11, 0x18, 0x1F, 0x26, 0x2D, 0x34, 0x3B, 0x42, 0x49, 0x50,
    0x57, 0x5E, 0x65, 0x6C, 0x73, 0x7A, 0x81, 0x88, 0x8F, 0x96, 0x9D, 0xA4, 0xAB, 0xB2, 0xB9, 0xC0,
    0xC7, 0xCE, 0xD5, 0xDC, 0xE3, 0xEA, 0xF1, 0xF8, 0xFF, 0x06, 0x0D, 0x14, 0x1B, 0x22, 0x29, 0x30,
    0x37, 0x3E, 0x45, 0x4C, 0x53, 0x5A, 0x61, 0x68, 0x6F, 0x76, 0x7D, 0x84, 0x8B, 0x92, 0x99, 0xA0,
    0xA7, 0xAE, 0xB5, 0xBC,
};

pub fn ra8_npu_model_addk_fake_blob() ?[*]const u8 {
    return &s_ra8_npu_model_addk_fake_data;
}

pub fn ra8_npu_model_addk_fake_bytes() u32 {
    return @intCast(s_ra8_npu_model_addk_fake_data.len);
}
