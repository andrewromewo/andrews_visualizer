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
| `1` `2` `3` | Pick a scene |
| `Tab` | Next scene |
| `F` or double-click | Full screen |
| `Space` | Play or pause |
| `←` `→` | Previous or next song |

Move the mouse to see the song title.

## How it works

- `AudioTap.swift`: Core Audio process tap on Music
- `Analyzer.swift`: FFT, log-spaced spectrum, automatic gain, beat detection
- `NowPlaying.swift`: song, artwork and playback control through AppleScript
- `Palette.swift`: picks colours from the cover
- `Renderer.swift`, `Shaders.swift`: Metal drawing; the last 8.5 seconds of spectrum are kept in a texture that every scene reads

To save a picture of each scene and check GPU time:

```bash
open "build/Andrew's Visualizer.app" --args --snapshots /path/to/folder
```

Add `--no-artwork` to use the built-in colours instead of the album cover, as in the pictures above.

## License

[MIT](LICENSE)
