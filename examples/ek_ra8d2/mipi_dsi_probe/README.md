# mipi_dsi_probe

Standalone `ra8_mipi` example on EK-RA8D2 exercising MIPI D-PHY lane/clock
configuration and timing lookup, DSI-2 initialization, video-mode timing setup
(`video_configure` + `set_video_timing`), real low-power DCS short/long command
TX (`0x05` Soft Reset, `0x15` Pixel Format, `0x39` Column Address Set), link
status inspection, and MIPI CSI-2 receiver initialization + module info readback.
