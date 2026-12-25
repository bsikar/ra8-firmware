# photo_booth

**Status:** Validated on physical EK-RA8D2 + OV5640 camera hardware (boot `hw-selftest` verified live OV5640 capture, all 8 pixel effects, and software JPEG encoding).

Standalone EK-RA8D2 Photo Booth firmware supporting live video viewfinder/recording, still photo shutter capture (software JPEG encoding via `fw_camera_io`), and real-time pixel effects (`effects.zig`).

## Controls

- **SW1 short press / touch top-left:** Cycle visual effect (`normal`, `grayscale`, `sepia`, `invert`, `mirror`, `posterize`, `bayer_dither`, `frame_border`).
- **SW2 short press / touch center:** Trigger still capture (in Photo mode) or start/stop MJPEG video frame recording (in Video mode).
- **SW1+SW2 / touch top-right:** Toggle between **Photo** and **Video** capture modes.

## EK-RA8D2 Hardware Note

On EK-RA8D2 (`ra8_board_ek_ra8d2`), DVP camera lines `P902`/`PB02`/`PB03`/`PB04` on J35 are shared with the parallel-RGB LCD interface (`GLCDC`). This application captures into SDRAM (`linksection(".sdram_bss")`), applies effects in software, encodes JPEG frames via `fw_camera_codec_jpeg_sw`, and updates the display PAL surface (`ra8_display_pal` + `fw_gfx`), falling back to a live animated test-pattern generator when an OV5640 sensor is absent.
