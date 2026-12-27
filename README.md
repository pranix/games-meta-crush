# games-meta-crush

Deterministic game-logic helpers for Crush programs: seeded RNG,
spawn patterns, fixed-point math, value-noise fbm heightfields,
and CD-LOD tile selection. Pure integer arithmetic, zero
capabilities, bit-identical on crush 0.13.0 and 0.15.5.

This is Brick 1 of the native-path plan (2026-12-26): *Crush
decides, host paints.* MuseRunner, LaneRunner and terrain.crush
each prototyped a piece of this inline; games-meta generalizes
those proven pieces into one library a host (Android, web,
terminal) can embed or a game capsule can depend on.

Status: **v0.1.0, local-only prototype.** Not published, no
registry entry; publishing is a separate gate.

## Examples

```crush
import games_meta { gm_rng_kinds, gm_spawn_pattern, gm_height,
                     gm_lod_tile_count }

fn main() {
    print(gm_rng_kinds(20261224, 8, 3))
    print(gm_spawn_pattern(20261224, 4, 3, 2))
    print(gm_height(128, 128, 0))
    print(gm_lod_tile_count(1024, 6))
    return
}
```

```text
[2, 1, 2, 1, 1, 1, 2, 0]
[1, 0, 2, 1, 1, 0, 0, 1]
7021
76
```

Demo CLI (seed optional, default 20261224):

```sh
crush-run run -L src src/cli.crush
crush-run run -L src src/cli.crush -- 42
crush-run run -L src src/cli.crush -- 0   # terrain.crush heights
```

Prints a kinds sequence, a spawn pattern, an ASCII heightmap,
sample heights and LOD numbers. It finishes inside the default
1M instruction quota on both 0.13.0 and 0.15.5; pass
`--max-steps 50000000` if you enlarge the map in your own copy.

## API

RNG (state is a plain int you thread yourself; no hidden globals):

- `gm_rng_next(state)` — one LCG step,
  `(state * 1103515245 + 12345) % 2147483648`, state normalized
  into `[0, 2147483648)` first so any int seed works.
- `gm_rng_range(state, n)` — `[new_state, value]`, value in
  `[0, n)`, or `-1` when `n <= 0`. Draws use `state / 1024`:
  LCG low bits are weak (parity strictly alternates), so a bare
  `state % 2` would be constant on every second draw.
- `gm_rng_kinds(seed, count, kinds)` — `count` values in
  `[0, kinds)`, one step each, `kind = state % kinds`. This is
  MuseRunner's spawn generator exactly (see mapping below).
- `gm_spawn_pattern(seed, count, lanes, kinds)` — flat int list
  `[lane0, kind0, lane1, kind1, ...]` (stride 2, LaneRunner
  state-list style). Two draws per spawn via `gm_rng_range`, so
  power-of-two lane/kind counts do not degenerate.

Fixed point (milli-units, `1000 == 1.0`):

- `gm_clamp(v, lo, hi)`, `gm_mod_pos(a, m)` (result in `[0, m)`).
- `gm_fp_from_int(n)`, `gm_fp_to_int(v)` (truncates),
  `gm_fp_mul(a, b)`, `gm_fp_div(a, b)` (0 when `b == 0`),
  `gm_fp_lerp(a, b, t)` (`t` milli, clamped),
  `gm_smoothstep_milli(t)`.

Noise / heightfield (values in `[0, 10000]`, negative
coordinates and seeds supported):

- `gm_hash2(x, y, seed)` — lattice hash. Seed 0 is terrain.crush
  exactly.
- `gm_noise2(x, y, scale, seed)` — smooth value noise, lattice
  spacing `scale` world units; 0 when `scale <= 0`.
- `gm_fbm(x, y, seed, octaves)` — fbm over `octaves` layers
  (clamped to 1..8), scale quartering from 64 (64, 16, 4, 1...),
  weight quartering with it; 0 when `octaves <= 0`.
- `gm_height(x, y, seed)` — the terrain.crush preset: scales
  64/16/4, weights 8/2/1. Seed 0 reproduces the proof:
  `gm_height(0, 0, 0) == 5720`, `(128, 128) == 7021`,
  `(512, 256) == 7574`.

CD-LOD:

- `gm_lod_tile_count(world, levels)` — clipmap-style selection:
  2x2 finest core plus a 12-tile ring per coarser level, finest
  tile `world / 2^levels`, rings doubling until they cover the
  world. `gm_lod_tile_count(1024, 6) == 76` (terrain.crush).
  More levels = finer core, so the count grows until the rings
  cover the world; 0 on invalid parameters.
- `gm_lod_tile_size(world, levels, level)` — tile size at a
  level (0 = finest), level clamped.
- `gm_lod_level_for_distance(dist, base_range, levels)` — level
  0 inside `base_range`, doubling range per level, clamped to
  `levels - 1`; `-1` on invalid parameters.

Invalid parameters return documented sentinels (empty list, 0,
-1) instead of throwing, so a host game loop never dies inside
the library.

## How the proven pieces map onto it

- **MuseRunner** embeds a Crush snippet computing 64 obstacle
  kinds from seed 20261224 with this exact LCG and `state % 3`.
  That is `gm_rng_kinds(20261224, 64, 3)`; the first 16 values
  are pinned as a golden test.
- **LaneRunner** keeps all state in one flat int list (frame,
  score, lane, ... obstacle slots of lane/kind/z) and advances
  the same LCG in its seed slot. `gm_spawn_pattern` returns the
  same flat-int shape, and `gm_rng_next` is its seed step;
  LaneRunner's `(seed / 7) % 2` kind draw is the same low-bit
  workaround `gm_rng_range` generalizes as `state / 1024`.
- **terrain.crush** is `gm_height(x, y, 0)` plus
  `gm_lod_tile_count(1024, 6) == 76`, now with a seed parameter
  and negative-coordinate support the proof did not have.

## Capabilities

None. The library needs zero grants; the demo CLI uses only
ambient `sys.args`. `run-tests.sh` audits both files with
`crush-run caps` on both toolchains and fails if either lists a
grant. (If a registry entry is ever made, it must also list the
ambient io/sys caps, per registry convention; `capsule.toml`
required grants stay empty.)

## Tests

```sh
bash run-tests.sh
```

Runs on both toolchains (0.13.0 and 0.15.5; set `CRUSH_BIN` for
one): capability audit, 65 golden/determinism checks (goldens
computed independently in Python, not captured from the
implementation), CLI demo fixtures for the default seed and
seed 42, seed-0 terrain height reproduction, error cases,
`crush-pkg check`, and a byte-identity diff of demo output
across versions.

## Honest limits

- The LCG is a game spawn generator, not a quality RNG: period
  2^31, weak low bits (worked around, not fixed). Do not use it
  for shuffling anything that matters or for security.
- Value noise only: no gradient/Perlin noise, no ridged or
  domain-warped variants, no normal/slope helpers yet.
- CD-LOD here is tile *count/size/level* selection only. It
  does not emit tile coordinates, morph factors, or skirt
  geometry; a host still owns mesh generation.
- Heights are unnormalized `[0, 10000]` ints; mapping to world
  units, sea level, and biome bands is the game's call.
- No state struct: RNG state threading and spawn stride are
  conventions the caller must honor (deliberate, matching
  LaneRunner's flat-int host marshaling).
- Local-only prototype: not in the capsules registry, no
  published tag, API may still move before a publish gate.

License: MIT OR Apache-2.0.
