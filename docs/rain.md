# Rain on the glass

Water on the windscreen that moves by itself, the wiper that clears it, drops on the other windows and the rings of the drops in puddles. Everything in the air (spray, smoke, streaks) is not here, see `src/fx`.

## Files

| file | what |
|---|---|
| `src/rain/rain.ts` | class `Rain`: simulation, water texture, light in the drops, bindings; `sides()` for the other windows |
| `src/rain/sim.wgsl` | drops as particles (compute) |
| `src/rain/splat.wgsl` | draws the drops into the water texture, keeps the field "when was this spot last wiped" |
| `src/rain/glass.wgsl` | `glass_shade()`: the look of the windscreen. `glass_water()`: slope, thickness, cover for other uses |
| `src/rain/drops.wgsl` | first half of that look: light that comes through the water, one ray per pixel |
| `src/rain/sides.wgsl` | drops on door, quarter and rear windows, a pattern without a simulation |
| `src/rain/behind.wgsl`, `mips.wgsl` | blurred levels of the picture behind the glass and of the water |
| `src/rain/wiper.ts` | when and how the wiper moves (off, interval, slow, fast), angle over time |
| `src/rain/wiper_view.ts`, `wiper.wgsl` | draws arm and blade: `draw()` through the glass with the blur of the shutter, `solid()` from outside |
| `src/rain/rings.wgsl` | `rain_rings()`: slope of the rings in puddles, used by the road |
| `src/rain/surface.ts`, `surface.json` | maps between the texture coordinates of the pane, its unrolled plane in millimetres, car space and the plane of the wiper |
| `public/assets/rain/` | `glass.pack` (pane and wiper), `wiper_*.avif` (its atlas), `panes.json` (outer faces of the other windows, and the outer skin of the body around the doors) |

## Every frame

1. `rain.update(encoder, input)`: wiper, up to eight steps of the simulation (at most 9 ms each, so 30 and 144 pictures per second look the same), drops into the texture, blurred levels.
2. `rain.view(view)`: camera and light in car space.
3. `rain.prepare(encoder, picture, w, h, world)`: `picture` = everything behind the glass (world, bonnet, wiper), `world` = the same size, its alpha tells where the world was drawn. Makes blurred levels, then the light in the drops.
4. `glass_shade()` in the pass that draws the pane, with `rain.bind(picture, cube)` as group 2; then `rain.sides(pass, formats)`.

After `reset()` the first `update()` with rain runs nine seconds of weather at once, so the first picture is wet already. `cube` is the surroundings of the car, level = 6 x roughness.

## Simulation

Lengths in millimetres on the unrolled pane, volumes in cubic millimetres. A drop has a place, a wetted radius, a volume and a tail. Gravity, the acceleration of the car and the wind pull at it; the contact line holds it. Threshold and speed are measured in the solver of the film (`rain_sim.c`: a free surface on a 0.22 mm grid, far too slow for a game): small drops stick much longer than the plain balance of forces says, big ones creep with 5 to 20 cm/s. Drops that touch flow together, running ones leave beads, the dirt on the glass makes them wind their way. The blade takes away what it passes, pushes a ridge, throws water over its end and leaves drops where it turns round. Tiny beads that never move are not simulated: they are a pure function of the place and of the time since it was wiped last.

The texture (2688 x 1536, 0.53 mm) holds slope, curvature and height. All four are linear in the height, so drops that touch grow a bridge and blurred levels stay correct.

## Look

The path of the ray is exact (Snell at both faces, total reflection), so every drop turns the forest upside down by itself. The curvature says how wide the beam of one pixel is; that picks the blurred level of the picture or of the cube. What lies next to the picture or behind the roof is taken from the nearest open part of the picture.

The light in the drops has a picture of its own; `glass_shade()` softens it with four samples. That was the main step to the look of the film: its lens is sharp far away, the pane is near, and small bright drops become soft discs instead of single white pixels. The sun in a drop is limited to about the brightness of the sky.

Drops on the side windows stay inside of the free openings: `SIDE_EDGES` in `sides.wgsl`, straight lines fitted to rubber and frames, on the pane in millimetres. Next to dark wood they are never much brighter than the wood. The same draw closes the gaps between door frame, pillar and roof with the outer skin of the body, dark (pane 9 of `panes.json`): the cabin is drawn without the outside of the car, and one would see the world through them.

Glints on the wiper are limited to about twice the sky, else the blur of the shutter draws each of them out to a bright line.

## Assets

    blender -b $FILM_DIR/assets/rain.blend --python pipeline/rain/glass_pack.py -- out=public/assets/rain
    python pipeline/rain/surface.py          # surface.json: polynomials for the maps, error below 0.1 mm
    node pipeline/rain/panes.mjs             # panes.json, again whenever car/exterior.pack changes (new openings: also SIDE_EDGES)

`wiper_atlas.py` bakes the material of the wiper. `ref_film.py` renders the pictures of the film that the look was compared with (with and without water, what lies behind the glass, a panorama); `test_pictures.py` turns them into the pictures of the test page.

## Test pages

* `test/rain.html?t=8&rain=.6&speed=30`: the pane alone in front of a picture of the film. `wiper=`, `sun=`, `film=` (water map of the film instead of the simulation), `pics=` (folder with other pictures), `zoom=`, `view=left` or `right` (side window).
* `test/rain_rings.html?t=3&rain=.8`: the rings; `fine=8` = 64 rays per pixel for comparison.
