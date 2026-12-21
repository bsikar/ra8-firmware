// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Curated minimized seed corpora committed under `tests/fuzz/corpus/`
//! (RA8FW-1717). Every file under `tests/fuzz/corpus/<target>/` is embedded
//! here at comptime so deterministic CI replay (`zig build test -Dsuite=fuzz`)
//! and coverage-guided fuzzing (`--fuzz`) share the exact same seed set with
//! zero runtime filesystem dependency.

pub const fw_tls = [_][]const u8{
    @embedFile("corpus/fuzz_fw_tls/record_appdata.bin"),
    @embedFile("corpus/fuzz_fw_tls/client_hello.bin"),
    @embedFile("corpus/fuzz_fw_tls/server_hello.bin"),
    @embedFile("corpus/fuzz_fw_tls/asn1_der_seq.bin"),
    @embedFile("corpus/fuzz_fw_tls/x509_pem.pem"),
};

pub const ra8_tcpip = [_][]const u8{
    @embedFile("corpus/fuzz_ra8_tcpip/eth_arp_req.bin"),
    @embedFile("corpus/fuzz_ra8_tcpip/eth_ipv4_icmp.bin"),
    @embedFile("corpus/fuzz_ra8_tcpip/eth_tcp_http.bin"),
    @embedFile("corpus/fuzz_ra8_tcpip/dns_response_a.bin"),
    @embedFile("corpus/fuzz_ra8_tcpip/dhcp_offer.bin"),
};

pub const ra8_usb_core = [_][]const u8{
    @embedFile("corpus/fuzz_ra8_usb_core/setup_get_dev_desc.bin"),
    @embedFile("corpus/fuzz_ra8_usb_core/device_desc.bin"),
    @embedFile("corpus/fuzz_ra8_usb_core/msc_cbw_inquiry.bin"),
    @embedFile("corpus/fuzz_ra8_usb_core/cdc_set_line_coding.bin"),
    @embedFile("corpus/fuzz_ra8_usb_core/dfu_dnload.bin"),
};

pub const ra8_ble_host = [_][]const u8{
    @embedFile("corpus/fuzz_ra8_ble_host/h4_cmd_complete.bin"),
    @embedFile("corpus/fuzz_ra8_ble_host/h4_acl_att_mtu.bin"),
    @embedFile("corpus/fuzz_ra8_ble_host/l2cap_conn_param_req.bin"),
    @embedFile("corpus/fuzz_ra8_ble_host/att_read_group_type.bin"),
    @embedFile("corpus/fuzz_ra8_ble_host/smp_pairing_req.bin"),
};

pub const fw_deflate = [_][]const u8{
    @embedFile("corpus/fuzz_fw_deflate/raw_deflate.bin"),
    @embedFile("corpus/fuzz_fw_deflate/zlib_valid.bin"),
    @embedFile("corpus/fuzz_fw_deflate/gzip_valid.bin"),
    @embedFile("corpus/fuzz_fw_deflate/zip_valid.bin"),
};

pub const fw_xz = [_][]const u8{
    @embedFile("corpus/fuzz_fw_xz/xz_crc32_min.xz"),
    @embedFile("corpus/fuzz_fw_xz/xz_sha256_min.xz"),
    @embedFile("corpus/fuzz_fw_xz/xz_magic_trunc.bin"),
};

pub const fw_webp_core = [_][]const u8{
    @embedFile("corpus/fuzz_fw_webp_core/vp8l_1x1.webp"),
    @embedFile("corpus/fuzz_fw_webp_core/vp8x_hdr.webp"),
    @embedFile("corpus/fuzz_fw_webp_core/vp8_keyframe_hdr.webp"),
};

