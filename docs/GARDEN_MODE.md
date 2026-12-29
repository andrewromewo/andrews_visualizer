# Garden Mode · Implementation brief for Claude

> **Status:** built for [1.1 — The Garden Update](releases/1.1.md). This is the original brief, kept for reference. The README describes how the app works now. The main differences:
>
> - Thirteen places are shared across genres and chosen per track, so songs on an album can look quite different. The cover and tempo tag help choose.
> - R does nothing in the garden. The gust was removed.
> - Dark, bright and warm covers affect the place as well as the colours. A new song waits up to three seconds for its cover, and a later one only changes the colours. The place is then remembered on this Mac.
> - Late details such as the genre can rebuild the world, keeping its growth. A repeat starts over through mist.
> - The code is split into more files than suggested here.
> - Birds and weather were not built. Live playback and full screen are still untested.

Build an optional, full-screen **Garden Mode** for Andrew’s Visualizer. Press **G** to visit a miniature city that grows into a garden over the course of the current song. The genre shapes the architecture, album artwork sets the colours, and the music animates the details. A new song brings a new world.

This is an implementation handoff. Read `README.md`, `ROADMAP.md` and the relevant Swift files before coding. Work on a separate `garden` branch from current `main`. Preserve unrelated local changes. The existing v1.0 release is feature-frozen. Garden has no assigned release yet. Leave the separate Spotify PR and release tags alone. Prepare the implementation for review before merging.

## What the listener should experience

Imagine entering halfway through a jazz track. A brick corner building stands on a floating slice of pavement, with a rooftop water tower, rusty fire escapes and a bicycle leaning against a railing. Ivy has already reached the first landing. During a quiet passage, a few leaves stir. As the arrangement fills out, rooftop flowers open and pollen catches the light. By the last chorus the fire escape is nearly hidden. At the song change, the camera eases back through mist and a different neighbourhood comes into view.

Use *Cloud Gardens* as a reference for the tranquillity and scale of a miniature diorama. Create original geometry, textures, layouts and art direction. Aim for a composition that makes a good still image at the beginning, middle and end of a song.

- Use real 3D geometry, a gently rotating orthographic camera, chunky low-poly silhouettes and crisp, pixel-like surface detail.
- Give the island a visible underside with exposed foundations, pipes and roots. Leave space around it so the silhouette reads against the sky.
- Use warm directional light, soft contact shadows, atmospheric depth and restrained fog. Keep the architecture recognizable even at full growth.
- Let distinctive details tell a story. A vine following a cable or a tree growing through cracked pavement matters more than a high object count.
- Keep the UI quiet. Reuse the existing title, notices and transient status overlay.

## Interaction

Garden is a separate mode. Keep the nine numbered scenes, their order, Tab cycling and Director’s scene selection intact. Director should never enter Garden automatically.

| Input | In Garden |
| --- | --- |
| G | Return to the previous scene and restore the previous Director and ripple settings. Ignore key repeats. |
| Drag | Orbit the camera. Ease back into slow automatic rotation after inactivity. |
| Scroll | Zoom within bounds that keep the island readable. |
| R | Send a passing gust through the vegetation. Leave the normal ripple preference untouched. |
| I | Briefly show track information and garden progress, omitting the percentage if unknown. |
| Space, left and right arrows | Keep the existing playback commands and held-key behaviour. |
| F or double-click | Keep the existing full-screen behaviour. |

Suggested defaults for unspecified interactions: start in normal mode, suspend Director while in Garden, disable the Director toggle there, and let a number or Tab leave Garden and perform the usual manual scene selection. Avoid writing temporary overrides into UserDefaults. Restore the normal pointer and ripple behaviour on exit.

Add Garden to the Scene menu and make the Help menu explain the current controls, especially G, R, drag and scroll. The app builds Help from menu items at launch, so check that contextual labels actually update. Avoid handling a shortcut twice through both the view and the menu.

## Song identity and timing

Keep three things independent: **which world exists**, **how mature it is**, and **what moves right now**.

### World identity

Derive a stable album seed from normalized album and album artist when available. Derive a track seed from the album identity, artist, title and a stable track identifier when available. Use a deterministic hash and seeded generator. Swift’s randomized `hashValue` will change between launches. Keep architecture, planting and props on separate random streams so adding flowers cannot rearrange buildings.

