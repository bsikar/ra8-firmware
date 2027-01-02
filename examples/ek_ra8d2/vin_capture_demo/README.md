# vin_capture_demo

Standalone `ra8_vin` + `ra8_mipi_csi` capture lifecycle demo for EK-RA8D2.
Initializes MIPI CSI-2 (2 lanes, VC0, YUV422 data type), starts CSI-2 receive,
initializes VIN with triple-buffered 128-byte-aligned framebuffers, programs
preclip, data mode, and UDS scaling, arms and starts VIN capture, inspects
live module status, active buffer ID, line counter, and interrupt status
registers, then cleanly disarms VIN and stops/deinits both peripherals.