pub const fw_imgdec_codec = [_][]const u8{
    @embedFile("corpus/fuzz_fw_imgdec_codec/min_1x1.png"),
    @embedFile("corpus/fuzz_fw_imgdec_codec/min_2x2.bmp"),
    @embedFile("corpus/fuzz_fw_imgdec_codec/min_1x1.gif"),
    @embedFile("corpus/fuzz_fw_imgdec_codec/min_hdr.jpg"),
};

pub const fw_ttf = [_][]const u8{
    @embedFile("corpus/fuzz_fw_ttf/sfnt_header.ttf"),
    @embedFile("corpus/fuzz_fw_ttf/ttc_header.ttc"),
    @embedFile("corpus/fuzz_ra8_stbtt/crash-3c1c53513113a34cbe60414887e1632540bade93"),
    @embedFile("corpus/fuzz_ra8_stbtt/crash-88158f714d4c18ef9f1740da25c4e8413512ae3d"),
};

pub const fw_reflow = [_][]const u8{
    @embedFile("corpus/fuzz_fw_reflow/css_inline.css"),
    @embedFile("corpus/fuzz_fw_reflow/svg_doc.svg"),
    @embedFile("corpus/fuzz_fw_reflow/svg_path.txt"),
    @embedFile("corpus/fuzz_fw_reflow/entity_mdash.txt"),
};

pub const fw_epub = [_][]const u8{
    @embedFile("corpus/fuzz_fw_epub/container.xml"),
    @embedFile("corpus/fuzz_fw_epub/content.opf"),
    @embedFile("corpus/fuzz_fw_epub/toc.ncx"),
    @embedFile("corpus/fuzz_fw_epub/nav.xhtml"),
    @embedFile("corpus/fuzz_fw_epub/minimal.epub"),
};

pub const ra8_wear_level = [_][]const u8{
    @embedFile("corpus/fuzz_ra8_wear_level/nor_block_hdr.bin"),
    @embedFile("corpus/fuzz_ra8_wear_level/nand_anchor.bin"),
    @embedFile("corpus/fuzz_ra8_wear_level/bbt_image.bin"),
    @embedFile("corpus/fuzz_ra8_wear_level/ecc_sector_518.bin"),
};

pub const fw_fs = [_][]const u8{
    @embedFile("corpus/fuzz_fw_fs/fat16_bpb.bin"),
    @embedFile("corpus/fuzz_fw_fs/exfat_boot.bin"),
    @embedFile("corpus/fuzz_fw_fs/gpt_header.bin"),
};

pub const ra8_c6proto = [_][]const u8{
    @embedFile("corpus/fuzz_ra8_c6proto/protobuf_rpc.bin"),
    @embedFile("corpus/fuzz_ra8_c6proto/serial_tlv.bin"),
    @embedFile("corpus/fuzz_ra8_c6proto/spi_rpc_frame.bin"),
    @embedFile("corpus/fuzz_ra8_c6proto/priv_init.bin"),
};

pub const fw_npu = [_][]const u8{
    @embedFile("corpus/fuzz_fw_npu/tfl3_min.tflite"),
    @embedFile("corpus/fuzz_fw_npu/vela_cop1.bin"),
    @embedFile("corpus/fuzz_fw_npu/vela_cmd_stream.bin"),
    @embedFile("corpus/fuzz_fw_npu/offline_alloc.bin"),
    @embedFile("corpus/fuzz_fw_npu/vela_npub.bin"),
};

// --- tests ---

test "all curated corpus seeds are non-empty" {
    const std = @import("std");
    const groups = .{
        fw_tls,     ra8_tcpip,   ra8_usb_core, ra8_ble_host,
        fw_deflate, fw_xz,       fw_webp_core, fw_imgdec_codec,
        fw_ttf,     fw_reflow,   fw_epub,      ra8_wear_level,
        fw_fs,      ra8_c6proto, fw_npu,
    };
    inline for (groups) |g| {
        try std.testing.expect(g.len >= 2);
        for (g) |seed| {
            try std.testing.expect(seed.len > 0);
        }
    }
}
