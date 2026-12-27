# Absolute Cinema

Personal IPTV player for Windows, with iPhone to follow. It is only a player: it ships with no channels and you add your own Xtream source.

## What it does

- Xtream sign-in. The login is kept in the device's secure storage and is never logged or uploaded.
- Home with a banner, continue watching, trending, suggestions, new additions and rows you can reorder.
- Movies and series with plot, cast, trailer, versions, seasons and similar titles. TMDB details need your own API key or Read Access Token, added in Settings.
- Live channels as cards or a programme table, with quality variants grouped and automatic reconnect.
- Search in plain words, for example "فلم رعب جديد مترجم".

Screen pictures drawn with invented titles are on the `screens` branch.

## Run

    flutter pub get
    flutter run -d windows

Every push to `main` is checked and built. The Windows build is under Actions, in the run's artifacts.

## Player keys

Space play/pause, F full screen, Esc back, M mute, mouse wheel volume. Live: Up/Down change channel. Movies: Left/Right 10 seconds, Up/Down volume, N next episode.
