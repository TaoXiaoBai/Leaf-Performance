# Round 5: default values of existing switches (2026-12-10)

Scope: the owner asked to enable existing opt-in features by default, first where the impact is small and then, more broadly, where there is no impact in most cases. Base `736be014`, exact Paper `19ebc4a49b725b1ea813f95ac559a2ed3931ee4c`, Minecraft/API 26.2, Temurin 25.0.5.1. No feature code was changed; three defaults.

A default only affects configs that do not yet contain the key. A server whose `leaf-global.yml` already holds a value keeps it (checked below for `sleeping-block-entity`).

Two of the three are marked `@Experimental` upstream, and the annotation was left in place. A new install therefore logs at startup: `You have following experimental module(s) enabled: [DensityFunctionCompiler.enabled, OptimizeRandomTick.enabled], please proceed with caution!`

## Decisions

| Switch (default before) | Decision | Reason |
|---|---|---|
| `performance.sleeping-block-entity` (false) | **Default true** | Not marked experimental, no threading, no stated plugin caveat. Parity and gain measured below. |
| `performance.density-function-compiler.enabled` (false, `@Experimental`) | **Default true** | Generated terrain matched the uncompiled path in the comparison below. |
| `performance.optimize-random-tick` (false, `@Experimental`) | **Default true** | Same mean crop growth in the comparison below; the per-tick sampling scheme is different by design. |
| `performance.cache-biome.*` (false) | Keep | The cache is keyed by 4x4x4 cell and has no invalidation on biome changes, so results can differ from the uncached lookup. |
| `performance.optimized-powered-rails` (false) | Keep | Replaces the propagation algorithm; update-order parity was not verified. |
| `performance.reuse-random-ticking-blockpos` (false) | Keep | Hands a reused mutable position to random-tick code and listeners that may retain it. |
| `performance.dab` | Keep | Throttles AI of mobs away from players by design. |
| `performance.faster-random-generator` | Keep | Replaces the generator behind every seeded random source, and moves slime chunks unless the legacy option is also set. |
| `network.OptimizeNonFlushPacketSending` (false) | Keep | Upstream documents it as incompatible with ProtocolLib. |
| `optimize-mob-despawn`, `optimize-entity-activation`, `optimize-mob-spawning`, `optimize-waypoint`, `reduce-packets.*`, `async-entity-tracker`, `async-playerdata-save` | Keep | Their effect depends on connected players; nothing here could exercise them. Most are also `@Experimental`. |
| `optimize-no-action-time.disable-light-check` | Keep | Removes a check, so behaviour changes. |
| `async-pathfinding` (false) | Keep | See the finding below. |
| `parallel-world-ticking` | Keep | Plugins receive events from several threads. |

## Evidence for `sleeping-block-entity`

Test world (flat, frozen with `tick freeze`, advanced only by `tick sprint` so tick counts are exact): 60 full chest -> hopper -> hopper -> chest lines; 60 empty lines refilled later with `item replace block`; 60 empty hoppers that later receive an item entity; 30 furnace lines with input and output hoppers; 30 empty smoker lines fed later with `data merge block`; plus 3000 idle hoppers and 600 idle furnaces. 3000 ticks, then the wake-up commands, then 3000 ticks, then 450 `execute if items block` queries from the console.

| Build / config | Resolved value | Query output | ms per tick, first / second 3000 ticks |
|---|---|---|---:|
| before, value false | false | reference | 2.03 / 2.10 |
| before, value true | true | identical to reference | 0.72 / 1.09 |
| this change, existing config with false | false | identical to reference | 1.97 / 2.02 |
| this change, no config file | true | identical to reference | 0.62 / 0.97 |

On the entity load with 510 always-active four-hopper rings, one run each: 25.57 ms per tick with false, 26.03 with true, no errors; a single unpaired pair on a shared 2-vCPU VM does not separate these.

Validation of the committed tree: `applyAllPatches` PASS, then `leaf-server:compileJava leaf-server:createPaperclipJar` PASS; Paperclip SHA-256 `da57d8377940561885f28c59ec7357f905f8e3eddb450fc0b8e712fdab44e19e`; zero-plugin start, sprint, console `stop` and process exit in every run above. The only `ERROR` line in the container test world is its own missing flat-world layer setting, present with both values.

