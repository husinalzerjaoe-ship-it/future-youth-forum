# V74 — Total UI & Experience Upgrade

This release adds a unified experience center without replacing existing feature modules.

## Included
- Unified RTL launcher for chat, direct messages, cinema, synchronized watch rooms, music, games, studio, community, events, and app diagnostics.
- Local favorites and recent-section history.
- Search and category filters across the launcher.
- Draggable quick-command sheet and optional floating shortcut.
- Local personalization: accent color, compact cards, reduced-motion preference, data-saver preference, and do-not-disturb preference.
- Existing feature pages are opened directly; no duplicate chat, cinema, or game implementation is introduced.

## Compatibility and safety
- Existing synchronized watch-party and media modules are preserved.
- Preferences are local to this device. Data saver and do-not-disturb are exposed as saved preferences only; they do not claim to control every media request or Android system notification.
- No new Firestore collections or rules are required by this launcher.
- Android build version: 4.96.0+116.