Songs on the same album should look related. The same track should recreate its layout on replay, with fresh growth from its actual playback position. Repeating the same song may reset position without changing its identifier. Different tracks with identical display names should be distinguishable when the player provides IDs.

### Growth clock

Read elapsed seconds and duration from the player. For a valid duration use `clamp(position / duration, 0...1)`. Interpolate between observations with a monotonic clock while playing, resync on playback events and correct drift periodically. Do not run AppleScript every frame.

| Progress | Visible change |
| --- | --- |
| 0–10% | Bare streets, weathered buildings and scattered seedlings |
| 10–25% | Moss spreads through cracks and over shaded concrete |
| 25–45% | Grasses emerge and vines begin to climb walls, railings and cables |
| 45–65% | Shrubs fill gaps and small trees branch out |
| 65–85% | Flowers bloom and canopies thicken |
| 85–100% | A lush miniature ecosystem, with the main landmarks still visible |

Overlap stages and stagger individual plants. Generate attachment points, branching paths, birth times and mature forms once. Evaluate them from progress so seeking in either direction works without replaying the simulation. Vines should extend from their tips, trees should grow from their roots and foliage should stay attached.

- **Enter mid-song** and show the appropriate maturity immediately. Pause freezes growth while subtle idle motion continues. Resume without counting paused time.
- **Seek or repeat** and reconcile maturity promptly. A backward seek must not create a different city.
- **Change tracks** and transition through mist into the new world at its actual position. Handle rapid skips by discarding superseded generation and artwork results. Never flash an old frame.
- **Missing timing** should leave a usable garden. Use a bounded, slow fallback driven by active playback time, hide the percentage and reconcile when reliable timing arrives. Handle zero, negative and non-finite values.
- **No player or permissions** should preserve the existing guidance. Avoid inventing a song or repeatedly resetting the world on incomplete metadata.

### Live movement

Reuse the existing analyzer. Keep the song clock authoritative for maturity. Audio should add movement without permanently changing what a seek reveals.

| Signal | Response |
| --- | --- |
| Bass | Broad, gentle movement in branches and large leaves |
| Midrange | Smaller ripples through vines and foliage |
| Treble | Glints on pollen, airborne petals and fireflies |
| Beat | Brief blossoms or small bursts of particles near mature plants |
| Sustained energy | Stronger breeze and faster cloud movement |
| Quiet passages | Motion settles toward stillness |

Smooth and bound all responses. Keep the architecture grounded and the camera steady. A gust from R should travel across the island and decay naturally.

## Genre and colour

Use Music’s genre metadata when present. Normalize case and common aliases, and handle mixed labels predictably. The table is an art-direction library. Build reusable architectural parts and vary their arrangements, materials, props and planting.

| Genre | Place and landmarks | Vegetation |
| --- | --- | --- |
| Jazz | Brick brownstones, fire escapes, rooftop water towers | Ivy, roof gardens, warm flowers |
| Electronic | Concrete megastructures and neon signs | Luminous plants and moss |
| Rock | Abandoned factories, smokestacks, rail tracks | Wild grass and sprawling vines |
| Classical | Stone courtyards, arches and fountains | Wisteria and climbing roses |
| Hip-hop | Painted walls, basketball courts and rooftops | Pavement weeds and rooftop trees |
| Indie | Small cafés, bicycles and residential streets | Wildflowers and hanging baskets |
| Ambient | Brutalist ruins and shallow pools | Ferns, moss and floating lilies |
| Metal | Industrial ruins and rusted machinery | Dark foliage and crimson flowers |
| Reggae | Coastal streets with colourful facades | Palms and bougainvillea |
| Country | Barns, water towers and weathered pickups | Sunflowers and tall grasses |

For missing genre, choose a coherent seeded urban fallback. If using musical characteristics to select a mood, sample once and keep it stable. Avoid changing the architecture as energy fluctuates or depending on a different listening position on replay. Do not require a web service or a genre classifier.

Use the cover palette for sky gradients, painted surfaces, flower accents and lighting. Keep foliage and materials legible on black, white or low-contrast covers. Blend late artwork into the existing world without regenerating it.

## Integration guide

At handoff, the app targets macOS 14.4+, uses Swift, AppKit, SwiftUI overlays, Accelerate and Metal, and builds with Command Line Tools. Keep that workflow and zero third-party dependencies. Source paths below are relative to `Sources/AndrewsVisualizer/`.

