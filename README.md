# Absolute Cinema

Personal IPTV player for Windows, with iPhone to follow. It is only a player: it ships with no channels and you add your own Xtream source.

## Phase 1

- Xtream sign-in. The login is kept in the device's secure storage and is never logged or uploaded.
- Live channels with categories, search, favourites and recently watched, cached on the device.
- Quality variants (4K, FHD, HD, SD) of a channel are grouped into one card.
- Player with automatic reconnect and fallback to another quality, audio and subtitle tracks, full screen and a mini window.

## Run

    flutter pub get
    flutter run -d windows

Every push to `main` is checked and built. The Windows build is under Actions, in the run's artifacts.

## Player keys

Space play/pause, F full screen, Esc back, Up/Down previous/next channel, M mute, mouse wheel volume.
