# Realistic water: rivers, streams, ponds, then the sea

Date: 2026-10-24. Approved direction: our own implementation, rivers and streams first, an FFT sea second. Nothing from third-party add-ons is copied. The algorithms (Valve's flow maps, Tessendorf FFT, the Atlas GDC talk's ocean lighting) are public.

## Goal

Water that reads as real at the game's camera distances (2-40 m on foot, up to 300 m from the overview):
- moving water that flows the way the ground falls, faster and rougher on slopes, with foam where it breaks;
- clear-but-tinted depth;
- light on the bed (caustics);
- reflections of sky and banks;
- the city river has water at all.

It must hold the frame budget on the RTX 3050 laptop (the game is CPU-bound; the GPU has ~10-15 ms of headroom at levels 0-1). It must keep working at Realism level 0 and on the Mobile renderer.

## What exists (2026-10-24)

| Water | Mesh | Shader | Problem |
|---|---|---|---|
| Valley stream, waterfall pool, village stream, canal, pond | `ImportedVillage/mesh_463` (1680 tris, x 5..117, z -237..139, y 0..33.5), `mesh_464` (canal strip x 7) | `realism_water.gdshader` (2 scrolling normal maps, refraction + absorption, SSR) | no flow direction, no foam, no caustics, the same look still or falling |
| Paddy and water jar | `Farm/Paddy/Water`, `Farm/ChumWater` | same | fine as still water |
| City river | none: 306-point polyline in `world_terrain.meta.river`, bed about -2.6 m, sea level 0 | none | a dry green bed |
| Sea | `Ocean.gd` clipmap, `ocean.gdshader` (5 Gerstner waves, shore distance field, breaker bands, swash, SSR) | | good shore, but the open water is Gerstner sine trains |

Gameplay hooks that must keep working:
- `ValleyDressing.is_water` / `water_y` (swimming, SoftLanding, SkillForces splashes);
- `Ocean.wave_height` / `surface_at` (swimming, buoyancy of the swimmer);
- `swash_phase` (wet sand);
- the sea mask;
- Transit's culvert cut rectangles (`cut_rect`).

## Part 1: rivers, streams, ponds (this plan)

### 1. Flow field bake (`game/world/WaterFlow.gd`, pure statics + one node)

The game already rasterises every valley water surface into 1 m cells (`ValleyDressing` water map, 2157 cells) with a surface height per cell. WaterFlow bakes a flow field over those cells once at start (a few ms):

- **Downstream order:** a geodesic distance over water cells from the outlet(s). The outlets are the lowest water cells on the edge of the water region, plus any cell lower than all its water neighbours (a pond's drain). Dijkstra on the 8-neighbour grid, with a cost that also counts height drop, so water runs down the stream, through the canal and into the pond.
- **Flow vector** = -gradient of that distance, normalised. Speed comes from the surface slope along the flow, `clamp(0.15 + 6 * slope, 0.15, 3.5)` m/s. A still pond drifts at about 0.1 m/s, steered by the wind (`wind_state`).
- **Bank distance:** the chamfer distance from each cell to the nearest dry cell, in metres.
- **Obstacle foam source:** cells next to boulders, rocks and colliders standing in the water. These come from a physics shape query of each cell's centre column, done once.
- **Output:** one `RGBA16F` ImageTexture (flow xy in m/s, bank distance, foam source) over the water bounds, plus its `origin`/`size`. Set as global shader parameters `water_flow_tex`, `water_flow_rect`, so any water material can sample it by world XZ.
- **Water bodies outside the valley map** (the city river) bake their own small flow textures from their polyline: flow along the tangent, speed from the river's fall, bank distance from the half-width.

### 2. River shader (`shaders/realism_river.gdshader`), replacing `realism_water` on every valley water surface

- **Flow-mapped detail.** Two phases of flowed normal maps (Valve 2010: two samples offset by half a cycle, crossfaded), at two scales plus a fine ripple layer. Their strength and roughness grow with speed, so a still pond is glassy and a rapid is broken.
- **Standing waves on rapids.** A slope-driven pattern of stationary crests (stays still while the water passes through it) where speed > 1.5 m/s.
- **Foam.** Three sources, all advected along the flow with the same two-phase trick, with a procedural foam texture (a cellular noise baked once into a tileable texture):
  1. the bank band, from screen-depth thickness and bank distance;
  2. obstacle wakes, from the foam source channel, stretched downstream;
  3. whitewater, where speed and slope are high and in a ring round the waterfall's plunge point (`plunge_points` uniform: centre, radius).
- **Body colour.** Beer-Lambert absorption per channel from the screen-depth thickness (red goes first, then green). An in-scattering colour per water type (murky village green-brown, clear mountain teal), chosen by height or region. Refraction offset scaled by thickness, so thin water barely bends the bed.
- **Caustics on the bed.** The bed's world position is reconstructed from the depth buffer. A two-layer animated caustic pattern is projected along the sun direction, scrolled with the flow, faded with depth and by night, and added to the refracted colour.
- **Reflection.** Fresnel (Schlick, F0 0.02). The existing screen-space march, with a sky/ambient fallback through the engine's specular (low roughness, `SPECULAR` 0.5) where the march misses. Sun glints come from the engine's GGX on the flowed normal.
- **Edges.** Soft alpha over the last few centimetres of thickness, so banks don't show a hard waterline. A wet-darkening band on the bank is left to the terrain shaders (not in this part).
- **Culvert cut rectangles** kept as they are.
- **Quality uniform `quality` 0..3**, set by `Realism.apply_quality`:
  - 0: no SSR, no caustics, a single normal phase;
  - 1: + caustics;
  - 2: + SSR;
  - 3: + the fine ripple layer and more SSR steps.

### 3. Waterfall plunge pool

Whitewater foam ring and stronger normals round the fall's base (from `RealismWaterfall`'s position), a thin mist sheet already exists (`ValleyClouds`). Spray particles at the impact line (pooled `GPUParticles3D`, 2 emitters).

