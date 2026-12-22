const k_ra8_ok: u16 = 0;

const k_wlun_print_cap: u32 = 160;
const k_wlun_block_size: u32 = 512;
const k_wlun_pat_lun_mul: u32 = 97;
const k_wlun_pat_lba_mul: u32 = 7;
const k_wlun_pat_bias: u32 = 0x5A;

const k_wlun_hex_chars_u32: u8 = 8;
const k_wlun_dec_chars_u32: u8 = 10;
const k_wlun_nibble_bits: u8 = 4;
const k_wlun_hex_digit_split: u32 = 10;
const k_wlun_nibble_mask: u32 = 0xF;
const k_wlun_dec_radix: u32 = 10;

inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}

pub export fn wlun_pattern_fill(lun: u32, lba: u32, out: [*]u8) callconv(.c) void {
    var i: u32 = 0;
    while (i < k_wlun_block_size) : (i += 1) {
        const v: u32 = (lun *% k_wlun_pat_lun_mul) +% (lba *% k_wlun_pat_lba_mul) +% i +% k_wlun_pat_bias;
        out[i] = @truncate(v);
    }
}

pub export fn wlun_nibble_to_hex(nibble: u32) callconv(.c) u8 {
    if (nibble < k_wlun_hex_digit_split) {
        return @intCast('0' + nibble);
    }
    return @intCast('A' + nibble - k_wlun_hex_digit_split);
}

pub export fn wlun_str_len(text: [*:0]const u8) callconv(.c) u32 {
    var len: u32 = 0;
    while (len < k_wlun_print_cap) : (len += 1) {
        if (text[len] == 0) {
            break;
        }
    }
    return len;
}

pub export fn wlun_sci_write(data: [*]const u8, len: u32) callconv(.c) u16 {
    return ra8_board_uart_console_write(data, len);
}

pub export fn wlun_print(text: [*:0]const u8) callconv(.c) u16 {
    return wlun_sci_write(@ptrCast(text), wlun_str_len(text));
}

pub export fn wlun_print_dec(value: u32) callconv(.c) u16 {
    var scratch: [k_wlun_dec_chars_u32]u8 = @splat(0);
    var out: [k_wlun_dec_chars_u32]u8 = @splat(0);
    var count: u8 = 0;
    var v: u32 = value;
    if (v == 0) {
        out[0] = '0';
        return wlun_sci_write(&out, 1);
    }
    while (v != 0) {
        if (count >= k_wlun_dec_chars_u32) {
            break;
        }
        scratch[count] = @intCast('0' + (v % k_wlun_dec_radix));
        v /= k_wlun_dec_radix;
        count += 1;
    }
    var i: u8 = 0;
    while (i < count) : (i += 1) {
        out[i] = scratch[count - 1 - i];
    }
    return wlun_sci_write(&out, count);
}

pub export fn wlun_print_hex(value: u32, digits: u8) callconv(.c) u16 {
    var out: [k_wlun_hex_chars_u32]u8 = @splat(0);
    const width: u8 = if (digits > k_wlun_hex_chars_u32) k_wlun_hex_chars_u32 else digits;
    var i: u8 = 0;
    while (i < width) : (i += 1) {
        const shift: u5 = @intCast((width - 1 - i) * k_wlun_nibble_bits);
        out[i] = wlun_nibble_to_hex((value >> shift) & k_wlun_nibble_mask);
    }
    return wlun_sci_write(&out, width);
}

pub export fn wlun_print_fail(what: [*:0]const u8, err: u16) callconv(.c) u16 {
    var e = wlun_print("ra8d2 wlun: FAIL ");
    if (e != k_ra8_ok) return e;
    e = wlun_print(what);
    if (e != k_ra8_ok) return e;
    e = wlun_print(" err=0x");
    if (e != k_ra8_ok) return e;
    e = wlun_print_hex(err, k_wlun_hex_chars_u32);
    if (e != k_ra8_ok) return e;
    return wlun_print("\r\n");
}
