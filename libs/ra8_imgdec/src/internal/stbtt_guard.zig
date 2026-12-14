//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig sfnt table-directory bounds validator run before `stbtt_InitFont()`.

const sfnt_offset_table_bytes: u64 = 12;
const sfnt_num_tables_off: u64 = 4;
const sfnt_table_record_bytes: u64 = 16;
const sfnt_record_tag_off: u64 = 0;
const sfnt_record_offset_off: u64 = 8;
const sfnt_record_length_off: u64 = 12;

const sfnt_tag_cmap: u32 = 0x636D6170;
const sfnt_tag_head: u32 = 0x68656164;
const sfnt_tag_maxp: u32 = 0x6D617870;

const cmap_hdr_bytes: u64 = 4;
const cmap_num_tables_off: u64 = 2;
const cmap_record_bytes: u64 = 8;
const head_loc_format_end: u64 = 52;
const maxp_num_glyphs_end: u64 = 6;

inline fn rdBeU16(buf: []const u8) u16 {
    return (@as(u16, buf[0]) << 8) | @as(u16, buf[1]);
}

inline fn rdBeU32(buf: []const u8) u32 {
    return (@as(u32, buf[0]) << 24) | (@as(u32, buf[1]) << 16) |
        (@as(u32, buf[2]) << 8) | @as(u32, buf[3]);
}

fn tableInternalInBounds(buf: []const u8, tag: u32, t_off: u64) bool {
    const buf_len: u64 = buf.len;
    if (tag == sfnt_tag_cmap) {
        if ((t_off + cmap_hdr_bytes) > buf_len) return false;
        const n_cmap = rdBeU16(buf[@intCast(t_off + cmap_num_tables_off)..][0..2]);
        if ((t_off + cmap_hdr_bytes + (@as(u64, n_cmap) * cmap_record_bytes)) > buf_len) {
            return false;
        }
        return true;
    }
    if (tag == sfnt_tag_head) {
        return (t_off + head_loc_format_end) <= buf_len;
    }
    if (tag == sfnt_tag_maxp) {
        return (t_off + maxp_num_glyphs_end) <= buf_len;
    }
    return true;
}

pub inline fn sfntDirInBounds(data: []const u8, fontstart: u32) bool {
    const buf_len: u64 = data.len;
    const start: u64 = fontstart;

    if ((start + sfnt_offset_table_bytes) > buf_len) return false;
    const num_tables = rdBeU16(data[@intCast(start + sfnt_num_tables_off)..][0..2]);

    const dir_end = start + sfnt_offset_table_bytes +
        (@as(u64, num_tables) * sfnt_table_record_bytes);
    if (dir_end > buf_len) return false;

    var i: u32 = 0;
    while (i < num_tables) : (i += 1) {
        const rec = start + sfnt_offset_table_bytes +
            (@as(u64, i) * sfnt_table_record_bytes);
        const tag = rdBeU32(data[@intCast(rec + sfnt_record_tag_off)..][0..4]);
        const t_off: u64 = rdBeU32(data[@intCast(rec + sfnt_record_offset_off)..][0..4]);
        const t_len: u64 = rdBeU32(data[@intCast(rec + sfnt_record_length_off)..][0..4]);
        if ((t_off + t_len) > buf_len) return false;
        if (!tableInternalInBounds(data, tag, t_off)) return false;
    }

    return true;
}
