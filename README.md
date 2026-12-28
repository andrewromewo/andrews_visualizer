<img src="docs/icon.png" width="128" alt="App icon: a dancer in front of a striped sun">

# Andrew's Visualizer

A full-screen visualizer for the macOS Music app. It listens to Music's own output (not the microphone, not other apps) and takes its colours from the album artwork.

![Ridges: glowing lines form a mountain range under a round sun](docs/ridges.jpg)

| Grooves | Melt |
| --- | --- |
| ![Grooves: bright notes along the rings of a spinning record](docs/grooves.jpg) | ![Melt: flowing liquid colour with fine contour lines](docs/melt.jpg) |

These use the built-in colours. With a song that has artwork, the cover fills the sun and the record label, and sets the colours.

## Scenes

1. **Grooves**: a record cut live. Each groove is one moment of the song, drifting outward from the spinning cover. Low notes are at the bottom, high notes at the top.
2. **Ridges**: the song as a mountain range, receding under an album-cover sun.
3. **Melt**: the cover turned to liquid, pushed by the bass.
4. **Aurora** casts curtains of light across a star field using the last few seconds of sound.
5. **Skyline** is San Francisco at sunset, in pixels. Notes light the Golden Gate Bridge's cables, the crown of Salesforce Tower and the windows downtown. Bass stirs the bay and kicks flash the beacons.
6. **Orbit** wraps the cover around a planet. Lower notes light the inner rings, higher notes light the outer rings, and three moons glow with the bass, mids and treble.
7. **Ink** swirls the cover colours through a wash of pigment on warm paper. Kicks leave drops along the edges and treble brightens the fine veins.
8. **Cathedral** turns the artwork into stained glass. Arches expand around a rotating rose window, and low notes send light through the panes.
9. **Constellation** traces a drifting star chart. Notes light up stars and their connections, and kicks send meteors across the sky.

![Aurora: curtains of light over a star field](docs/aurora.jpg)

![Skyline: Salesforce Tower on the left, a striped sun, and the Golden Gate Bridge on the right, reflected in the bay](docs/skyline.png)

| Orbit | Ink |
| --- | --- |
| ![A striped planet with luminous rings and three moons](docs/orbit.jpg) | ![Blue and coral ink marbled across warm paper](docs/ink.jpg) |

| Cathedral | Constellation |
| --- | --- |
| ![A twelve-petal stained glass window surrounded by pointed arches](docs/cathedral.jpg) | ![Linked stars over a blue and violet nebula](docs/constellation.jpg) |

## Run it

Needs macOS 14.4 or later and the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh --run
```

This builds `build/Andrew's Visualizer.app` and opens it. On first launch macOS may ask for two permissions:

- **System audio recording**, to follow the sound. Nothing is recorded or saved.
- **Control of Music**, for the song title, artwork and playback keys.

You can change both later in System Settings > Privacy & Security. The app is signed locally, so macOS may ask again after a rebuild.

## Keys

| Key | Action |
| --- | --- |
| `A` | Toggle Director mode |
| `R` | Toggle pointer ripples |
| `I` | Show song info |
| `1` `2` `3` `4` `5` `6` `7` `8` `9` | Grooves, Ridges, Melt, Aurora, Skyline, Orbit, Ink, Cathedral, Constellation |
| `Tab` | Next scene |
| `F` or double-click | Full screen |
| `Space` | Play or pause |
| `←` `→` | Previous or next song |

The **Help** menu lists shortcuts and lets you select the actions directly. Director and ripples start off and remember your choices.

Director compares the music with the rest of the song: calmer moments lean toward Aurora, Orbit and Ridges, bigger ones toward Skyline, Ink and Melt. Scenes that have been away for a while get priority, so they all get a turn. Each scene stays for about 16 to 45 seconds, and changes wait briefly for a beat. Press a scene number or Tab to return to manual control.

Normally, moving the pointer reveals the song title. With ripples on, move or drag across the window to leave a trail of small ripples. Use I for the title in this mode.

Run `bash Tests/check.sh` on a Mac with Metal to check Director timing, low sample rates and offscreen rendering.

## How it works

- `AudioTap.swift`: Core Audio process tap on Music
- `Analyzer.swift`: FFT, log-spaced spectrum, automatic gain, beat detection
- `Director.swift`: the scene list, and choosing scenes to suit the music
- `NowPlaying.swift`: song, artwork and playback control through AppleScript
- `Palette.swift`: picks colours from the cover
- `Renderer.swift`, `Shaders.swift`: Metal drawing; the last 8.5 seconds of spectrum are kept in a texture that every scene reads

The app icon is drawn by `Icon/make-icon.swift`; run `Icon/make-icon.sh` to rebuild it.

To save a picture of each scene and check GPU time:

```bash
open "build/Andrew's Visualizer.app" --args --snapshots /path/to/folder
```

Add `--no-artwork` to use the built-in colours instead of the album cover, as in the pictures above.

## License

[MIT](LICENSE)
