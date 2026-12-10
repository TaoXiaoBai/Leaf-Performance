# Round 5: default values of existing switches (2026-12-10)

Scope: the owner asked to enable existing opt-in features by default where the impact is small. Base `736be014`, exact Paper `19ebc4a49b725b1ea813f95ac559a2ed3931ee4c`, Minecraft/API 26.2, Temurin 25.0.5.1. No feature code was changed; only one default.

A default only affects configs that do not yet contain the key. A server whose `leaf-global.yml` already says `sleeping-block-entity: false` keeps `false` (checked below).

## Decisions

| Switch (default before) | Decision | Reason |
|---|---|---|
| `performance.sleeping-block-entity` (false) | **Default true** | Not marked experimental, no threading, no stated plugin caveat. Parity and gain measured below. |
| `performance.cache-biome.*` (false) | Keep | The cache is keyed by 4x4x4 cell and has no invalidation on biome changes, so results can differ from the uncached lookup. |
| `performance.optimized-powered-rails` (false) | Keep | Replaces the propagation algorithm; update-order parity was not verified. |
| `performance.reuse-random-ticking-blockpos` (false) | Keep | Hands a reused mutable position to random-tick code and listeners that may retain it. |
| `performance.dab`, `reduce-packets.*`, `faster-random-generator` | Keep | Change mob behaviour, client-visible packets or random sequences. |
| `network.OptimizeNonFlushPacketSending` (false) | Keep | Upstream documents it as incompatible with ProtocolLib. |
| `density-function-compiler`, `optimize-random-tick`, `optimize-mob-despawn`, `optimize-entity-activation`, `optimize-mob-spawning`, `optimize-waypoint`, `optimize-no-action-time` | Keep | Marked `@Experimental` upstream. |
| `async-pathfinding`, `async-entity-tracker`, `async-playerdata-save`, `parallel-world-ticking` | Keep | Move work to other threads; tracker and world ticking are also marked `@Experimental`. |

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
