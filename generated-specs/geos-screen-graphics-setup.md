# GEOS screen and graphics setup for the TRS-80 Model 4

## Status and scope

This is the proposed graphics design for the standalone GEOS conversion.
It addresses the change from the C64 GEOS 320x200 monochrome surface to the
Model 4's native 640x240 monochrome high-resolution display, while preserving
the source pixel size of icons, fonts, mouse pointers, and other visual
artifacts.

Evidence:

* `geos-conversion.md` requires a Model 4 high-resolution target, monochrome
  output, and a 640x240 expansion without enlarging individual artifacts.
* `generated-specs/OMNITERM_graphics_hardware_interface.md` establishes the
  common `$80`-`$83` interface, 640x240 visible area, 128x256 byte-addressable
  graphics RAM, and MSB-first packed pixels.
* `HiRes/ports.doc.txt` and `HiRes/GrafyxSolution.txt` agree on the port map
  and packed-pixel access but conflict on port `$83` bits 0–1.
* `geos/README.md` documents the original 320x200 monochrome surface.
* `geos/kernal/mouse/mouseptr.s` contains the source mouse pointer bitmap.
* `generated-specs/geos-system-calls-trs80.md` requires graphics calls to
  remain behind the GEOS API.

Hardware-specific facts, compatibility policy, and implementation proposals
are distinguished below. The final mode byte for the installed board still
requires emulator or hardware validation.

## 1. Display model

### 1.1 Native framebuffer

The backend shall target the visible region:

* physical width: 640 pixels;
* physical height: 240 pixels;
* one monochrome bit per pixel;
* 80 packed bytes per row;
* 19,200 visible bytes;
* graphics board address space: 128 byte columns by 256 rows.

Pixel `(x,y)` is addressed by:

```text
byte_column = x >> 3
bit_mask    = 1 << (7 - (x & 7))
row         = y
```

The leftmost pixel is bit 7. A single-pixel operation must read the selected
byte from `$82`, merge or clear the mask, and write the byte back. Bulk
operations may use `$83` auto-clocking after validating the selected board's
mode behavior.

The backend must clip all physical operations to `0 <= x < 640` and
`0 <= y < 240`. Off-screen board RAM is not part of the GEOS visible surface
unless a future scrolling feature explicitly adopts it.

### 1.2 Mode initialization

At graphics startup:

1. Select the normal keyboard/video mapping required to access the board.
2. Program a validated 640x240 graphics mode with the graphics display enabled.
3. Configure address clocking conservatively, with no automatic increment or
   decrement until the operation explicitly enables it.
4. Clear only the visible 80x240 byte region.
5. Leave the text overlay disabled for the normal GEOS desktop unless mixed
   mode is deliberately requested by a platform service.

The two references disagree on the meaning of port `$83` bits 0 and 1:
`ports.doc.txt` describes graphics enable and video wait, while
`GrafyxSolution.txt` describes graphics/alpha selection and 640x240 versus
512x192 selection. Therefore the mode constants shall be isolated in one
board-profile include and verified on the selected emulator or hardware.
Do not require Radio Shack-only ports `$8C`, `$8D`, or `$8E`.

## 2. Coordinate spaces and screen expansion

### 2.1 Physical and compatibility spaces

The renderer exposes two explicit coordinate spaces:

| Space | Extent | Use |
|---|---:|---|
| Physical | 640x240 | Framebuffer access, native desktop layout, fixed-size assets |
| GEOS compatibility | 320x200 | Existing applications and C64-derived layout coordinates |

New platform UI code should use physical coordinates directly. Existing GEOS
calls retain their logical 320x200 arguments and pass through a compatibility
mapping layer. The mapping is not a global bitmap scale because the target
requires individual artifacts to retain their source pixel dimensions.

### 2.2 Compatibility mapping

For logical positions and rectangles, use a configurable affine mapping:

```text
physical_x = round(logical_x * 2) + viewport_x
physical_y = round(logical_y * 240 / 200) + viewport_y
```

The initial profile uses `viewport_x = 0` and `viewport_y = 0`, so the logical
content occupies the full native width and height. The transform is applied
to geometry, clipping bounds, window placement, mouse hit regions, and text
origins. It is not applied to the width/height of fixed-size bitmap assets.

This produces a deliberate distinction:

* a logical line, rectangle, menu boundary, or window is expanded to use the
  larger layout;
* an 8x8 icon remains 8x8 physical pixels;
* the existing mouse pointer remains its source bitmap size;
* a font glyph is rendered at its selected native glyph dimensions, with its
  origin positioned through the active coordinate space.

When a logical rectangle is transformed, transform both endpoints and derive
the physical inclusive bounds from the transformed endpoints. Do not transform
width and endpoint independently, which would introduce one-pixel seams.
Expose the active transform to hit testing so a drawn control and its click
region cannot diverge.

The transform shall be centralized in `NormalizeX`/graphics-backend helpers;
individual applications must not duplicate it. A future native-resolution
profile may set the compatibility mapping to identity without changing the
GEOS-facing calls.

## 3. Monochrome rendering policy

The framebuffer has no GEOS color plane. Define the raster values as:

| GEOS intent | Physical result |
|---|---|
| Set/white pixel | Set the framebuffer bit |
| Clear/black pixel | Clear the framebuffer bit |
| Invert | XOR the selected framebuffer bit |
| Replace bitmap | Apply bitmap bits through the bitmap mask |
| Transparent bitmap pixel | Preserve the destination bit |
| Color/attribute request | Ignore color and preserve geometry, or return the documented unsupported result when color is semantically required |

