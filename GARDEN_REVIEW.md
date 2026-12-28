# Garden Mode · Review notes

For the reviewer of the `garden` branch. Delete this file before merging.

## Status

All three stages of the brief are implemented: a complete world with G and camera controls, the ten genres with seeds, palette and audio, and transitions, gusts, Help and README. Of the optional flourishes, time of day, lit windows, pollen, fireflies and petals are in. Birds and weather are not.

## Changed files

| File | Change |
| --- | --- |
| `App.swift` | G, R, I, drag and scroll in the garden, contextual menu and Help titles, `receive` for songs |
| `NowPlaying.swift` | Genre, album artist, ID, position and duration, each read on its own. Timing is sent before the unchanged-song early return. Artwork is dropped if the song changed while it was read |
| `Renderer.swift` | Owns the `Garden`, gates Director, blends the garden over the scenes. With the garden closed the old drawing path is unchanged |
| `Overlay.swift` | Growth line under the artist |
| `Garden*.swift` | New, see "How it works" in the README |
| `Tests/GardenChecks.swift`, `Tests/KeyboardChecks.swift` | New checks |

## Decisions worth checking

- Director and ripples are never switched off in the garden, only ignored, so there is nothing to restore and nothing is written to UserDefaults. Picking a scene by number or Tab still turns Director off, as it always has.
- `Track.isSameSong` separates corrections from song changes. A genre that arrives late rebuilds the world once and keeps its growth. Other corrections keep the world.
- Only one world is drawn at a time. The swap happens while the mist covers the whole picture.
- World generation and shader compilation run on a background queue. Results carry a request number and are dropped if a newer request exists.
- Music is read every 2 seconds in the garden (5 elsewhere), so a seek can take about that long to show.
- Pop and other unlisted genres use the seeded city fallback. Without timing, growth starts at 30% and approaches 85%.
- Seeds include Music's persistent ID. If Music gives a streamed song a new ID on each play, its layout would differ between plays.

## Results

Apple M3, macOS 27.3. `bash Tests/check.sh` and `./build.sh` pass.

GPU time per frame, synthetic audio, 40 to 170 frames each:

| Case | 1120×700 median / p95 | 3047×1969 median / p95 |
| --- | --- | --- |
| Fully grown | 1.6 / 3.3 ms | 3.4 / 6.4 ms |
| Changing songs | 0.6 / 2.4 ms | 3.9 / 6.4 ms |
| Leaving while two scenes crossfade | 2.8 / 5.0 ms | 6.0 / 8.3 ms |

The slowest single frame was 15.6 ms, once, in the first windowed run. 3047×1969 is the app's largest drawing size, and the garden itself is capped at 2.6 million pixels inside it. A world has 5,000 to 8,500 building triangles and about 9,000 to 12,000 plant parts, and generates in about 2 ms in a release build.

## Checked how

- **Synthetic:** growth, seeks, pauses, repeats, rapid skips, late metadata, genres, palettes, gust, audio response, keys, drag and scroll.
- **Live:** one read-only session with Music paused. Genre, ID, position, duration and artwork all arrived.
- **By eye, in stills:** growth stages, all genres, black, white and saturated covers, back views, a song change, and narrow and wide windows.

## Not checked

- Live playback, seeking and skipping in Music, and how the movement feels against real sound.
- Real full screen, and frame pacing on screen. The demo ran for 12 seconds in a window, but nobody watched it for flicker.
- Macs other than this one. Spotify is untouched.

## Previews

`build/garden-previews` (ignored by git). To make them again:

```bash
open "build/Andrew's Visualizer.app" --args --garden-snapshots /path/to/folder
```
