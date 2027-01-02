# glcdc_drw_compositor

Combined GLCDC + Dave2D (DRW) hardware-accelerated compositor demo for EK-RA8D2.
Initializes GLCDC layer 1 via `ra8_display_pal` targeting an RGB565 framebuffer,
binds Dave2D (`ra8_drw`) directly to that same live framebuffer, composites a
solid background, an opaque green panel, and an alpha-blended red overlay via
hardware DRW draw calls, flushes the display layer, verifies all four region
pixel values (background, green, overlap, red-over-background), and logs the
deterministic FNV-1a framebuffer CRC over UART.
