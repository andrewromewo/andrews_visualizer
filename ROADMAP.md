# Andrew’s Visualizer roadmap

## 1.1 — The Garden Update

Released. [Garden Mode](README.md#garden-mode) grows a miniature city into a garden over each song. See the [release notes](docs/releases/1.1.md).

## 1.2 — The Spotify Update

Released. The visualizer follows whichever of Music and Spotify is playing, finds genres for Spotify songs in the garden, and adds the Country Town. See the [release notes](docs/releases/1.2.md).

## 1.3 — The Desktop Update

- [ ] **Downloadable Mac app** — Sign the app with Developer ID, notarize it with Apple and offer a disk image (`.dmg`) that people can download and drag into Applications.
- [ ] **Intermittent Apple Music radio artwork** — During a 1.3 preview test, Music reported zero artworks for the current track. Grooves showed fallback colours while the title and audio still worked. Library tracks were unaffected. Radio covers had worked earlier and returned after the Tailscale exit node was disabled. The cause is unconfirmed. If it recurs, compare the same radio track with the exit node on and off, checking both Music’s displayed cover and the artwork count it reports to the visualizer.

## 1.4

- [ ] **Wallpaper export** — Save the current visualization as a high-resolution image.
- [ ] **Stereo visualization** — Use left and right channel differences to reflect where instruments sit in the stereo field.
- [ ] **Ambient mode** — Offer gentler motion with lower power consumption.

## Later

- [ ] **Automatic updates** — Let people install new releases from within the app.
- [ ] **Album-specific visual identities** — Generate consistent procedural variations so each album has a recognizable look across listening sessions.
- [ ] **Additional environments** — Add more places to discover in Garden Mode.
- [ ] **Learned garden places** — Collect examples of songs and the places that suit them, then train a small model to choose a setting that fits each song’s mood.