Limits: vanilla code paths only. No plugin was loaded, so inventory changes made through the Bukkit API, comparators, minecart hoppers, brewing stands, campfires and sculk blocks were not exercised; plugin compatibility is UNVERIFIED. Timings are one run per row.

## Evidence for `density-function-compiler`

Seed 8675309, default world type, frozen with `tick freeze`; force-loaded 12x12 chunks in the overworld and 8x8 in the nether and the end, then saved. Every chunk at status `full` was decoded and compared block by block: 544 chunks per run (256 overworld, 144 nether, 144 end).

| Pair | Overworld | Nether | End |
|---|---|---|---|
| off vs off, default workers | identical | 8 chunks / 564 blocks differ | identical |
| on vs on, default workers | identical | identical | identical |
| off vs on, default workers | 28 chunks / 4132 blocks differ | same 8 chunks as the off pair | identical |
| off vs on, one chunk worker | 10 chunks / 1310 blocks differ | identical | identical |
| off (default workers) vs off (one worker) | 38 chunks differ | not compared | not compared |
| fresh config with this change vs explicit true | identical | identical | identical |

Every difference is a decoration block: tree logs and leaves, leaf litter, flowers, stone-variant and ore blobs, dripstone clusters, a geode shell, nether fungi. No stone/air or stone/fluid difference occurred. The uncompiled path alone produced two different overworld results and two different nether results depending on run and worker count, and in each differing cluster the compiled result equals one of those uncompiled results. Of the 196 chunks per run that had stopped before the feature stage, all 196 matched in the one-worker pair, and 194 in each default-worker pair, the other two bordering the differing cluster. This supports identical terrain shaping, with decoration varying the way it already does between uncompiled runs; it is not a proof for every seed or for datapack worldgen.

Cost: whole-process CPU for start-up plus this generation, two runs each on swapped cores: 74.2 s and 71.8 s uncompiled, 70.5 s and 70.2 s compiled. Compilation logged 0.44 s at start-up.

The `ERROR` lines in these runs are chunk-wait thread dumps caused by the test force-loading on one core; they appear with both values.

## Evidence for `optimize-random-tick`

Flat world, frozen; 96x96 hydrated farmland with wheat at age 0; `tick sprint 6000` at the default random tick speed; plants counted per age.

| Value | Run | Age 0 to 5+ | Growth stages total |
|---|---|---|---:|
| false | 1 | 4063 2818 1034 205 37 3 | 5664 |
| false | 2 | 4051 2822 1029 203 52 3 | 5712 |
| true | 1 | 4021 2848 1017 231 35 8 | 5755 |
| true | 2 | 4065 2844 965 242 38 6 | 5683 |

Means 5688 and 5719, inside the spread of either value. Tick cost on the generated three-dimension world above with no entities, 3000 measured ticks after 3000 warm-up, two runs each: 0.75 and 0.59 ms per tick with false, 0.54 and 0.51 with true.

Not covered: other crops and block types, snow and ice, non-default random tick speeds. The implementation picks ticks by weighted systematic sampling, so tick-to-tick variation is not the same as vanilla even where the mean is.

## Finding: `async-pathfinding` and the plugin path API

**Attribution: Leaf-introduced** — `PaperPathfinder.PaperPathResult.getPoints()` reads `path.nodes` directly, while `AsyncPath` only fills `nodes` when the path has been processed and its accessor overrides are what force processing.

With `async-pathfinding` enabled, a plugin calling `mob.getPathfinder().findPath(...).getPoints()` right away can receive an empty list, because the direct field read does not trigger processing. With the switch off (still the default) paths are computed synchronously and the list is complete. Found by reading the code; not reproduced with a plugin. Not fixed in this change.

## Validation of the final tree

`leaf-server:compileJava leaf-server:createPaperclipJar` PASS; Paperclip SHA-256 `3ab51ef0f8cb26d825c0066edbfe30d56dcf3d06cf7abafa512df5784f98a40c`. With no config file all three keys resolve to true; the entity load from Round 4 then ran 1500 + 3000 sprint ticks with 2500 entities and no errors, and the generation test matched the explicit-true run in all 544 chunks.
