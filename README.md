<img src="docs/icon.png" width="128" alt="App icon: a dancer in front of a striped sun">

# Andrew's Visualizer

A full-screen visualizer for Music and Spotify on the Mac. It follows whichever one is playing, listens only to those two apps (not the microphone, not anything else) and takes its colours from the album artwork.

**[1.2 — The Spotify Update](docs/releases/1.2.md)** · Now follows Spotify as well as Music. Press `G` to watch a [miniature city](#garden-mode) grow into a garden as your song plays.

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

For the upcoming **1.3 Desktop Update**, see the [installer build and signing guide](docs/DISTRIBUTION.md). Run `./release.sh --preview` on Apple silicon to make a local drag-to-Applications disk image.

### Build from source

Needs macOS 14.4 or later and the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/andrewromewo/andrews_visualizer.git
cd andrews_visualizer
./build.sh --run
```

This builds `build/Andrew's Visualizer.app` and opens it. On first launch macOS may ask for two permissions:

- **System audio recording**, to follow the sound. Nothing is recorded or saved.
- **Control of Music or Spotify**, for the song's details, artwork and position, and the playback keys. It asks once for each app you use.

Spotify needs its Mac app, not the web player.

When following Music, the visualizer makes no network requests of its own. When following Spotify, it downloads album artwork using links supplied by Spotify. In Garden Mode, it can also send the artist and song title to Apple's public song search to identify the genre. That is on by default, and you can turn it off under **Scene → Look Up Spotify Genres**. Genres already found stay on your Mac. No audio is recorded, saved or uploaded.

You can change both later in System Settings > Privacy & Security. The app is signed locally, so macOS may ask again after a rebuild.

### Music and Spotify together

If both are playing, the visualizer stays with the one it was already showing, and moves only to that one's sound. Pause that one to switch. If macOS is not letting it ask an app what is playing, it may listen to both. The playback keys control whichever app it is following.

### If nothing moves

- Check that a song is playing in the Mac app and its volume is up.
- In System Settings > Privacy & Security > Screen & System Audio Recording, allow Andrew's Visualizer.
- If the visuals move but the title and cover are missing, allow it to control Music or Spotify under Privacy & Security > Automation.
- If you just changed a permission, quit the visualizer and open it again.

## Garden Mode

Press `G` to visit a miniature city that grows into a garden over the course of the song.

![Garden Mode: ivy, flowers and trees covering a brick corner building on a floating street](docs/garden.jpg)

- **Each track gets a place.** Its genre gives a shortlist, and the cover and Music's tempo tag tip the odds: dark covers toward the penthouse and neon, bright ones toward the villa, coast and courtyard, warm ones toward the lounge and café. Songs on the same album share colours and materials where a place allows, but can land in different places.
- **It comes back.** The first time you hear a track in the garden, it waits up to three seconds for the cover before choosing. A cover that comes later only changes the colours. The app then remembers the place on this Mac, for up to 2,000 tracks, so the same track returns to it. If the genre, tempo or another detail arrives late on that first visit, the garden may be rebuilt behind mist and keeps its growth.
- **The position decides the growth.** Everything is nearly bare at the start and in full leaf by the end. Some places grow wild, others stay tended or glow. Join halfway and it is half grown. Pausing freezes growth, and a seek shows within about two seconds. A song that repeats starts over through mist. If the player gives no position, the garden grows slowly by itself.
- **The sound moves it.** Plants sway once every eight beats and ease into tempo changes. The garden uses the song's BPM tag in Music when available, estimates the tempo from steady snares or kicks otherwise, and settles into a gentle breeze when there’s no clear pulse. Bass deepens the sway, treble lights the pollen, and beats shake petals loose.

Spotify does not share genres or tempo tags with other apps. While you are in the garden, the app looks up each new Spotify song's genre with Apple's public song search, sending only the artist and title, and remembers the answer on this Mac. Turn off **Look Up Spotify Genres** in the Scene menu to stop this. Without a genre, a song can land in any of the places. The sway follows the drums. A song can get a different place in each app.

There are fourteen places: [Skyline Penthouse](docs/penthouse.jpg), [Rooftop Lounge](docs/lounge.jpg), [Poolside Villa](docs/villa.jpg), Brownstones, Café Street, Stone Courtyard, Coastal Village, Reflecting Pools, Neon District, Rail Yard, Old Foundry, Farmstead, [Country Town](docs/town.jpg) and Basketball Court. The court is a rare find, with a 3% chance for any track.

Director and ripples wait while you are in the garden, and pick up where they were when you leave.

| Key | In the garden |
| --- | --- |
| `G` | Return to your scene |
| Drag | Look around |
| Scroll | Zoom |
| `I` | Show song info and how much has grown |

A scene number or `Tab` also leaves the garden. The other keys work as usual.

## Keys

| Key | Action |
| --- | --- |
| `A` | Toggle Director mode |
| `R` | Toggle pointer ripples |
| `I` | Show song info |
| `G` | Garden Mode |
| `1` `2` `3` `4` `5` `6` `7` `8` `9` | Grooves, Ridges, Melt, Aurora, Skyline, Orbit, Ink, Cathedral, Constellation |
| `Tab` | Next scene |
| `F` or double-click | Full screen |
| `Space` | Play or pause |
| `←` `→` | Previous or next song |

The **Help** menu lists shortcuts and lets you select the actions directly. Director and ripples start off and remember your choices.

Director compares the music with the rest of the song: calmer moments lean toward Aurora, Orbit and Ridges, bigger ones toward Skyline, Ink and Melt. Scenes that have been away for a while get priority, so they all get a turn. Each scene stays for about 16 to 45 seconds, and changes wait briefly for a beat. Press a scene number or Tab to return to manual control.

Normally, moving the pointer reveals the song title. With ripples on, move or drag across the window to leave a trail of small ripples. Use I for the title in this mode.

Run `bash Tests/check.sh` on a Mac with Metal to check Director timing, scene transitions, the newer scenes' response to sound, low sample rates and offscreen rendering. It also presses the scene, Director, ripple and playback keys in a real app window, without touching your music. The garden checks cover growth timing, repeatable worlds, song changes, slow and late covers, remembered places, graphics failures and rendering, using made-up songs.

## How it works

- `AudioTap.swift`: Core Audio process tap on whichever of Music and Spotify is followed
- `Analyzer.swift`: FFT, log-spaced spectrum, automatic gain, beat detection
- `Director.swift`: the scene list, and choosing scenes to suit the music
- `GenreLookup.swift`: finds the genres of Spotify songs for the garden
- `Player.swift`: the supported apps and how they differ
- `NowPlaying.swift`: song, artwork, position and playback control through AppleScript
- `Palette.swift`: picks colours from the cover
- `Renderer.swift`, `Shaders.swift`: Metal drawing; the last 8.5 seconds of spectrum are kept in a texture that every scene reads

Garden Mode has its own files:

- `GardenIdentity.swift`, `GardenSetting.swift`: turn a song into seeds, a genre, a place and a style of growth
- `GardenMemory.swift`: remembers each track's place
- `GardenKits.swift`, `GardenTerraces.swift`, `GardenTown.swift`: lay out the places
- `GardenArchitecture.swift`, `GardenMesh.swift`: the building parts and plant shapes they are made from
- `GardenGenerator.swift`: plants each place and decides when everything grows
- `GardenGrowth.swift`: the song clock, movement and camera
- `GardenRenderer.swift`, `GardenShaders.swift`: which world is shown, and drawing it
- `GardenFixture.swift`: made-up songs for pictures and the demo

The app icon is drawn by `Icon/make-icon.swift`; run `Icon/make-icon.sh` to rebuild it.

To save a picture of each scene and check GPU time:

```bash
open "build/Andrew's Visualizer.app" --args --snapshots /path/to/folder
```

Add `--no-artwork` to use the built-in colours instead of the album cover, as in the pictures above.

To look at the garden without playing anything, save pictures of made-up songs, or open one that grows in a minute (pass a genre or the exact setting name):

```bash
open "build/Andrew's Visualizer.app" --args --garden-snapshots /path/to/folder
open "build/Andrew's Visualizer.app" --args --garden-demo Jazz
open "build/Andrew's Visualizer.app" --args --garden-demo "Skyline Penthouse"
```

## What's next

See the [roadmap](ROADMAP.md) for the release schedule and upcoming features.

## License

[MIT](LICENSE)
