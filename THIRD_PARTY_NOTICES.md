# Third-party source notices

## Better Player HLS playlist parser

- Upstream project: https://github.com/jhomlala/betterplayer
- Upstream revision: 6073751e0854a258bd0c9fbc96b8aeb6e5102e64
- Imported source directory: `lib/vendor/better_player_hls/`
- License: Apache License 2.0
- Local modifications: package-internal imports were rewritten to local relative imports. The parser is used by the app's universal media player to inspect HLS master playlists and enumerate quality variants.

The complete upstream Apache 2.0 license text is stored at `THIRD_PARTY_LICENSES/BETTER_PLAYER_APACHE_2.0.txt`.
