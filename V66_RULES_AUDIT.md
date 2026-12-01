# V66 Rules Audit — Future Youth Forum

This audit compares the repository's historical rules baselines and the current media upload implementation.

## Historical comparison

| Ref | Firestore rules | Storage rules |
|---|---:|---:|
| V27 rules audit | 87,478 bytes | 896 bytes |
| V52 reels/stories | 109,995 bytes | 896 bytes |
| V63 native-call baseline | 117,902 bytes | 896 bytes |
| V64 comprehensive additions | 117,902 bytes | 896 bytes |
| V66 comprehensive rules branch | 117,940 bytes | 896 bytes |

V64 and V66 retain the V63 broad Firestore rules structure. V66's small Firestore size increase is its V66 header/metadata update, not a new implementation of all media functionality.

## Verified Firestore coverage

The current rules include:
- `publicProfiles` with owner-scoped profile and custom-title updates.
- `posts` with author-scoped create/update/delete and nested likes/comments.
- `communityClips` with authenticated reads, owner-authored create, likes, views, comments, and owner/staff delete.
- Chat, room, watch-party, community, membership, moderation, and other feature collections.

The app's reels writer uses `communityClips`, writes `authorId`, `authorName`, `caption`, `mediaType`, a video or media URL, and a server timestamp; those fields align with the Firestore create rule.

## Critical storage architecture finding

`lib/media_upload_service.dart` uses Supabase Storage bucket `forum-media`, not Firebase Storage. The app uploads to these owner-scoped prefixes: profiles, posts, stories, public-chat, private-chat, regional-chat, voice-messages, watch-rooms, shared-files, chat-backgrounds, anime-wallpapers, and music.

Consequently, Firebase `storage.rules` does not authorize these uploads. The authoritative upload policies are in `supabase_public_chat_storage.sql` and must be executed in Supabase SQL Editor, with Firebase configured as a Third-Party Auth provider in Supabase.

## Deployment state

The GitHub Actions Firestore deployment workflow completed successfully for the V66 rules branch. That confirms Firestore rules deployment only; it does not execute Supabase SQL or confirm the live Supabase bucket policies.
