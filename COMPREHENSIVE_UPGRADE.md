# Comprehensive phone and TV upgrade

This branch keeps the existing single application and preserves all existing phone, cinema, community, and synchronized watch-room behavior.

## Included work in this upgrade
- TV-mode guest entry using Firebase anonymous authentication; phone sign-in remains unchanged.
- Repository HTML media discovery for HTML5 video/source tags, social video metadata, embedded stream URLs, and iframe players.
- Preserve Stremio catalog search, CloudStream repository discovery metadata, OPDS/Harbor parsing, and manga chapter reading already present on the branch.
- Validate phone and TV builds, tests, and static analysis before publishing APK artifacts.

## Compatibility constraints
- Do not modify synchronized watch-room timing, playback synchronization, or room state behavior.
- Do not create a separate application codebase.
- Do not claim CloudStream binary plugins are executable unless a compatible native runtime is actually integrated and tested.
- Do not bypass DRM, authentication, paywalls, or source access controls.