### 4. City river (`game/world/CityRiver.gd`)

A strip mesh along `meta.river` at the river's water level, which is sea level 0 where it meets the tide and follows the bed + 1.8 m upstream (clamped so it never runs uphill). It is built per streamed cell near the camera like PowerLines: 128 m pieces. It uses the river shader with its own flow texture. `is_water` learns about it, so swimming and splashes work there. The ocean's sea mask is unchanged.

### 5. Ripples from things in the water (`game/world/WaterRipples.gd`)

Up to 16 live ring sources (position, start time, strength) go into a global shader array `water_ripples`. Sources:
- the player wading or swimming (every 0.35 s while moving, one big ring on a jump-in);
- animals and NPCs crossing water;
- arrows and stones hitting it;
- `Fx.splash`.

The river shader adds their expanding, fading rings to the normal.

### Performance budget

- **River shader:** at most +1.5 ms GPU at 1080p, level 1, looking at the plunge pool. That's 2 texture fetches per normal phase × 2 phases × 2 scales, 2 caustic fetches, 1 foam fetch, the existing SSR at levels 2+. The mesh has only 1680 tris; the cost is fragment-bound and only where water is on screen.
- **Flow bake:** under 50 ms at start, once.
- **City river:** about 6 strip pieces in view at once.
- Checked with `tools/PerfSuite.gd -- --only=village,waterfall,city`.

### Testing

- `tests/test_water_flow.gd` (pure, on small synthetic grids):
  - a sloped channel flows downhill;
  - an L-shaped channel's flow turns the corner;
  - a pond's flow is slow;
  - bank distance is 0 at the dry edge and grows inward;
  - the outlet is the lowest edge cell;
  - a branch flows into the main channel.
- `tests/test_city_river.gd`:
  - the water level never rises downstream;
  - the strip covers the polyline's width;
  - `is_water` is true mid-river.
- Shader compile check: a test builds each material and renders nothing (compile errors fail the run).
- On screen: `tools/CaptureWater.gd -- --fresh` shoots the stream at 3 spots, the canal, the pond, the plunge pool, the city river, each at 10:00 and 17:30, plus a close-up of foam and caustics → `artifacts/water/after_*.png`, compared to `before_*`.

## Part 2: the sea (a later plan, after Part 1 ships)

- **Waves.** FFT waves from a JONSWAP spectrum in 3 cascades (250 m, 40 m, 8 m), computed with a compute shader (`RenderingDevice`, Stockham FFT, 256² per cascade). The output is displacement + normal + folding (Jacobian) textures that `ocean.gdshader` samples instead of the Gerstner sum.
- **Lighting and foam:**
  - whitecap foam accumulates from the Jacobian, with a decay texture;
  - subsurface scattering on crests (Atlas talk model);
  - sky + SSR reflection, as now;
  - caustics on the shallow sand.
- **Underwater view when swimming:** depth fog, caustics, the surface seen from below.
- **Kept:**
  - the clipmap mesh and LOD morph;
  - the shore distance field, breaker bands, swash and sea mask.
- **CPU-side `wave_height`** reads back a 64² displacement tile near the player every 4 frames (async), with the Gerstner sum as the fallback until it arrives.
- **Fallback:** level 0 and the Mobile/Compatibility renderers keep today's Gerstner shader.

## Out of scope

- buoyant boats;
- rain on water;
- terrain wetness;
- a flowing-water sound map (later);
- editing the imported village water mesh's shape.
