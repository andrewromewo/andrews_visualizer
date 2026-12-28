<img src="docs/icon.png" width="128" alt="App icon: a dancer in front of a striped sun">

# Andrew's Visualizer

A full-screen visualizer for Music and Spotify on the Mac. It follows whichever one is playing, listens only to those two apps (not the microphone, not anything else) and takes its colours from the album artwork.

![Skyline: Salesforce Tower on the left, a striped sun, and the Golden Gate Bridge on the right, reflected in the bay](docs/skyline.png)

## Scenes

1. **Grooves**: a record cut live. Each groove is one moment of the song, drifting outward from the spinning cover. Low notes are at the bottom, high notes at the top.
2. **Ridges**: the song as a mountain range, receding under an album-cover sun.
3. **Melt**: the cover turned to liquid, pushed by the bass.
4. **Aurora**: curtains of light across a star field, drawn from the last few seconds of sound.
5. **Skyline**: San Francisco at sunset, in pixels. Notes light the Golden Gate Bridge's cables, the crown of Salesforce Tower and the windows downtown. Bass stirs the bay and kicks flash the beacons.
6. **Orbit**: the cover wrapped around a planet. Lower notes light the inner rings, higher notes light the outer rings, and three moons glow with the bass, mids and treble.
7. **Ink**: the cover's colours swirled through a wash of pigment on warm paper. Kicks leave drops along the edges and treble brightens the fine veins.
8. **Cathedral**: the artwork as stained glass. Arches expand around a rotating rose window, and low notes send light through the panes.
9. **Constellation**: a drifting star chart. Notes light up stars and their connections, and kicks send meteors across the sky.

| Grooves | Ridges |
| --- | --- |
| ![Grooves: bright notes along the rings of a spinning record](docs/grooves.jpg) | ![Ridges: glowing lines form a mountain range under a round sun](docs/ridges.jpg) |

| Melt | Aurora |
| --- | --- |
| ![Melt: flowing liquid colour with fine contour lines](docs/melt.jpg) | ![Aurora: curtains of light over a star field](docs/aurora.jpg) |

| Orbit | Ink |
| --- | --- |
| ![Orbit: a striped planet with luminous rings and three moons](docs/orbit.jpg) | ![Ink: blue and coral ink marbled across warm paper](docs/ink.jpg) |

| Cathedral | Constellation |
| --- | --- |
| ![Cathedral: a twelve-petal stained glass window](docs/cathedral.jpg) | ![Constellation: linked stars over a blue and violet nebula](docs/constellation.jpg) |

All of these pictures use the built-in colours. With a song that has artwork, every scene takes its colours from the cover, and several show the cover itself.

## Run it

Needs macOS 14.4 or later and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/andrewromewo/andrews_visualizer.git
cd andrews_visualizer
./build.sh --run
```

This builds `build/Andrew's Visualizer.app` and opens it. On first launch macOS may ask for two permissions:

- **System audio recording**, to follow the sound. Nothing is recorded or saved.
- **Control of Music or Spotify**, for the song title, artwork and playback keys. It asks once for each app you use.

Spotify needs its Mac app, not the web player. Spotify shares album covers as web links, so the visualizer downloads each cover from Spotify. With Music it never goes online.

You can change both later in System Settings > Privacy & Security. The app is signed locally, so macOS may ask again after a rebuild.

### Music and Spotify together

If both are playing, the visualizer stays with the one it was already showing. Pause that one to switch. The playback keys control whichever app it is following.

### If nothing moves

- Check that a song is playing in the Mac app and its volume is up.
- In System Settings > Privacy & Security > Screen & System Audio Recording, allow Andrew's Visualizer.
- If the visuals move but the title and cover are missing, allow it to control Music or Spotify under Privacy & Security > Automation.
- If you just changed a permission, quit the visualizer and open it again.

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

Run `bash Tests/check.sh` on a Mac with Metal to check Director timing, scene transitions, the newer scenes' response to sound, low sample rates and offscreen rendering. It also presses the scene, Director, ripple and playback keys in a real app window, without touching your music.

## How it works

- `AudioTap.swift`: Core Audio process tap on Music and Spotify
- `Analyzer.swift`: FFT, log-spaced spectrum, automatic gain, beat detection
- `Director.swift`: the scene list, and choosing scenes to suit the music
- `Player.swift`: the supported apps and how they differ
- `NowPlaying.swift`: song, artwork and playback control through AppleScript
- `Palette.swift`: picks colours from the cover
- `Renderer.swift`, `Shaders.swift`: Metal drawing; the last 8.5 seconds of spectrum are kept in a texture that every scene reads

The app icon is drawn by `Icon/make-icon.swift`; run `Icon/make-icon.sh` to rebuild it.

To save a picture of each scene and check GPU time:

```bash
open "build/Andrew's Visualizer.app" --args --snapshots /path/to/folder
```

Add `--no-artwork` to use the built-in colours instead of the album cover, as in the pictures above.

## What's next

See the [roadmap](ROADMAP.md) for what is planned after v1.0.

## License

[MIT](LICENSE)
