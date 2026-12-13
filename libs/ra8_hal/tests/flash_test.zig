const std = @import("std");
const flash = @import("flash");

test "freq and ecc register words" {
    try std.testing.expectEqual(@as(u32, 0x1E00_00FA), flash.mrcfreqWord(250));
    try std.testing.expectEqual(@as(u32, 0xE100_007D), flash.mrefreqWord(125));
    try std.testing.expectEqual(@as(u16, 0xC001), flash.mrceeccWord(true));
    try std.testing.expectEqual(@as(u16, 0xC000), flash.mrceeccWord(false));
    try std.testing.expectEqual(@as(u16, 0x8C02), flash.mrcdeccWord(true));
    try std.testing.expectEqual(@as(u16, 0x8C00), flash.mrcdeccWord(false));
    try std.testing.expect(flash.validateInitFreq(250, 125));
    try std.testing.expect(!flash.validateInitFreq(251, 125));
    try std.testing.expect(!flash.validateInitFreq(250, 126));
}

test "window allows and write block validation" {
    try std.testing.expect(flash.windowAllows(0xFFFF_FFF0, 0x20, 0, 0));
    try std.testing.expect(flash.windowAllows(0x0200_0100, 32, 0x0200_0100, 0x0200_0200));
    try std.testing.expect(!flash.windowAllows(0x0200_01F0, 32, 0x0200_0100, 0x0200_0200));

    try std.testing.expectEqual(flash.k_ra8_ok, flash.validateWriteBlock(0x0200_0000, 32, 0, 0));
    try std.testing.expectEqual(flash.k_ra8_err_invalid_arg, flash.validateWriteBlock(0x0200_0000, 0, 0, 0));
    try std.testing.expectEqual(flash.k_ra8_err_invalid_arg, flash.validateWriteBlock(0x0200_0010, 32, 0, 0));
    try std.testing.expectEqual(flash.k_ra8_err_out_of_range, flash.validateWriteBlock(0x0200_0000, 32, 0x0200_1000, 0x0200_2000));
}

test "program gate, block protect, lock_set and mrcps helpers" {
    const s_en = flash.programGateReg(flash.world_s, true);
    try std.testing.expectEqual(flash.off_mrcpc1, s_en.off);
    try std.testing.expectEqual(flash.mrcpc1_enable, s_en.value);

    const ns_dis = flash.blockProtectReg(flash.world_ns, false);
    try std.testing.expectEqual(flash.off_mrcbprot0, ns_dis.off);
    try std.testing.expectEqual(flash.mrcbprot0_unlock, ns_dis.value);

    try std.testing.expectEqual(@as(?u16, flash.off_mrcbprot0), flash.lockSetReg(0x0200_0000, 0x8801));
    try std.testing.expectEqual(@as(?u16, flash.off_mrcbprot1), flash.lockSetReg(0x0208_0000, 0x4401));
    try std.testing.expectEqual(@as(?u16, null), flash.lockSetReg(0x01FF_FFFF, 0x8801));
    try std.testing.expectEqual(@as(?u16, null), flash.lockSetReg(0x0200_0000, 0x1200));

    try std.testing.expect(flash.bufferReady(0));
    try std.testing.expect(!flash.bufferReady(flash.mrcps_prgbsyc));
    try std.testing.expect(!flash.bufferReady(flash.mrcps_abuffull));
    try std.testing.expect(flash.commitDone(flash.mrcps_abufemp));
    try std.testing.expect(!flash.commitDone(0));
    try std.testing.expect(!flash.commitDone(flash.mrcps_abufemp | flash.mrcps_prgbsyc));
}