| File | Integration point |
| --- | --- |
| `App.swift` | `VisualizerView` input, menu actions, Help, playback state, title and player callbacks. Preserve the existing Tab forwarding and repeat guard. |
| `NowPlaying.swift` | Extend the background Music reader with optional genre, track ID, position and duration. Publish timing independently of artwork and track identity. |
| `Renderer.swift` | Reuse the Metal device, command queue, frame clock, analyzer, artwork palette and presentation path. Gate Director updates during Garden. |
| `Director.swift` | Keep Garden outside `VisualScene.allCases` and scene scoring. |
| `Analyzer.swift`, `Palette.swift` | Reuse smoothed levels, spectrum, beat and cover colours. |
| `Overlay.swift` | Add transient progress alongside existing song info. |
| `Shaders.swift` | Follow the runtime Metal compilation convention. Garden can have its own shader source in a separate Swift file. |

**Important existing trap:** `NowPlaying.refresh()` currently skips unchanged tracks after artwork retries. Deliver position updates before that early return. Adding position to the equatable `Track` would turn every refresh into a track change. Treat late artwork, metadata corrections and true song changes separately. Guard optional AppleScript properties individually so a missing field cannot break playback controls or basic metadata.

Suggested new files:

- `GardenGenerator.swift` for deterministic layouts, architectural kits, prop placement and planting anchors.
- `GardenGrowth.swift` for a testable playback clock, growth curves and environmental responses.
- `GardenRenderer.swift` and `GardenShaders.swift` for indexed meshes, depth testing, instanced vegetation, lighting and wind.

Keep expensive generation off the audio callback and render loop. Hand completed, immutable world data to the renderer and reject stale results by track identity or request generation. Reuse mesh and instance buffers. Avoid per-frame plant allocation, synchronous GPU waits and display-surface resizing during fades. Keep at most the outgoing and incoming worlds for a transition, and release unused resources afterward.

Target smooth 60 fps on the development Mac. Measure GPU time at normal and Retina sizes during both mature growth and transitions. Scale internal resolution, shadow quality or distant foliage density if needed. Avoid continuous Garden rendering and player polling overhead while the mode is off.

## Implementation sequence

1. **One beautiful world.** Start with the brownstone block, water tower, street furniture, overhead wires and a planted rooftop. Implement G, camera controls, lighting and a complete growth cycle tied to playback. Provide a deterministic fixture so the scene can be inspected without a running player.
2. **Musical identity.** Add the genre library, album and track seeds, palette blending, audio responses and missing-data behaviour. Verify that different tracks look distinct and replay is consistent.
3. **Polish.** Finish song transitions, gusts, atmospheric details, performance work, Help and README. Explore dawn through afternoon to golden hour, building lights at dusk, drifting pollen, birds or weather where they improve legibility. These flourishes are optional.

Keep each stage runnable. If work spans sessions, record which features are implemented and which remain. Prioritize a convincing, complete growth cycle over adding decorative effects.

## Acceptance checks and review handoff

Run `bash Tests/check.sh` and `./build.sh`. Keep existing keyboard, scene transition, audio response and Director checks passing. Extend `Tests/KeyboardChecks.swift` and the existing test entry point in `Tests/VisualizerChecks.swift`. The shell script compiles all Swift sources except the app entry point.

- [ ] G enters and exits once per press, including a held key. Director and ripple preferences survive. R, I, drag, scroll, playback keys and full screen work as documented. All nine scenes remain accessible.
- [ ] Deterministic tests cover replay, distinct track seeds, genre aliases, absent artwork, invalid duration, pause/resume, seeks in both directions, repeat and rapid skips.
- [ ] A delayed callback for song A cannot replace song B. Repeated metadata refreshes do not reset growth. Entering halfway through a song shows a half-grown garden.
- [ ] Capture the same seed and camera at 0%, 25%, 50%, 75% and 100%, plus contrasting genres and a missing-metadata example. Keep the existing nine-scene snapshot workflow intact.
- [ ] Inspect movement and transitions at windowed and full-screen sizes. Check clipping, floating plants, flicker, stale frames and sudden changes in orientation or lighting.
- [ ] Verify normal playback with Music when available. Distinguish live checks from synthetic fixtures. Spotify integration remains a separate testing task.
- [ ] Update README and Help. Provide a short review summary with changed files, build and test results, preview paths, performance observations, assumptions and remaining issues.

Andrew will bring the implementation back to Codex for review.
