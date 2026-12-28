# Third-party notices

This project includes or packages third-party components. This file records the
components intentionally added by the V76 media-engine work; it is not a
complete software bill of materials for every transitive Flutter/Android
dependency.

## flutter_vlc_player 7.4.4

- Project: https://pub.dev/packages/flutter_vlc_player/versions/7.4.4
- License: BSD 3-Clause
- Copyright: Copyright (c) 2022, Solid Software LLC
- The package's BSD notice and disclaimer must be retained in source and
  reproduced in binary distribution documentation/materials.

BSD 3-Clause License

Copyright (c) 2022, Solid Software LLC
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.
3. Neither the name of the copyright holder nor the names of its contributors
   may be used to endorse or promote products derived from this software
   without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

## libVLC runtime

- Project: https://code.videolan.org/videolan/vlc
- License for the libVLC engine: LGPL-2.1-or-later (VideoLAN documentation
  describes libVLC as LGPL; individual VLC modules and bundled codecs may have
  separate licenses).
- Source and license information: https://www.videolan.org/legal.html and the
  VLC source repository above.

The exact Android native libraries and modules shipped in the resolved
flutter_vlc_player 7.4.4 dependency must be inventoried from the final APK
before public distribution. Do not assume every optional VLC module has the
same license as the core libVLC engine. Any required corresponding-source,
relinking, attribution, and modification notices must accompany distribution.

## Scope note

No CloudStream `.cs3` executable runtime or other third-party plugin binary is
included by this V76 change. CloudStream repository metadata is parsed as data;
the plugin binaries are not executed by this application.


## Better Player HLS playlist parser

- Upstream project: https://github.com/jhomlala/betterplayer
- Upstream revision: 6073751e0854a258bd0c9fbc96b8aeb6e5102e64
- Imported source directory: `lib/vendor/better_player_hls/`
- License: Apache License 2.0
- Local modifications: package-internal imports were rewritten to local relative imports. The parser is used by the app's universal media player to inspect HLS master playlists and enumerate quality variants.
- Modified vendored files carry an in-file notice describing the local import rewrite.

The complete upstream Apache 2.0 license text is stored at `THIRD_PARTY_LICENSES/BETTER_PLAYER_APACHE_2.0.txt`.
