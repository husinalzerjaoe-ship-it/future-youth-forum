# V74 — Total UI & Experience Upgrade

## Included in this branch
- Unified RTL experience launcher with search, categories, favourites, recent destinations and quick actions.
- Existing direct-message inbox is connected through a builder supplied by the app; regional chat is not mislabeled as private messaging.
- Existing LiveKit calling page is exposed as a direct destination; existing call transport is reused rather than duplicated.
- Cloud-synced shared notes, scheduled time-capsule messages and a real-time collaborative drawing board under the fixed shared space ID `alfredo-fatima`.
- Firestore rules restrict shared-space reads to signed-in, non-banned members, validate note/capsule/stroke fields and allow only each author to delete their own item.
- Existing cinema, synchronized watch rooms, music, games, studio, community, events and diagnostics modules remain linked.
- Local preferences include accent colour, compact cards, reduced-motion preference, data-saver preference, do-not-disturb preference, quick-panel visibility, favourites and recent destinations.

## Important behaviour notes
- Shared notes and capsules are cloud-backed and require Firebase sign-in plus the V74 Firestore rules to be deployed.
- Time-capsule lock state is a user-interface feature, not a cryptographic secrecy boundary; authenticated app members can read the collection through Firestore rules.
- Data-saver and do-not-disturb are saved preferences only; they do not yet govern all media downloads or Android notifications.
- Live location and screen sharing are not represented as complete in this release. They require additional platform permissions, privacy controls, platform integration and testing. A shared media gallery/upload flow is also pending separate Storage/Supabase policy validation.
- Existing synchronized watch-party and media modules are preserved and are not rewritten by this feature.
- Android app version: 4.98.0+118.