Do not emulate color by reserving patterns unless a specific GEOS call
explicitly defines a monochrome fallback. Pattern fills remain valid as
monochrome stipples and must use the existing GEOS pattern semantics.

All graphics primitives must share a clipping routine. Clipping is performed
before port access, including for negative origins and objects partially
outside the display. A clipped operation that has no visible pixels is a
successful no-op unless the original GEOS service defines a different error.

## 4. Graphics backend operations

Implement the GEOS graphics surface behind a platform-neutral backend:

* pixel read/write and masked byte access;
* horizontal and vertical lines;
* rectangles, framed rectangles, inversion, and recovery;
* GEOS patterns and fill operations;
* bitmap copy with transparent and opaque masks;
* text glyph output;
* save/restore regions used by software sprites.

The backend owns `$80`-`$83` I/O and serializes access to the graphics board.
No application or mouse routine may issue graphics-port I/O directly. Critical
sections must be short and must restore the prior board address/mode state.

Use video waits for ordinary read-modify-write operations. If a bulk operation
temporarily disables waits for speed, it must restore the validated mode byte
before returning and must document that tearing is possible. The first target
should prefer correctness over the faster but potentially snowy mode described
in `ports.doc.txt`.

## 5. Software sprite emulation

### 5.1 Sprite representation

Represent each sprite as:

* physical origin `(x,y)`;
* width and height in pixels;
* one-bit image data;
* one-bit transparency mask;
* optional foreground raster operation;
* visibility and clipping state.

The source mouse pointer in `mouseptr.s` remains an 8-row, fixed-size asset.
Do not scale it merely because the framebuffer is wider.

### 5.2 Save/draw/restore compositor

Use a software overlay compositor for the mouse pointer and any short-lived
GEOS sprites:

1. Clip the sprite bounds to the physical display.
2. Save every covered destination byte plus the first/last-byte masks.
3. Draw the masked sprite using set, clear, or invert semantics.
4. Mark the covered region as sprite-owned.
5. Before moving, hiding, or replacing the sprite, restore the saved bytes.
6. Redraw any underlying regions that changed while the sprite was visible.
7. Save the new background and draw the sprite at its new position.

Only one pointer sprite is required initially. Keep a bounded list of overlay
records so memory use is predictable. If overlays overlap, restore them in
reverse draw order and redraw remaining visible overlays in forward order.
Never restore a stale background over a newer application drawing.

To prevent stale restores, maintain a background generation counter or dirty
rectangle list. Any graphics operation intersecting a visible sprite must
either:

* temporarily hide and restore the sprite before drawing; or
* update the saved background for the affected bytes after drawing.

The first implementation should use hide/draw/show around kernel graphics
operations because it is simpler and safer than partial shadow updates.

### 5.3 Mouse pointer behavior

Mouse coordinates are maintained in physical coordinates for hit testing.
When input originates from the 320x200 compatibility space, apply the same
central transform used by graphics geometry. Clamp the pointer's top-left
origin so the full pointer bitmap remains visible where possible; at an edge,
clip the bitmap rather than scaling it.

Pointer movement must be atomic from the user's perspective: hide old pointer,
update the logical/physical position, save the new background, draw the new
pointer, then dispatch the logical mouse callback. Do not dispatch a callback
while the framebuffer contains a partially restored pointer.

## 6. Startup, redraw, and recovery

Graphics initialization shall occur before the desktop's first draw:

1. Select and validate the 640x240 board mode.
2. Clear the visible framebuffer.
3. Initialize the physical/compatibility transform.
4. Initialize clipping and raster state.
5. Initialize the sprite compositor with no visible overlays.
6. Draw the desktop using physical layout coordinates or the compatibility
   mapping as appropriate.
7. Show the mouse pointer only after its background has been saved.

`RecoverRectangle`, menu recovery, dialog recovery, and application exit must
invalidate sprite background records before restoring the affected screen
region. After a full-screen redraw, hide all sprites, redraw the desktop, then
rebuild and show the overlays.

## 7. Acceptance checks

1. A set/clear/invert operation addresses the correct MSB-first pixel at all
   byte boundaries, including `x=0`, `x=7`, `x=8`, `x=639`, and clipped edges.
2. The visible framebuffer is exactly 640x240 and uses only monochrome bits.
3. Existing 320x200 geometry maps consistently to physical positions and
   hit-testing regions.
4. Fixed-size icons, glyphs, and the mouse pointer are not doubled in width or
   height.
5. Lines, rectangles, patterns, bitmaps, text, and recovery operations share
   clipping and raster semantics.
6. Moving, hiding, and showing the pointer restores the exact background,
   including byte-aligned and unaligned sprite positions.
7. An application drawing under a visible sprite is not lost after the sprite
   moves or hides.
8. A full-screen recovery leaves no stale sprite pixels.
9. Initialization selects the validated 640x240 mode and does not depend on
   ports `$8C`-`$8E`.
10. The same renderer works with both supported board profiles once their
    port-`$83` mode constants are validated.

## 8. Confidence and unresolved points

**Observed:** 640x240 visible output, 80 packed bytes per row, 128x256
addressable graphics RAM, MSB-first pixels, the `$80`-`$83` port map, and
conflicting descriptions of port `$83` bits 0–1.

**Proposed:** centralized physical/compatibility coordinate spaces, geometry
mapping without bitmap enlargement, monochrome raster policy, and
save/restore software sprites with dirty-region protection.

**Requires validation:** the final mode byte for each supported board,
video-wait behavior under the emulator, exact font placement after the
320x200-to-640x240 mapping, and performance/memory limits for sprite
save-buffers and full-screen recovery.
