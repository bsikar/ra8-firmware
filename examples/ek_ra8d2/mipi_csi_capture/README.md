# mipi_csi_capture

Dedicated MIPI-CSI-2 + VIN camera capture pipeline example for EK-RA8D2.
Configures MIPI D-PHY in 2-lane CSI-2 device mode, brings up the MIPI CSI-2
receiver with ECC/EoTp, VC0 routing, RGB565/YUV422 data-type filters, and
short-packet FIFO, initializes VIN with triple-buffered 128-byte-aligned
framebuffers, preclip, data mode, and UDS scaling, starts both CSI-2 receive
and VIN capture, inspects CSI-2 module info and live lane/VC/PM + VIN capture
status registers, and performs an orderly disarm/stop/deinit teardown.
