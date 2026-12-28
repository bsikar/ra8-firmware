const core = @import("fw_core");
const board = @import("ra8_board");

const k_ra8_ok: u16 = core.err.ok;

const wlun_block_size: u32 = 512;
const wlun_pat_lun_mul: u32 = 97;
const wlun_pat_lba_mul: u32 = 7;
const wlun_pat_bias: u32 = 0x5A;

const wlun_hex_chars_u32: u8 = 8;
const wlun_dec_chars_u32: u8 = 10;
const wlun_nibble_bits: u8 = 4;
const wlun_hex_digit_split: u32 = 10;
const wlun_nibble_mask: u32 = 0xF;
const wlun_dec_radix: u32 = 10;

pub fn wlun_pattern_fill(lun: u32, lba: u32, out: [*]u8) callconv(.c) void {
    var i: u32 = 0;
    while (i < wlun_block_size) : (i += 1) {
        const v: u32 = (lun *% wlun_pat_lun_mul) +% (lba *% wlun_pat_lba_mul) +% i +% wlun_pat_bias;
        out[i] = @truncate(v);
    }
}

fn wlun_nibble_to_hex(nibble: u32) callconv(.c) u8 {
    if (nibble < wlun_hex_digit_split) {
        return @intCast('0' + nibble);
    }
    return @intCast('A' + nibble - wlun_hex_digit_split);
}

fn wlun_sci_write(data: []const u8) u16 {
    return board.console.write(data);
}

pub fn wlun_print(text: []const u8) u16 {
    return wlun_sci_write(text);
}

pub fn wlun_print_dec(value: u32) callconv(.c) u16 {
    var scratch: [wlun_dec_chars_u32]u8 = @splat(0);
    var out: [wlun_dec_chars_u32]u8 = @splat(0);
    var count: u8 = 0;
    var v: u32 = value;
    if (v == 0) {
        out[0] = '0';
        return wlun_sci_write(out[0..1]);
    }
    while (v != 0) {
        if (count >= wlun_dec_chars_u32) {
            break;
        }
        scratch[count] = @intCast('0' + (v % wlun_dec_radix));
        v /= wlun_dec_radix;
        count += 1;
    }
    var i: u8 = 0;
    while (i < count) : (i += 1) {
        out[i] = scratch[count - 1 - i];
    }
    return wlun_sci_write(out[0..count]);
}

pub fn wlun_print_hex(value: u32, digits: u8) callconv(.c) u16 {
    var out: [wlun_hex_chars_u32]u8 = @splat(0);
    const width: u8 = if (digits > wlun_hex_chars_u32) wlun_hex_chars_u32 else digits;
    var i: u8 = 0;
    while (i < width) : (i += 1) {
        const shift: u5 = @intCast((width - 1 - i) * wlun_nibble_bits);
        out[i] = wlun_nibble_to_hex((value >> shift) & wlun_nibble_mask);
    }
    return wlun_sci_write(out[0..width]);
}

pub fn wlun_print_fail(what: []const u8, err: u16) u16 {
    var e = wlun_print("ra8d2 wlun: FAIL ");
    if (e != k_ra8_ok) return e;
    e = wlun_print(what);
    if (e != k_ra8_ok) return e;
    e = wlun_print(" err=0x");
    if (e != k_ra8_ok) return e;
    e = wlun_print_hex(err, wlun_hex_chars_u32);
    if (e != k_ra8_ok) return e;
    return wlun_print("\r\n");
}
