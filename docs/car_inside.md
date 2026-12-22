# Inside of the car: cabin, driver, steering wheel

What the driver's eyes see for the whole game, taken from the film scene: geometry, materials and light are baked into one atlas per set. Formats: `ASSETS.md`, chapter `car/`.
Files: `public/assets/car/{cabin,driver,wheel}*`, `pano.pack`. Scripts: `pipeline/car/in_*`. Proof page: `test/car_in.html`.

## Numbers

| set | near triangles (drawn from the seat / not in sight / glass) | far | pack | atlas, light pictures |
|---|---|---|---|---|
| cabin | 272,511 (184,651 / 48,266 / 39,594) | 35,365 | 3.67 MB | 4096, 2048 |
| driver | 195,546 (170,546 / 25,000 / 0) | 19,489 | 11.26 MB (99,009 points in 23 steering shapes) | 4096, 2048 |
| wheel | 27,680 (25,717 / 1,963 / 0) | 3,649 | .40 MB | 2048, 1024 |

Hull for hiding the world: 3,850 triangles. Everything together 80 MB, largest file 11.3 MB. Texels per pixel in the film frame at 2560 x 1440, mean (share of the pixels below 1): cabin 1.19 (3.4 %), driver 1.38 (.5 %), wheel 2.55 (0).

## Pipeline

`FILM_DIR` = film project (only read), `BUILD_DIR` = intermediate files (`car_in/`). B = `blender -b --python script -- args`, P = plain Python (numpy, scipy, pillow; `in_mesh.cpp` is compiled on first use), N = node.

1. B `in_export.py` - joins all visible objects of a set in car space, with everything the materials need, and the sleeves, gloves and belts for 23 steering angles.
2. P `in_see.py`, `in_double.py`, `in_see.py` again - what can be seen from the seat and through the windows; sheets that are seen from both sides get a second layer `<name>.in`.
3. P `in_atlas.py` - charts, flattening, packing.
4. P `in_pack.py what=geo,pack,texels` - reduced meshes, packs (without scales yet), which triangle covers which texel.
5. B `in_bake.py`, then B `in_light.py` - materials, light.
6. B `in_light.py sets=driver what=prt,fill only=head drop=SEAT_L,SEAT_L.in,SEAT_L_HEAD,SEAT_L_HEAD.in tag=bare` - light of the helmet without the seat.
7. P `in_tex.py` - pictures and `scales_<set>.json`.
8. B `in_pano.py`, P `in_hull.py`, P `in_pack.py what=pack` - reflections, hull, final packs with the scales.

Order matters: `texels` needs the frames that `pack` writes, and the normal map fits only the mesh it was made for. Pictures and packs belong together: with `keep=1` `in_tex.py` keeps the scales, then new light needs no new pack.

Checks: `in_ref.py` (Cycles), `in_shot.mjs` (proof page, linear), `in_compare.py` (side by side, 200 % crops, numbers); `in_unpack.mjs` (geometry of a finished pack); `in_film.py` (light by window in the film); `in_around.py` (surroundings of the car in the film as 24 lobes); `in_stats.py`; `in_sheen.py`.

## Decisions

- **Nodes** `body, hands, paddle_l, paddle_r, shifter, handbrake, head` as agreed, and two more: `cloth` (suit, belts: follows the steering shapes) and `lead` (cable from the helmet).
- **Light maps without the bump** of the material (`meta` says so): the shader applies the bump. All hits after the first use the baked colours in grey, so one bake holds three lobes.
- **Side and rear panes let 20 % through** (`FILM_SHARE` in `in_light.py`). The film renders without caustics and loses about 80 % of the diffuse light behind these panes; measured with `in_film.py`. Reflections in the film do see through the panes: bare metal should be baked with `panes=clear`.
- **Lamps** (`*_fill`): the four soft lamps of the film with all bounces and gain 1.
- **Reduction**: meshoptimizer, every point has its own tolerance from the texels per pixel it needs; points stay points of the original, so uv, normals and poses stay exact.
  - `clean`: folds lie fractions of a millimetre under the visible cloth. Rays in 12 steering poses compare with the original; triangles that mostly show another place of the atlas are taken out.
  - `sight`: the cockpit picture draws only triangles with flag 1 or 2 (draws without `_rest`). Every triangle that a ray from the seat meets gets the flag, with its neighbours. Without this step daylight shines through gaps at the edge of the switch panel.
  - **Looking around** needs the other triangles too: the `_rest` draws, kept for looking in through the windows, close the walls, the floor and the back of the cabin. `CarLayer` (`around`) adds them as soon as the view leaves the frame of the film by more than 19° to a side or 7° down, or the lens is very wide. Nothing was baked for under the seats, there is no floor: so the picture ends 65° below the horizon of the car (`lowest` in `src/game/cameras.ts`).
- **Hull** (`occ_vb`, `occ_ib`): lies 3.5 % of the distance behind the surface, only behind opaque parts of the cabin that stand still. Over +-13 degrees of view, 5 cm of head movement and 21:9, 8 of 2.2 million rays end on it without something opaque there.
- **Black borders**: texels at the border of a chart that the bake did not reach take the light of their neighbours.
- **Noise filter** (`quiet` in `in_tex.py`): edge-keeping mean inside a chart; normal, occlusion and brightness limit it, always both sides or none, so that slopes stay straight at chart borders.
- **Helmet**: light without the seat (85 %), else the shadow of the seat's head wing turns with the head.

## State of the pictures in the first release

The light pictures were made before `quiet`, `spots` and the helmet mix came into `in_tex.py` (then: 5 x 5 mean of the lobes' shares, their own sum unfiltered). They show fine grain on smooth paint and a dark patch on the helmet beside the seat when the view turns. `in_tex.py what=prt,fill keep=1` makes better ones for the same packs.

## Known differences from the film

- Sheen is not in the pictures (belts, suede of the rim, seat, carpet): belts one stop too dark, rim .7. `bk_<set>_extra.npy` holds the sheen, `in_sheen.py` its strength by angle.
- Plate of the steering wheel 1.5 stops too dark (bare metal, see panes).
- Not in the pictures either: specular level of suit and gloves (.22-.35), roughness of the clear coats, index 1.72 of the helmet's coat.
- Small dark shards in the deep fold on the right shoulder; the film has a thin dark line there.
