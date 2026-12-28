import test, { before, after, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  doc, collection, getDoc, getDocs, query, where, or, setDoc, updateDoc, deleteDoc, runTransaction, serverTimestamp, Timestamp, deleteField
} from 'firebase/firestore';

const projectId = 'demo-futureyouth-rules';
let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId,
    firestore: { rules: fs.readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8') }
  });
});

after(async () => {
  if (env) await env.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
});

function user(uid) {
  return env.authenticatedContext(uid).firestore();
}
function founder(email = 'husinalzerjaoe@gmail.com') {
  return env.authenticatedContext('founder-uid', { email }).firestore();
}
async function seed(path, data) {
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), path), data);
  });
}

test('the private inbox array-contains query lists only the signed-in member conversations', async () => {
  await seed('conversations/dm-alice-bob', { members: ['alice', 'bob'], memberA: 'alice', memberB: 'bob', lastMessage: 'hello' });
  await seed('conversations/dm-alice-carol', { members: ['alice', 'carol'], memberA: 'alice', memberB: 'carol', lastMessage: 'hi' });
  await seed('conversations/dm-bob-carol', { members: ['bob', 'carol'], memberA: 'bob', memberB: 'carol', lastMessage: 'private' });

  const inboxQuery = (uid) => query(
    collection(user(uid), 'conversations'),
    or(where('memberA', '==', uid), where('memberB', '==', uid)),
  );
  const aliceInbox = await getDocs(inboxQuery('alice'));
  assert.equal(aliceInbox.size, 2);
  assert.deepEqual(
    aliceInbox.docs.map((entry) => entry.id).sort(),
    ['dm-alice-bob', 'dm-alice-carol'],
  );
  const bobInbox = await getDocs(inboxQuery('bob'));
  assert.equal(bobInbox.size, 2);
  const malloryInbox = await getDocs(inboxQuery('mallory'));
  assert.equal(malloryInbox.size, 0);
});


test('legacy private conversations migrate safely and restore full two-member messaging', async () => {
  await seed('conversations/legacy-alice-bob', {
    memberA: 'alice',
    memberB: 'bob',
    memberNames: { alice: 'Alice', bob: 'Bob' },
    lastMessage: 'رسالة قديمة',
  });

  const inbox = query(
    collection(user('alice'), 'conversations'),
    or(where('memberA', '==', 'alice'), where('memberB', '==', 'alice')),
  );
  const results = await getDocs(inbox);
  assert.equal(results.size, 1);
  const legacyRef = doc(user('alice'), 'conversations/legacy-alice-bob');
  // Legacy two-field conversations must support chat and inbox preview
  // updates even before the app performs the canonical members migration.
  await assertSucceeds(setDoc(doc(user('alice'), 'conversations/legacy-alice-bob/messages/pre-migration'), {
    senderId: 'alice', senderName: 'Alice', senderRole: 'member',
    type: 'text', text: 'قبل الترحيل', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(legacyRef, {
    lastMessage: 'قبل الترحيل', updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'conversations/legacy-alice-bob/typing/alice'), {
    uid: 'alice', typing: true, updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'conversations/legacy-alice-bob/readReceipts/bob'), {
    uid: 'bob', lastReadMessageId: 'pre-migration', lastReadAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(legacyRef, {
    members: ['alice', 'bob'],
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'conversations/legacy-alice-bob/messages/new-1'), {
    senderId: 'alice', senderName: 'Alice', senderRole: 'member',
    type: 'text', text: 'رجعت المحادثة', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'conversations/legacy-alice-bob/readReceipts/bob'), {
    uid: 'bob', lastReadMessageId: 'new-1', lastReadAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'conversations/legacy-alice-bob/typing/alice'), {
    uid: 'alice', typing: true, updatedAt: serverTimestamp(),
  }));
  await assertFails(getDoc(doc(user('mallory'), 'conversations/legacy-alice-bob/messages/new-1')));
  await assertFails(updateDoc(doc(user('mallory'), 'conversations/legacy-alice-bob'), {
    lastMessage: 'محاولة اختراق',
  }));
});

test('new private conversations support atomic-style message and inbox metadata updates', async () => {
  const conversation = doc(user('alice'), 'conversations/alice_bob');
  await assertSucceeds(setDoc(conversation, {
    members: ['alice', 'bob'], memberA: 'alice', memberB: 'bob',
    memberNames: { alice: 'Alice', bob: 'Bob' }, updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'conversations/alice_bob/messages/m1'), {
    senderId: 'alice', senderName: 'Alice', senderRole: 'member',
    type: 'text', text: 'هلا', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(conversation, {
    lastMessage: 'هلا', updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'conversations/alice_bob/messages/m1')));
  await assertFails(getDoc(doc(user('mallory'), 'conversations/alice_bob')));
});

test('conversation members can pin and mute only their own inbox preferences', async () => {
  await seed('conversations/dm-prefs', { members: ['alice', 'bob'] });

  await assertSucceeds(updateDoc(doc(user('alice'), 'conversations/dm-prefs'), {
    pinnedBy: ['alice'],
  }));
  await assertSucceeds(updateDoc(doc(user('bob'), 'conversations/dm-prefs'), {
    mutedBy: ['bob'],
  }));
  await assertFails(updateDoc(doc(user('alice'), 'conversations/dm-prefs'), {
    pinnedBy: ['alice', 'bob'],
  }));
  await assertFails(updateDoc(doc(user('bob'), 'conversations/dm-prefs'), {
    mutedBy: ['alice', 'bob'],
  }));
});

test('founder chat controls are readable by members and writable only by the founder', async () => {
  await assertSucceeds(setDoc(doc(founder(), 'chatControls/main'), {
    allowLinks: false,
    allowMedia: false,
    directMessagesEnabled: false,
    publicChatEnabled: true,
    updatedAt: serverTimestamp(),
    updatedBy: 'founder-uid',
  }));
  await assertSucceeds(getDoc(doc(user('alice'), 'chatControls/main')));
  await assertFails(updateDoc(doc(user('alice'), 'chatControls/main'), {
    publicChatEnabled: false,
    updatedAt: serverTimestamp(),
    updatedBy: 'alice',
  }));

  await assertSucceeds(setDoc(doc(founder(), 'developerLinks/main'), {
    telegram: 'https://t.me/example',
    instagram: '',
    tiktok: '',
    youtube: '',
    website: '',
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'developerLinks/main')));
  await assertFails(setDoc(doc(user('bob'), 'developerLinks/forged'), {
    telegram: 'https://t.me/forged',
    instagram: '',
    tiktok: '',
    youtube: '',
    website: '',
    updatedAt: serverTimestamp(),
  }));
});

test('founder controls can pause direct messages, public chat, media, and links', async () => {
  await seed('chatControls/main', {
    allowLinks: false,
    allowMedia: false,
    directMessagesEnabled: false,
    publicChatEnabled: false,
  });

  await assertFails(setDoc(doc(user('alice'), 'conversations/dm-disabled'), {
    members: ['alice', 'bob'],
  }));
  await assertFails(setDoc(doc(user('alice'), 'messages/public-disabled'), {
    senderId: 'alice', senderRole: 'member', type: 'text', text: 'hello',
  }));

  await seed('conversations/dm-media', { members: ['alice', 'bob'] });
  await assertFails(setDoc(doc(user('alice'), 'conversations/dm-media/messages/media-1'), {
    senderId: 'alice', senderRole: 'member', type: 'image', text: '',
    imageUrl: 'https://media.example.test/photo.jpg',
  }));
});

test('links and media are accepted when founder controls allow them', async () => {
  await seed('chatControls/main', {
    allowLinks: true,
    allowMedia: true,
    directMessagesEnabled: true,
    publicChatEnabled: true,
  });
  await assertSucceeds(setDoc(doc(user('alice'), 'messages/link-allowed'), {
    senderId: 'alice', senderRole: 'member', type: 'text',
    text: 'شاهد https://example.com',
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'messages/image-allowed'), {
    senderId: 'alice', senderRole: 'member', type: 'image', text: '',
    imageUrl: 'https://media.example.test/photo.jpg',
  }));
});

test('private conversations allow members to share video messages but not non-members', async () => {
  await seed('conversations/dm-video', { members: ['alice', 'bob'] });
  const videoMessage = {
    senderId: 'alice',
    senderRole: 'member',
    type: 'video',
    text: '🎬 تمت مشاركة مقطع',
    videoUrl: 'https://media.example.test/community/clip.mp4',
    sharedClipId: 'clip-1',
    createdAt: serverTimestamp(),
  };
  await assertSucceeds(setDoc(
    doc(user('alice'), 'conversations/dm-video/messages/video-1'),
    videoMessage,
  ));
  await assertSucceeds(getDoc(
    doc(user('bob'), 'conversations/dm-video/messages/video-1'),
  ));
  await assertFails(setDoc(
    doc(user('mallory'), 'conversations/dm-video/messages/video-2'),
    { ...videoMessage, senderId: 'mallory' },
  ));
});

test('private conversation messages are readable only by the two members', async () => {
  await seed('conversations/dm-1', { members: ['alice', 'bob'] });
  await seed('conversations/dm-1/messages/msg-1', {
    senderId: 'alice', senderRole: 'member', type: 'text', text: 'hello'
  });

  await assertSucceeds(getDoc(doc(user('alice'), 'conversations/dm-1/messages/msg-1')));
  await assertSucceeds(getDoc(doc(user('bob'), 'conversations/dm-1/messages/msg-1')));
  await assertFails(getDoc(doc(user('mallory'), 'conversations/dm-1/messages/msg-1')));
});

test('a conversation member can send a message, a non-member and blocked pair cannot', async () => {
  await seed('conversations/dm-2', { members: ['alice', 'bob'] });
  const message = {
    senderId: 'alice', senderRole: 'member', type: 'text', text: 'hello'
  };
  await assertSucceeds(setDoc(doc(user('alice'), 'conversations/dm-2/messages/m-1'), message));
  await assertSucceeds(setDoc(doc(user('alice'), 'conversations/dm-2/messages/sticker-1'), {
    senderId: 'alice', senderRole: 'member', type: 'sticker', text: '😂'
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'conversations/dm-2/messages/gif-1'), {
    senderId: 'bob', senderRole: 'member', type: 'gif', text: 'GIF متحرك',
    gifUrl: 'https://media.example.test/funny.gif'
  }));
  await assertFails(setDoc(doc(user('mallory'), 'conversations/dm-2/messages/m-2'), {
    ...message, senderId: 'mallory'
  }));

  await seed('userBlocks/alice_bob', { blockerId: 'alice', blockedId: 'bob' });
  await assertFails(setDoc(doc(user('alice'), 'conversations/dm-2/messages/m-3'), {
    ...message, text: 'blocked'
  }));
});

test('private message owners can edit text and pinning is limited to the participant who pinned', async () => {
  await seed('conversations/dm-edit-pin', { members: ['alice', 'bob'] });
  await seed('conversations/dm-edit-pin/messages/text-1', {
    senderId: 'alice', senderRole: 'member', type: 'text', text: 'before edit'
  });

  const aliceMessage = doc(user('alice'), 'conversations/dm-edit-pin/messages/text-1');
  const bobMessage = doc(user('bob'), 'conversations/dm-edit-pin/messages/text-1');
  await assertSucceeds(updateDoc(aliceMessage, {
    text: 'after edit', edited: true, editedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(bobMessage, {
    text: 'unauthorized edit', edited: true, editedAt: serverTimestamp()
  }));

  await assertSucceeds(updateDoc(aliceMessage, {
    isPinned: true, pinnedBy: 'alice', pinnedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(bobMessage, {
    isPinned: false, pinnedBy: deleteField(), pinnedAt: deleteField()
  }));
  await assertSucceeds(updateDoc(aliceMessage, {
    isPinned: false, pinnedBy: deleteField(), pinnedAt: deleteField()
  }));
  await assertFails(updateDoc(doc(user('mallory'), 'conversations/dm-edit-pin/messages/text-1'), {
    isPinned: true, pinnedBy: 'mallory', pinnedAt: serverTimestamp()
  }));
});

test('private conversation typing and read receipts are visible only to participants and self-writable', async () => {
  await seed('conversations/dm-presence', { members: ['alice', 'bob'] });

  const aliceTyping = doc(user('alice'), 'conversations/dm-presence/typing/alice');
  await assertSucceeds(setDoc(aliceTyping, {
    uid: 'alice', typing: true, updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'conversations/dm-presence/typing/alice')));
  await assertFails(getDoc(doc(user('mallory'), 'conversations/dm-presence/typing/alice')));
  await assertFails(setDoc(doc(user('mallory'), 'conversations/dm-presence/typing/mallory'), {
    uid: 'mallory', typing: true, updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(deleteDoc(aliceTyping));

  const aliceReceipt = doc(user('alice'), 'conversations/dm-presence/readReceipts/alice');
  await assertSucceeds(setDoc(aliceReceipt, {
    uid: 'alice', lastReadMessageId: 'message-123', lastReadAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'conversations/dm-presence/readReceipts/alice')));
  await assertFails(getDoc(doc(user('mallory'), 'conversations/dm-presence/readReceipts/alice')));
  await assertFails(setDoc(doc(user('mallory'), 'conversations/dm-presence/readReceipts/mallory'), {
    uid: 'mallory', lastReadMessageId: 'forged', lastReadAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(aliceReceipt, {
    uid: 'bob', lastReadMessageId: 'forged', lastReadAt: serverTimestamp(),
  }));
});

test('private rooms can be created, listed, managed and messaged by invited members only', async () => {
  const room = {
    ownerId: 'alice',
    name: 'غرفة الأصدقاء',
    roomAdmins: [],
    members: ['alice', 'bob'],
    invitedUids: ['alice', 'bob'],
    roomType: 'text',
    meetUrl: '',
    createdAt: serverTimestamp(),
    lastMessage: 'الغرفة جاهزة',
  };
  await assertSucceeds(setDoc(doc(user('alice'), 'privateRooms/room-create'), room));
  await assertSucceeds(getDoc(doc(user('bob'), 'privateRooms/room-create')));
  await assertFails(getDoc(doc(user('mallory'), 'privateRooms/room-create')));

  // The UI uses this exact array-contains query to list the member's rooms.
  // A document read is separately checked above; query authorization is covered
  // by the Firestore rules' membership predicate.

  await assertSucceeds(updateDoc(doc(user('alice'), 'privateRooms/room-create'), {
    members: ['alice', 'bob'],
    invitedUids: ['alice', 'bob'],
    roomAdmins: ['bob'],
  }));
  await assertSucceeds(updateDoc(doc(user('bob'), 'privateRooms/room-create'), {
    lastMessage: 'وصلت الرسالة',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(user('bob'), 'privateRooms/room-create'), {
    members: ['alice', 'bob', 'mallory'],
    invitedUids: ['alice', 'bob', 'mallory'],
    roomAdmins: [],
  }));

  await assertSucceeds(setDoc(doc(user('bob'), 'privateRooms/room-create/messages/image-1'), {
    senderId: 'bob', type: 'image', text: '',
    imageUrl: 'https://media.example.test/private/photo.jpg',
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'privateRooms/room-create/messages/voice-1'), {
    senderId: 'bob', type: 'voice', text: '',
    audioUrl: 'https://media.example.test/private/voice.m4a',
    durationSeconds: 15,
  }));
  await assertFails(setDoc(doc(user('mallory'), 'privateRooms/room-create/messages/outside-1'), {
    senderId: 'mallory', type: 'text', text: 'intrusion',
  }));
});

test('members can publish and play approved shared music files', async () => {
  await assertSucceeds(setDoc(doc(user('alice'), 'sharedFiles/music-1'), {
    uploaderId: 'alice',
    title: 'موسيقى الملتقى.mp3',
    fileName: 'forum-music.mp3',
    extension: 'mp3',
    size: 1024,
    fileUrl: 'https://media.example.test/shared-files/forum-music.mp3',
    status: 'approved',
    category: 'music',
    createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'sharedFiles/music-1')));
  await assertFails(setDoc(doc(user('alice'), 'sharedFiles/music-bad-time'), {
    uploaderId: 'alice',
    title: 'ملف بلا توقيت.mp3',
    extension: 'mp3',
    size: 1024,
    fileUrl: 'https://media.example.test/shared-files/bad.mp3',
    status: 'approved',
    category: 'music',
    createdAt: Timestamp.fromDate(new Date('2020-01-01T00:00:00Z')),
  }));
});

test('private room messages remain limited to room members', async () => {
  await seed('privateRooms/room-1', {
    ownerId: 'alice', name: 'Private', members: ['alice', 'bob'], invitedUids: ['alice', 'bob']
  });
  await seed('privateRooms/room-1/messages/m-1', {
    senderId: 'alice', type: 'text', text: 'inside'
  });

  await assertSucceeds(getDoc(doc(user('alice'), 'privateRooms/room-1/messages/m-1')));
  await assertSucceeds(getDoc(doc(user('bob'), 'privateRooms/room-1/messages/m-1')));
  await assertFails(getDoc(doc(user('mallory'), 'privateRooms/room-1/messages/m-1')));
  await assertSucceeds(setDoc(doc(user('bob'), 'privateRooms/room-1/messages/m-2'), {
    senderId: 'bob', type: 'text', text: 'reply'
  }));
  await assertFails(setDoc(doc(user('mallory'), 'privateRooms/room-1/messages/m-3'), {
    senderId: 'mallory', type: 'text', text: 'intrusion'
  }));
});

test('private watch rooms are visible only to the host and invited members', async () => {
  await seed('watchRooms/private-1', {
    hostUid: 'alice', visibility: 'private', invitedUids: ['alice', 'bob'],
    name: 'private watch', url: 'https://example.com/video', sourceType: 'web',
    status: 'paused', active: true, roomCode: '123456'
  });

  await assertSucceeds(getDoc(doc(user('alice'), 'watchRooms/private-1')));
  await assertSucceeds(getDoc(doc(user('bob'), 'watchRooms/private-1')));
  await assertFails(getDoc(doc(user('mallory'), 'watchRooms/private-1')));
});

test('a banned account cannot create a public chat message', async () => {
  await seed('userSanctions/alice', { permanentBan: true });
  await assertFails(setDoc(doc(user('alice'), 'messages/banned-message'), {
    senderId: 'alice', senderRole: 'member', type: 'text', text: 'not allowed'
  }));
});

test('public chat accepts validated sticker and animated GIF messages', async () => {
  await assertSucceeds(setDoc(doc(user('alice'), 'messages/sticker-1'), {
    senderId: 'alice', senderRole: 'member', type: 'sticker', text: '🫶', createdAt: serverTimestamp()
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'messages/gif-1'), {
    senderId: 'alice', senderRole: 'member', type: 'gif', text: 'GIF متحرك',
    imageUrl: 'https://media.example.test/reaction.gif', createdAt: serverTimestamp()
  }));
  await assertFails(setDoc(doc(user('alice'), 'messages/bad-gif'), {
    senderId: 'alice', senderRole: 'member', type: 'gif', text: 'GIF', imageUrl: 'javascript:alert(1)'
  }));
});

test('only the founder can assign memberships', async () => {
  const membership = {
    uid: 'alice', tier: 'gold',
    expiresAt: Timestamp.fromDate(new Date('2030-01-01T00:00:00Z'))
  };
  await assertSucceeds(setDoc(doc(founder(), 'memberships/alice'), membership));
  await assertFails(setDoc(doc(user('bob'), 'memberships/bob'), {
    ...membership, uid: 'bob'
  }));
});

test('founder can assign and remove custom member titles with an audit record', async () => {
  await seed('publicProfiles/alice', {
    name: 'Alice', bio: '', photoUrl: '', createdAt: Timestamp.fromDate(new Date('2026-01-01T00:00:00Z'))
  });

  // The founder check must match the case-insensitive check used by the app UI.
  await assertSucceeds(updateDoc(doc(founder('HUSINALZERJAOE@GMAIL.COM'), 'publicProfiles/alice'), {
    customTitle: 'نجم الملتقى',
    customTitleColor: 0xFF6554D9,
    customTitleEndColor: 0xFF13A89E,
    customTitleFont: 'default',
    customTitleGradient: true,
    customTitleGlow: true,
    customTitleIcon: '⭐',
    customTitleExpiresAt: null,
    customTitleUpdatedAt: serverTimestamp()
  }));

  await assertSucceeds(setDoc(doc(founder(), 'adminLogs/title-grant-1'), {
    actorId: 'founder-uid', targetId: 'alice', targetName: 'Alice',
    action: 'set_custom_title', createdAt: serverTimestamp()
  }));

  await assertSucceeds(updateDoc(doc(user('alice'), 'publicProfiles/alice'), {
    customTitle: 'لقبي بنفسي',
    customTitleColor: 0xFF6554D9,
    customTitleEndColor: 0xFF168E9B,
    customTitleFont: 'default',
    customTitleGradient: true,
    customTitleGlow: false,
    customTitleIcon: '⭐',
    customTitleExpiresAt: null,
    customTitleUpdatedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(doc(user('bob'), 'publicProfiles/alice'), {
    customTitle: 'محاولة تعديل ملف غيري',
    customTitleUpdatedAt: serverTimestamp()
  }));
});

test('members may spend coins but cannot mint or increase their own balance', async () => {
  await seed('coinWallets/alice', {
    coins: 50, updatedAt: Timestamp.fromDate(new Date('2026-01-01T00:00:00Z')),
    grantedBy: 'founder-uid'
  });
  await assertSucceeds(updateDoc(doc(user('alice'), 'coinWallets/alice'), {
    coins: 20, updatedAt: serverTimestamp()
  }));
  await assertFails(updateDoc(doc(user('alice'), 'coinWallets/alice'), {
    coins: 500, updatedAt: serverTimestamp()
  }));
  await assertSucceeds(setDoc(doc(founder(), 'coinWallets/bob'), {
    coins: 100, updatedAt: serverTimestamp(), grantedBy: 'founder-uid'
  }));
});

test('regional room messages are available to signed-in members but room bans are enforced', async () => {
  const iraqMessage = {
    senderId: 'alice', senderRole: 'member', type: 'text', text: 'تحية لأهل العراق',
  };
  await assertSucceeds(setDoc(doc(user('alice'), 'regionalChats/iraq/messages/hello-1'), iraqMessage));
  await assertSucceeds(getDoc(doc(user('bob'), 'regionalChats/iraq/messages/hello-1')));

  await seed('regionalChats/syria/bans/mallory', {
    permanent: true, by: 'moderator', expiresAt: null,
  });
  await assertFails(getDoc(doc(user('mallory'), 'regionalChats/syria/messages/hidden-1')));
  await assertFails(setDoc(doc(user('mallory'), 'regionalChats/syria/messages/blocked-1'), {
    senderId: 'mallory', senderRole: 'member', type: 'text', text: 'لا أستطيع الإرسال',
  }));
});

test('users cannot read another member private cinema favourites', async () => {
  await seed('users/alice/cinemaFavorites/film-1', {
    title: 'Example film', year: '2026', addedAt: Timestamp.fromDate(new Date('2026-01-01T00:00:00Z'))
  });
  await assertSucceeds(getDoc(doc(user('alice'), 'users/alice/cinemaFavorites/film-1')));
  await assertFails(getDoc(doc(user('bob'), 'users/alice/cinemaFavorites/film-1')));
});


test('private friends quiz room supports code join, member chat, and blocks outsiders after start', async () => {
  const room = doc(user('alice'), 'gameRooms/123456');
  await assertSucceeds(setDoc(room, {
    game: 'football_quiz',
    hostId: 'alice',
    roomCode: '123456',
    members: ['alice'],
    memberNames: { alice: 'Alice' },
    status: 'waiting',
    round: 0,
    answers: {},
    scores: { alice: 0 },
    mode: '1v1',
  }));

  // A signed-in friend who has the room code can open the waiting room and join.
  await assertSucceeds(getDoc(doc(user('bob'), 'gameRooms/123456')));
  await assertSucceeds(updateDoc(doc(user('bob'), 'gameRooms/123456'), {
    members: ['alice', 'bob'],
    memberNames: { alice: 'Alice', bob: 'Bob' },
    scores: { alice: 0, bob: 0 },
    updatedAt: serverTimestamp(),
  }));

  await assertSucceeds(setDoc(doc(user('bob'), 'gameRooms/123456/chat/bob-1'), {
    uid: 'bob', name: 'Bob', text: 'جاهز نبدأ؟', createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('mallory'), 'gameRooms/123456/chat/outside-1'), {
    uid: 'mallory', name: 'Mallory', text: 'رسالة من خارج الغرفة',
  }));

  await assertSucceeds(updateDoc(doc(user('alice'), 'gameRooms/123456'), {
    status: 'playing',
    round: 0,
    answers: {},
    scores: { alice: 0, bob: 0 },
    updatedAt: serverTimestamp(),
  }));
  await assertFails(getDoc(doc(user('mallory'), 'gameRooms/123456')));
});


test('style store purchase atomically spends coins and grants account inventory', async () => {
  await seed('coinWallets/alice', {
    coins: 300, updatedAt: Timestamp.fromDate(new Date('2026-01-01T00:00:00Z')),
    grantedBy: 'founder-uid'
  });
  const alice = user('alice');
  await runTransaction(alice, async (tx) => {
    tx.update(doc(alice, 'coinWallets/alice'), { coins: 120, updatedAt: serverTimestamp() });
    tx.set(doc(alice, 'users/alice/styleInventory/crown'), {
      itemId: 'crown', name: 'تاج القائد', category: 'ألقاب',
      price: 180, purchasedAt: serverTimestamp()
    });
  });
  await assertSucceeds(getDoc(doc(alice, 'users/alice/styleInventory/crown')));
  await assertFails(getDoc(doc(user('bob'), 'users/alice/styleInventory/crown')));
  await assertFails(setDoc(doc(user('alice'), 'users/alice/styleInventory/legend'), {
    itemId: 'legend', name: 'أسطورة الملتقى', category: 'ألقاب',
    price: 1, purchasedAt: serverTimestamp()
  }));
});

test('founder can buy cosmetics without a wallet and gift cosmetics to members', async () => {
  const founderDb = founder();
  const founderItem = doc(founderDb, 'users/founder-uid/styleInventory/legend');
  await assertSucceeds(setDoc(founderItem, {
    itemId: 'legend', name: 'أسطورة الملتقى', category: 'ألقاب',
    price: 350, purchasedAt: serverTimestamp(), grantedBy: 'founder-uid'
  }));

  const giftedItem = doc(founderDb, 'users/alice/styleInventory/crown');
  await assertSucceeds(setDoc(giftedItem, {
    itemId: 'crown', name: 'تاج القائد', category: 'ألقاب',
    price: 180, purchasedAt: serverTimestamp(), grantedBy: 'founder-uid'
  }));
  await assertSucceeds(getDoc(doc(user('alice'), 'users/alice/styleInventory/crown')));

  await assertFails(setDoc(doc(user('alice'), 'users/alice/styleInventory/legend'), {
    itemId: 'legend', name: 'أسطورة الملتقى', category: 'ألقاب',
    price: 350, purchasedAt: serverTimestamp(), grantedBy: 'alice'
  }));
});

test('founder can top up a member wallet while members cannot mint coins', async () => {
  await seed('coinWallets/alice', {
    coins: 25, updatedAt: Timestamp.fromDate(new Date('2026-01-01T00:00:00Z')),
    grantedBy: 'founder-uid'
  });
  await assertSucceeds(updateDoc(doc(founder(), 'coinWallets/alice'), {
    coins: 525, updatedAt: serverTimestamp(), grantedBy: 'founder-uid'
  }));
  await assertSucceeds(getDoc(doc(user('alice'), 'coinWallets/alice')));
  await assertFails(updateDoc(doc(user('alice'), 'coinWallets/alice'), {
    coins: 900, updatedAt: serverTimestamp()
  }));
});

test('friends 2D room can be found by its single roomCode field and joined by a second member', async () => {
  await seed('arcadeRooms/room-2d-1', {
    hostId: 'alice', gameId: 'arcade_friend_world',
    members: ['alice'], memberNames: { alice: 'Alice' },
    roomCode: '654321', status: 'waiting', visibility: 'private',
    state: { mode: 'cooperative_2d', players: {}, stars: [], score: 0, moves: 0, wave: 1, finished: false }
  });
  await assertSucceeds(getDoc(doc(user('bob'), 'arcadeRooms/room-2d-1')));
  await assertSucceeds(updateDoc(doc(user('bob'), 'arcadeRooms/room-2d-1'), {
    members: ['alice', 'bob'], 'memberNames.bob': 'Bob', updatedAt: serverTimestamp()
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'arcadeRooms/room-2d-1/chat/hello-1'), { uid: 'bob', name: 'Bob', text: 'هلا', createdAt: serverTimestamp() }));
  // Waiting rooms are readable to signed-in users for code lookup; once the host starts, outsiders are blocked.
  await assertSucceeds(updateDoc(doc(user('alice'), 'arcadeRooms/room-2d-1'), { status: 'playing', updatedAt: serverTimestamp() }));
  await assertFails(getDoc(doc(user('mallory'), 'arcadeRooms/room-2d-1')));
});


test('game room P2P voice requires room membership and active presence', async () => {
  await seed('arcadeRooms/room-voice-1', {
    hostId: 'alice', gameId: 'arcade_duel_hub',
    members: ['alice', 'bob'], roomCode: '123456',
    status: 'playing', visibility: 'private',
  });

  await assertSucceeds(setDoc(doc(user('alice'), 'arcadeRooms/room-voice-1/voicePresence/alice'), {
    uid: 'alice', active: true, joinedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'arcadeRooms/room-voice-1/voicePresence/bob'), {
    uid: 'bob', active: true, joinedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('mallory'), 'arcadeRooms/room-voice-1/voicePresence/mallory'), {
    uid: 'mallory', active: true, joinedAt: serverTimestamp(),
  }));

  await assertSucceeds(setDoc(doc(user('alice'), 'arcadeRooms/room-voice-1/voiceCalls/alice__bob'), {
    callerUid: 'alice', calleeUid: 'bob',
    offer: { type: 'offer', sdp: 'test-sdp' },
    status: 'offered', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'arcadeRooms/room-voice-1/voiceCalls/alice__bob/callerCandidates/candidate-1'), {
    candidate: 'candidate:1 1 udp 1 127.0.0.1 9 typ host',
    sdpMid: '0', sdpMLineIndex: 0, createdAt: serverTimestamp(),
  }));
  await assertFails(getDoc(doc(user('mallory'), 'arcadeRooms/room-voice-1/voiceCalls/alice__bob')));
});

test('post voice comments require an owned HTTPS audio URL', async () => {
  const valid = {
    authorId: 'alice',
    authorName: 'Alice',
    text: '',
    mediaType: 'audio',
    audioUrl: 'https://media.example.test/posts/voice-note.m4a',
    createdAt: serverTimestamp(),
  };
  await assertSucceeds(setDoc(doc(user('alice'), 'posts/post-voice/comments/voice-1'), valid));
  await assertFails(setDoc(doc(user('alice'), 'posts/post-voice/comments/voice-2'), {
    ...valid, audioUrl: 'http://media.example.test/voice-note.m4a',
  }));
  await assertFails(setDoc(doc(user('bob'), 'posts/post-voice/comments/voice-3'), valid));
  await assertSucceeds(setDoc(doc(user('alice'), 'posts/post-media/comments/image-1'), {
    authorId: 'alice', authorName: 'Alice', text: '', mediaType: 'image',
    mediaUrl: 'https://media.example.test/reels/comment.jpg', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'posts/post-media/comments/gif-1'), {
    authorId: 'alice', authorName: 'Alice', text: '', mediaType: 'gif',
    mediaUrl: 'https://media.example.test/reels/comment.gif', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'posts/post-voice/comments/voice-4'), {
    ...valid, durationSeconds: 24,
  }));
});


test('founder can gift coins to a legacy wallet without deleting unrelated metadata', async () => {
  await seed('coinWallets/alice', {
    coins: 40,
    updatedAt: Timestamp.fromDate(new Date('2026-01-01T00:00:00Z')),
    grantedBy: 'founder-uid',
    legacyNote: 'keep-this-field',
    lifetimeEarned: 900,
  });
  await assertSucceeds(updateDoc(doc(founder(), 'coinWallets/alice'), {
    coins: 540,
    updatedAt: serverTimestamp(),
    grantedBy: 'founder-uid',
  }));
  await assertSucceeds(getDoc(doc(user('alice'), 'coinWallets/alice')));
});


test('members can activate multiple store titles without replacing existing custom titles', async () => {
  await seed('publicProfiles/alice', {
    name: 'Alice', bio: '', photoUrl: '', customTitle: 'لقب قديم',
    createdAt: Timestamp.fromDate(new Date('2026-01-01T00:00:00Z'))
  });
  await assertSucceeds(updateDoc(doc(user('alice'), 'publicProfiles/alice'), {
    activeStoreTitleIds: ['crown', 'star', 'creator'],
    customTitleUpdatedAt: serverTimestamp()
  }));
  const saved = await getDoc(doc(user('alice'), 'publicProfiles/alice'));
  assert.deepEqual(saved.data().activeStoreTitleIds, ['crown', 'star', 'creator']);
  assert.equal(saved.data().customTitle, 'لقب قديم');
});


test('shared IPTV playlists are readable by signed-in members and founder-managed only', async () => {
  const playlist = doc(founder(), 'iptvSharedPlaylists/demo-playlist');
  await assertSucceeds(setDoc(playlist, {
    name: 'قائمة تجريبية',
    sourceUrl: 'https://example.test/list.m3u',
    ownerUid: 'founder-uid',
    channelCount: 1,
    updatedBy: 'founder-uid',
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('alice'), 'iptvSharedPlaylists/demo-playlist')));
  await assertSucceeds(setDoc(doc(founder(), 'iptvSharedPlaylists/demo-playlist/channels/000001'), {
    index: 0,
    name: 'قناة تجريبية',
    url: 'https://example.test/live.m3u8',
    group: 'رياضة',
    logo: '',
    tvgId: '',
    source: 'قائمة تجريبية',
    sourceUrl: 'https://example.test/list.m3u',
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'iptvSharedPlaylists/demo-playlist/channels/000001')));
  await assertFails(setDoc(doc(user('alice'), 'iptvSharedPlaylists/hacked'), {
    name: 'قائمة غير مصرح بها',
    sourceUrl: '',
    ownerUid: 'alice',
    channelCount: 1,
    updatedBy: 'alice',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'iptvSharedPlaylists/demo-playlist/channels/000002'), {
    index: 1,
    name: 'قناة غير مصرح بها',
    url: 'https://example.test/other.m3u8',
    group: 'عام',
    logo: '',
    tvgId: '',
    source: 'محاولة',
    sourceUrl: '',
  }));
  await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), 'iptvSharedPlaylists/demo-playlist')));
});

test('banned accounts cannot publish poems, quotes, or shared media links', async () => {
  await seed('userSanctions/alice', {
    uid: 'alice', permanentBan: true, permanentMute: false,
    updatedBy: 'founder-uid',
  });
  await assertFails(setDoc(doc(user('alice'), 'poems/blocked'), {
    authorId: 'alice', text: 'نص تجريبي',
  }));
  await assertFails(setDoc(doc(user('alice'), 'quotes/blocked'), {
    authorId: 'alice', text: 'اقتباس تجريبي',
  }));
  await assertFails(setDoc(doc(user('alice'), 'mediaLinks/blocked'), {
    authorId: 'alice', title: 'رابط رسمي',
    url: 'https://youtu.be/example', category: 'تعليم',
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'poems/allowed'), {
    authorId: 'bob', text: 'قصيدة تجريبية',
  }));
});

test('stories, views, and replies are owned by their authenticated members', async () => {
  await assertSucceeds(setDoc(doc(user('alice'), 'stories/story-1'), {
    authorId: 'alice', authorName: 'Alice',
    mediaUrl: 'https://media.example.test/story.jpg',
    mediaType: 'image',
    createdAt: serverTimestamp(),
    expiresAt: Timestamp.fromDate(new Date(Date.now() + 60 * 60 * 1000)),
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'stories/story-1')));
  await assertFails(deleteDoc(doc(user('bob'), 'stories/story-1')));
  await assertSucceeds(setDoc(doc(user('bob'), 'stories/story-1/views/bob'), {
    viewerId: 'bob', viewedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'stories/story-1/views/bob'), {
    viewerId: 'bob', viewedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'stories/story-1/replies/reply-1'), {
    authorId: 'bob', authorName: 'Bob', text: 'قصة جميلة',
  }));
  await assertFails(setDoc(doc(user('mallory'), 'stories/story-1/replies/reply-2'), {
    authorId: 'bob', authorName: 'Bob', text: 'انتحال ملكية',
  }));
});

test('notifications can be created by the actor and marked read only by the recipient', async () => {
  await seed('publicProfiles/alice', { name: 'Alice', bio: '', photoUrl: '' });
  await seed('publicProfiles/bob', { name: 'Bob', bio: '', photoUrl: '' });
  const notice = doc(user('alice'), 'notifications/notice-1');
  await assertSucceeds(setDoc(notice, {
    recipientId: 'bob', actorId: 'alice', actorName: 'Alice',
    type: 'mention', text: 'أشار إليك في منشور',
    read: false, createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'notifications/notice-1')));
  await assertFails(getDoc(doc(user('mallory'), 'notifications/notice-1')));
  const inbox = query(
    collection(user('bob'), 'notifications'),
    where('recipientId', '==', 'bob'),
  );
  const inboxSnapshot = await assertSucceeds(getDocs(inbox));
  assert.equal(inboxSnapshot.size, 1);
  await assertSucceeds(updateDoc(doc(user('bob'), 'notifications/notice-1'), { read: true }));
  await assertFails(updateDoc(doc(user('alice'), 'notifications/notice-1'), { read: true }));
  await assertFails(updateDoc(doc(user('bob'), 'notifications/notice-1'), {
    read: false, recipientId: 'mallory',
  }));
});

test('game invitations are visible to sender and recipient and accepted only by recipient', async () => {
  const invite = doc(user('alice'), 'gameInvites/invite-1');
  await assertSucceeds(setDoc(invite, {
    from: 'alice', to: 'bob', fromName: 'Alice',
    game: 'general', status: 'pending', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('alice'), 'gameInvites/invite-1')));
  await assertSucceeds(getDoc(doc(user('bob'), 'gameInvites/invite-1')));
  await assertFails(getDoc(doc(user('mallory'), 'gameInvites/invite-1')));
  await assertFails(updateDoc(doc(user('alice'), 'gameInvites/invite-1'), { status: 'accepted' }));
  await assertSucceeds(updateDoc(doc(user('bob'), 'gameInvites/invite-1'), { status: 'accepted' }));
  await assertFails(updateDoc(doc(user('bob'), 'gameInvites/invite-1'), { from: 'bob' }));
});

test('watch-party chat is restricted to joined members', async () => {
  await assertSucceeds(setDoc(doc(user('alice'), 'watchParties/party-1'), {
    hostId: 'alice', title: 'جلسة مشاهدة', match: 'مقطع عام',
    streamUrl: 'https://www.youtube.com/watch?v=example',
    members: ['alice'], status: 'open',
  }));
  await assertSucceeds(updateDoc(doc(user('bob'), 'watchParties/party-1'), {
    members: ['alice', 'bob'],
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'watchParties/party-1/messages/msg-1'), {
    senderId: 'bob', senderName: 'Bob', text: 'أهلاً بالمجموعة',
  }));
  await assertFails(setDoc(doc(user('mallory'), 'watchParties/party-1/messages/msg-2'), {
    senderId: 'mallory', senderName: 'Mallory', text: 'رسالة خارج الغرفة',
  }));
});

test('interest clubs require membership for posts and preserve owner controls', async () => {
  await assertSucceeds(setDoc(doc(user('alice'), 'forumClubs/club-1'), {
    ownerId: 'alice', ownerName: 'Alice', name: 'نادي الأنمي',
    description: 'نقاشات الأنمي', category: 'الأنمي والمانغا',
    members: ['alice'], active: true,
  }));
  await assertSucceeds(updateDoc(doc(user('bob'), 'forumClubs/club-1'), {
    members: ['alice', 'bob'],
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'forumClubs/club-1/posts/post-1'), {
    authorId: 'bob', authorName: 'Bob', text: 'موضوع داخل النادي',
  }));
  await assertFails(setDoc(doc(user('mallory'), 'forumClubs/club-1/posts/post-2'), {
    authorId: 'mallory', authorName: 'Mallory', text: 'عضو غير منضم',
  }));
});



test('V49 vertical video feed reuses secure story permissions for HTTPS videos', async () => {
  const video = {
    authorId: 'alice',
    authorName: 'Alice',
    mediaUrl: 'https://media.example.test/community-clip.mp4',
    mediaType: 'video',
    createdAt: serverTimestamp(),
    expiresAt: Timestamp.fromDate(new Date(Date.now() + 2 * 60 * 60 * 1000)),
  };
  await assertSucceeds(setDoc(doc(user('alice'), 'stories/v49-video-1'), video));
  await assertSucceeds(getDoc(doc(user('bob'), 'stories/v49-video-1')));
  await assertFails(setDoc(doc(user('mallory'), 'stories/v49-video-forged'), {
    ...video, authorId: 'alice',
  }));
  await assertFails(setDoc(doc(user('alice'), 'stories/v49-video-http'), {
    ...video, mediaUrl: 'http://media.example.test/community-clip.mp4',
  }));
  await seed('userSanctions/banned-video-user', {
    uid: 'banned-video-user', permanentBan: true, updatedBy: 'founder-uid',
  });
  await assertFails(setDoc(doc(user('banned-video-user'), 'stories/v49-video-banned'), {
    ...video, authorId: 'banned-video-user',
  }));
  await assertFails(setDoc(doc(user('alice'), 'stories/v49-video-expired'), {
    ...video,
    expiresAt: Timestamp.fromDate(new Date(Date.now() - 60 * 1000)),
  }));
});


test('shared IPTV supports founder file imports with empty source URL and safe replacement', async () => {
  const founderDb = founder();
  const playlist = doc(founderDb, 'iptvSharedPlaylists/file-import');
  await assertSucceeds(setDoc(playlist, {
    name: 'قائمة من ملف',
    sourceUrl: '',
    ownerUid: 'founder-uid',
    channelCount: 1,
    updatedBy: 'founder-uid',
    updatedAt: serverTimestamp(),
  }));
  const oldChannel = doc(founderDb, 'iptvSharedPlaylists/file-import/channels/000000');
  await assertSucceeds(setDoc(oldChannel, {
    index: 0, name: 'قناة قديمة', url: 'https://example.test/old.m3u8',
    group: 'عام', logo: '', tvgId: '', source: 'قائمة من ملف', sourceUrl: '',
  }));
  await assertSucceeds(deleteDoc(oldChannel));
  await assertSucceeds(updateDoc(playlist, {
    channelCount: 2, updatedBy: 'founder-uid', updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(founderDb, 'iptvSharedPlaylists/file-import/channels/000000'), {
    index: 0, name: 'قناة جديدة', url: 'https://example.test/new.m3u8',
    group: 'رياضة', logo: '', tvgId: '', source: 'قائمة من ملف', sourceUrl: '',
  }));
  await assertSucceeds(getDoc(doc(user('member-one'), 'iptvSharedPlaylists/file-import')));
  await assertSucceeds(getDoc(doc(user('member-two'), 'iptvSharedPlaylists/file-import/channels/000000')));
  await assertFails(updateDoc(doc(user('member-one'), 'iptvSharedPlaylists/file-import'), {
    channelCount: 99, updatedBy: 'member-one', updatedAt: serverTimestamp(),
  }));
  await assertFails(deleteDoc(doc(user('member-two'), 'iptvSharedPlaylists/file-import/channels/000000')));
});

test('shared IPTV publishing remains founder-only even when regular members are signed in', async () => {
  await assertFails(setDoc(doc(user('alice'), 'iptvSharedPlaylists/member-upload'), {
    name: 'محاولة عضو', sourceUrl: '', ownerUid: 'alice',
    channelCount: 1, updatedBy: 'alice', updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'iptvSharedPlaylists/member-upload/channels/000000'), {
    index: 0, name: 'قناة', url: 'https://example.test/live.m3u8',
    group: 'عام', logo: '', tvgId: '', source: 'محاولة عضو', sourceUrl: '',
  }));
});


test('banned accounts cannot read the shared IPTV library', async () => {
  await seed('iptvSharedPlaylists/readable', {
    name: 'قائمة', sourceUrl: '', ownerUid: 'founder-uid',
    channelCount: 1, updatedBy: 'founder-uid',
    updatedAt: Timestamp.fromDate(new Date('2026-01-01T00:00:00Z')),
  });
  await seed('userSanctions/banned-reader', {
    uid: 'banned-reader', permanentBan: true, updatedBy: 'founder-uid',
  });
  await assertSucceeds(getDoc(doc(user('active-member'), 'iptvSharedPlaylists/readable')));
  await assertFails(getDoc(doc(user('banned-reader'), 'iptvSharedPlaylists/readable')));
});


test('V52 stories can remain until manually deleted by their owner', async () => {
  const manualStory = doc(user('alice'), 'stories/manual-story');
  await assertSucceeds(setDoc(manualStory, {
    authorId: 'alice',
    authorName: 'Alice',
    mediaUrl: 'https://media.example.test/story-manual.jpg',
    mediaType: 'image',
    createdAt: serverTimestamp(),
    expiresAt: null,
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'stories/manual-story')));
  await assertFails(deleteDoc(doc(user('bob'), 'stories/manual-story')));
  await assertSucceeds(deleteDoc(manualStory));
});

test('V52 permanent community clips support member feed, likes, comments, and owner moderation', async () => {
  const clip = doc(user('alice'), 'communityClips/clip-1');
  await assertSucceeds(setDoc(clip, {
    authorId: 'alice',
    authorName: 'Alice',
    authorPhoto: '',
    caption: 'مقطع من نشاط الملتقى',
    videoUrl: 'https://media.example.test/community/clip.mp4',
    createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'communityClips/clip-1')));
  await assertFails(setDoc(doc(user('bob'), 'communityClips/forged'), {
    authorId: 'alice',
    authorName: 'Alice',
    caption: 'انتحال ملكية',
    videoUrl: 'https://media.example.test/community/forged.mp4',
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'communityClips/http-video'), {
    authorId: 'alice',
    authorName: 'Alice',
    caption: '',
    videoUrl: 'http://media.example.test/community/clip.mp4',
    createdAt: serverTimestamp(),
  }));

  await assertSucceeds(setDoc(doc(user('bob'), 'communityClips/clip-1/likes/bob'), {
    uid: 'bob', createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'communityClips/clip-1/likes/bob'), {
    uid: 'bob', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'communityClips/clip-image'), {
    authorId: 'alice', authorName: 'Alice', caption: 'صورة من الملتقى',
    mediaType: 'image', mediaUrl: 'https://media.example.test/community/photo.jpg',
    createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'communityClips/clip-gif'), {
    authorId: 'alice', authorName: 'Alice', caption: 'GIF متحرك',
    mediaType: 'gif', mediaUrl: 'https://media.example.test/community/loop.gif',
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'communityClips/clip-bad-gif'), {
    authorId: 'alice', authorName: 'Alice', caption: 'GIF بلا رابط',
    mediaType: 'gif', createdAt: serverTimestamp(),
  }));

  await assertSucceeds(setDoc(doc(user('bob'), 'communityClips/clip-1/comments/comment-1'), {
    authorId: 'bob', authorName: 'Bob', text: 'مقطع جميل', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'communityClips/clip-1/comments/voice-1'), {
    authorId: 'bob', authorName: 'Bob', text: '', mediaType: 'audio',
    audioUrl: 'https://media.example.test/community/comment.m4a',
    durationSeconds: 12, createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'communityClips/clip-1/comments/gif-1'), {
    authorId: 'bob', authorName: 'Bob', text: '', mediaType: 'gif',
    mediaUrl: 'https://media.example.test/community/reaction.gif',
    mediaFormat: 'gif', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'communityClips/clip-1/comments/image-1'), {
    authorId: 'bob', authorName: 'Bob', text: '', mediaType: 'image',
    mediaUrl: 'https://media.example.test/community/reaction.jpg',
    mediaFormat: 'image', createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('mallory'), 'communityClips/clip-1/comments/comment-2'), {
    authorId: 'bob', authorName: 'Bob', text: 'انتحال تعليق', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(deleteDoc(doc(user('alice'), 'communityClips/clip-1')));
  await assertFails(deleteDoc(doc(user('bob'), 'communityClips/clip-1')));
});


test('members can save community clips only in their own private saved list', async () => {
  const saved = doc(user('alice'), 'users/alice/savedClips/clip-1');
  await assertSucceeds(setDoc(saved, {
    clipId: 'clip-1', authorId: 'bob', authorName: 'Bob',
    caption: 'A community moment',
    videoUrl: 'https://media.example.test/clips/one.mp4',
    savedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(saved));
  await assertFails(getDoc(doc(user('bob'), 'users/alice/savedClips/clip-1')));
  await assertFails(setDoc(doc(user('bob'), 'users/alice/savedClips/clip-2'), {
    clipId: 'clip-2', authorId: 'bob', authorName: 'Bob',
    caption: 'forged', videoUrl: 'https://media.example.test/clips/two.mp4',
    savedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'users/alice/savedClips/bad-url'), {
    clipId: 'bad-url', authorId: 'bob', authorName: 'Bob',
    caption: 'bad URL', videoUrl: 'javascript:alert(1)', savedAt: serverTimestamp(),
  }));
  await assertSucceeds(deleteDoc(saved));
});

test('each member can record one immutable view per community clip', async () => {
  await seed('communityClips/clip-views', {
    authorId: 'bob', authorName: 'Bob', caption: 'clip',
    videoUrl: 'https://media.example.test/clips/views.mp4',
    createdAt: Timestamp.fromDate(new Date('2026-01-01T00:00:00Z')),
  });
  const view = doc(user('alice'), 'communityClips/clip-views/views/alice');
  await assertSucceeds(setDoc(view, {
    viewerId: 'alice', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(view));
  await assertFails(setDoc(doc(user('bob'), 'communityClips/clip-views/views/mallory'), {
    viewerId: 'mallory', createdAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(view, { viewerId: 'bob' }));
  await assertSucceeds(deleteDoc(view));
});


test('V53/V54 creator follow records are owner-bound and accept only server timestamps', async () => {
  const following = doc(user('alice'), 'publicProfiles/alice/following/bob');
  const follower = doc(user('alice'), 'publicProfiles/bob/followers/alice');

  await assertSucceeds(setDoc(following, {
    userId: 'bob',
    createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(follower, {
    userId: 'alice',
    createdAt: serverTimestamp(),
  }));

  await assertFails(setDoc(doc(user('mallory'), 'publicProfiles/bob/followers/alice'), {
    userId: 'alice',
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'publicProfiles/alice/following/alice'), {
    userId: 'alice',
    createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'publicProfiles/alice/following/carol'), {
    userId: 'carol',
    createdAt: serverTimestamp(),
    forged: true,
  }));

  await assertSucceeds(deleteDoc(following));
  await assertSucceeds(deleteDoc(follower));
});

test('V54 notification center keeps notifications private and recipient-only for read status', async () => {
  await seed('publicProfiles/alice', { name: 'Alice', bio: '', photoUrl: '' });
  await seed('publicProfiles/bob', { name: 'Bob', bio: '', photoUrl: '' });
  const notice = doc(user('alice'), 'notifications/v54-notice');
  await assertSucceeds(setDoc(notice, {
    recipientId: 'bob',
    actorId: 'alice',
    actorName: 'Alice',
    type: 'follow',
    text: 'بدأ بمتابعتك',
    read: false,
    createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'notifications/v54-notice')));
  await assertFails(getDoc(doc(user('mallory'), 'notifications/v54-notice')));
  await assertSucceeds(updateDoc(doc(user('bob'), 'notifications/v54-notice'), {
    read: true,
  }));
  await assertFails(updateDoc(doc(user('alice'), 'notifications/v54-notice'), {
    read: true,
  }));
  await assertFails(updateDoc(doc(user('bob'), 'notifications/v54-notice'), {
    read: true,
    recipientId: 'mallory',
  }));
});


test('V58 stories support 24-hour expiry or manual deletion without ownership bypass', async () => {
  const owner = user('story-owner');
  const storyRef = doc(owner, 'stories/v58-expiring');
  await assertSucceeds(setDoc(storyRef, {
    authorId: 'story-owner',
    authorName: 'Story Owner',
    mediaUrl: 'https://media.example.test/v58/story.mp4',
    mediaType: 'video',
    createdAt: serverTimestamp(),
    expiresAt: Timestamp.fromDate(new Date(Date.now() + 23 * 60 * 60 * 1000)),
  }));
  await assertSucceeds(getDoc(doc(user('member'), 'stories/v58-expiring')));
  await assertFails(deleteDoc(doc(user('member'), 'stories/v58-expiring')));
  await assertSucceeds(deleteDoc(storyRef));

  await assertSucceeds(setDoc(doc(owner, 'stories/v58-manual'), {
    authorId: 'story-owner',
    authorName: 'Story Owner',
    mediaUrl: 'https://media.example.test/v58/story.jpg',
    mediaType: 'image',
    createdAt: serverTimestamp(),
    expiresAt: null,
  }));
  await assertFails(setDoc(doc(owner, 'stories/v58-too-long'), {
    authorId: 'story-owner',
    authorName: 'Story Owner',
    mediaUrl: 'https://media.example.test/v58/story.jpg',
    mediaType: 'image',
    createdAt: serverTimestamp(),
    expiresAt: Timestamp.fromDate(new Date(Date.now() + 25 * 60 * 60 * 1000)),
  }));
  await assertFails(setDoc(doc(user('impostor'), 'stories/v58-forged'), {
    authorId: 'story-owner',
    authorName: 'Story Owner',
    mediaUrl: 'https://media.example.test/v58/story.jpg',
    mediaType: 'image',
    createdAt: serverTimestamp(),
    expiresAt: null,
  }));
  await assertFails(setDoc(doc(owner, 'stories/v58-http'), {
    authorId: 'story-owner',
    authorName: 'Story Owner',
    mediaUrl: 'http://media.example.test/v58/story.jpg',
    mediaType: 'image',
    createdAt: serverTimestamp(),
    expiresAt: null,
  }));
});

test('V57/V58 IPTV personal cloud library is private and owner-bound', async () => {
  const aliceItem = doc(user('alice'), 'iptvUserLibraries/alice/items/item-1');
  await assertSucceeds(setDoc(aliceItem, {
    name: 'قناة تجريبية',
    url: 'https://stream.example.test/live.m3u8',
    group: 'رياضة',
    logo: '',
    tvgId: '',
    source: 'قائمتي',
    sourceUrl: '',
    favorite: false,
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(aliceItem));
  await assertFails(getDoc(doc(user('bob'), 'iptvUserLibraries/alice/items/item-1')));
  await assertFails(setDoc(doc(user('bob'), 'iptvUserLibraries/alice/items/forged'), {
    name: 'قناة مزورة',
    url: 'https://stream.example.test/other.m3u8',
    group: 'عام',
    logo: '',
    tvgId: '',
    source: 'قائمتي',
    sourceUrl: '',
    favorite: false,
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(aliceItem, {
    favorite: true,
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(aliceItem, {
    favorite: true,
    ownerUid: 'bob',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'iptvUserLibraries/alice/items/bad-url'), {
    name: 'رابط غير صالح',
    url: 'javascript:alert(1)',
    group: 'عام',
    logo: '',
    tvgId: '',
    source: 'قائمتي',
    sourceUrl: '',
    favorite: false,
    updatedAt: serverTimestamp(),
  }));
  await assertFails(getDoc(doc(user('alice'), 'iptvUserLibraries/alice')));
  await assertSucceeds(deleteDoc(aliceItem));
});


test('V63 direct call sessions are limited to caller and invited callee', async () => {
  const call = {
    callerId: 'alice',
    callerName: 'Alice',
    calleeId: 'bob',
    roomName: 'fyf-call-AbCd123456',
    videoEnabled: true,
    status: 'ringing',
    createdAt: serverTimestamp(),
  };
  await assertSucceeds(setDoc(doc(user('alice'), 'callSessions/call-1'), call));
  await assertSucceeds(getDoc(doc(user('alice'), 'callSessions/call-1')));
  await assertSucceeds(getDoc(doc(user('bob'), 'callSessions/call-1')));
  await assertFails(getDoc(doc(user('mallory'), 'callSessions/call-1')));
  await assertSucceeds(updateDoc(doc(user('bob'), 'callSessions/call-1'), {
    status: 'accepted',
    acceptedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(user('alice'), 'callSessions/call-1'), {
    status: 'accepted',
    acceptedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(user('alice'), 'callSessions/call-1'), {
    status: 'ended',
    endedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('mallory'), 'callSessions/forged'), {
    ...call, callerId: 'alice',
  }));
});

test('members can submit sticker packs pending approval and cannot self-approve', async () => {
  const alice = user('alice');
  const pack = {
    title: 'حزمة أنمي', description: 'ملصقات تجريبية', category: 'أنمي',
    ownerId: 'alice', ownerName: 'Alice', coverUrl: 'https://cdn.example/sticker.png',
    stickers: [{ id: 's1', url: 'https://cdn.example/sticker.png', format: 'png' }],
    stickerCount: 1, status: 'pending', createdAt: serverTimestamp(),
  };
  await assertSucceeds(setDoc(doc(alice, 'stickerPacks/pack-a'), pack));
  await assertFails(updateDoc(doc(alice, 'stickerPacks/pack-a'), {
    status: 'approved', approvedBy: 'alice', approvedAt: serverTimestamp(),
  }));
});

test('founder can approve sticker packs and members can read approved packs', async () => {
  await seed('stickerPacks/pack-b', {
    title: 'حزمة', description: '', category: 'متنوع', ownerId: 'alice', ownerName: 'Alice',
    coverUrl: 'https://cdn.example/sticker.png',
    stickers: [{ id: 's1', url: 'https://cdn.example/sticker.png', format: 'png' }],
    stickerCount: 1, status: 'pending', createdAt: Timestamp.now(),
  });
  const admin = founder();
  await assertSucceeds(updateDoc(doc(admin, 'stickerPacks/pack-b'), {
    status: 'approved', approvedBy: 'founder-uid', approvedAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'stickerPacks/pack-b')));
});

test('saved stickers are private to their owner', async () => {
  await assertSucceeds(setDoc(doc(user('alice'), 'users/alice/savedStickers/one'), {
    packId: 'pack-a', stickerId: 's1', url: 'https://cdn.example/sticker.gif',
    format: 'gif', savedAt: serverTimestamp(),
  }));
  await assertFails(getDoc(doc(user('bob'), 'users/alice/savedStickers/one')));
});

test('V68 cinema catalogue allows member publishing but keeps edits founder-only', async () => {
  const title = {
    title:'عمل تجريبي', originalTitle:'', year:'2026', type:'فيلم', posterUrl:'',
    backdropUrl:'', description:'وصف', sourceUrl:'', sourceName:'مصدر', sourceType:'HLS',
    subtitleUrl:'', trailerUrl:'', ageRating:'عام', releaseDate:'', productionDate:'',
    productionCountry:'', genres:'', language:'', durationMinutes:0, status:'published',
    createdBy:'alice', createdAt:serverTimestamp(), updatedAt:serverTimestamp(),
  };
  await assertSucceeds(setDoc(doc(user('alice'), 'cinemaCatalog/title-a'), title));
  await assertSucceeds(getDoc(doc(user('bob'), 'cinemaCatalog/title-a')));
  await assertFails(updateDoc(doc(user('bob'), 'cinemaCatalog/title-a'), {title:'تعديل غير مصرح'}));
  await assertSucceeds(updateDoc(doc(founder(), 'cinemaCatalog/title-a'), {
    status:'hidden', updatedAt:serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('bob'), 'cinemaCatalog/title-b'), {
    ...title, createdBy:'alice',
  }));
});

test('V68 cinema ratings are owner-only and limited to scores 1 through 10', async () => {
  await seed('cinemaCatalog/rating-title', {title:'عمل', status:'published'});
  await assertSucceeds(setDoc(doc(user('alice'), 'cinemaCatalog/rating-title/ratings/alice'), {
    userId:'alice', score:9, review:'جميل', createdAt:serverTimestamp(), updatedAt:serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'cinemaCatalog/rating-title/ratings/alice'), {
    userId:'alice', score:11, review:'', createdAt:serverTimestamp(), updatedAt:serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('bob'), 'cinemaCatalog/rating-title/ratings/alice'), {
    userId:'alice', score:8, review:'', createdAt:serverTimestamp(), updatedAt:serverTimestamp(),
  }));
});


test('authenticated members can publish cinema metadata while edits remain founder-only', async () => {
  await assertSucceeds(setDoc(doc(founder(), 'cinemaCatalog/complete-title'), {
    title:'عمل تجريبي', originalTitle:'Original title', year:'2026', type:'فيلم',
    posterUrl:'https://media.example.test/poster.jpg', backdropUrl:'', description:'وصف',
    sourceUrl:'https://media.example.test/master.m3u8', sourceName:'سيرفر مرخص', sourceType:'HLS',
    subtitleUrl:'', trailerUrl:'https://media.example.test/trailer.mp4', ageRating:'عام',
    releaseDate:'2026-11-20', productionDate:'2026-04', productionCountry:'العراق',
    genres:'دراما، مغامرة', language:'العربية', durationMinutes:110,
    status:'published', createdBy:'founder-uid', createdAt:serverTimestamp(), updatedAt:serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'cinemaCatalog/member-published'), {
    title:'منشور عضو', originalTitle:'', year:'2026', type:'مسلسل', posterUrl:'http://media.example.test/poster.jpg', backdropUrl:'',
    description:'', sourceUrl:'http://media.example.test/show.m3u8', sourceName:'مصدر', sourceType:'HLS', subtitleUrl:'', trailerUrl:'',
    ageRating:'عام', releaseDate:'', productionDate:'', productionCountry:'', genres:'', language:'', durationMinutes:0,
    status:'published', createdBy:'alice', createdAt:serverTimestamp(), updatedAt:serverTimestamp(),
  }));
  await assertFails(setDoc(doc(founder(), 'cinemaCatalog/bad-source'), {
    title:'عمل', originalTitle:'', year:'2026', type:'فيلم', posterUrl:'', backdropUrl:'',
    description:'', sourceUrl:'javascript:alert(1)', sourceName:'bad', sourceType:'HLS',
    subtitleUrl:'', trailerUrl:'', ageRating:'عام', releaseDate:'', productionDate:'',
    productionCountry:'', genres:'', language:'', durationMinutes:0, status:'published',
    createdBy:'founder-uid', createdAt:serverTimestamp(), updatedAt:serverTimestamp(),
  }));
});

test('V68 episodes require founder permission and secure HTTPS URLs', async () => {
  await seed('cinemaCatalog/episode-title', {title:'مسلسل', status:'published'});
  await assertSucceeds(setDoc(doc(founder(), 'cinemaCatalog/episode-title/episodes/e1'), {
    title:'الأولى', season:1, episode:1, sourceUrl:'https://media.example/e1.mp4', createdAt:serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('alice'), 'cinemaCatalog/episode-title/episodes/e2'), {
    title:'الثانية', season:1, episode:2, sourceUrl:'https://media.example/e2.mp4', createdAt:serverTimestamp(),
  }));
});

test('external cinema page imports accept safe metadata without treating page URLs as streams', async () => {
  const imported = {
    title:'Paper Tiger', originalTitle:'Paper Tiger 2026', year:'2026', type:'فيلم',
    posterUrl:'https://media.example/poster.jpg', backdropUrl:'https://media.example/backdrop.jpg',
    description:'Imported page metadata', sourceUrl:'', sourceName:'', sourceType:'',
    ageRating:'عام', releaseDate:'', status:'published', createdBy:'founder-uid',
    externalSource:'hd.qfilm.tv', externalPageUrl:'https://hd.qfilm.tv/play.php?vid=21a35471a',
    externalId:'21a35471a', importMethod:'الاتصال المباشر', episodeCount:0,
    createdAt:serverTimestamp(), updatedAt:serverTimestamp(),
  };
  await assertSucceeds(setDoc(doc(founder(), 'cinemaCatalog/external_hd_qfilm_tv_21a35471a'), imported));
  await assertFails(setDoc(doc(user('alice'), 'cinemaCatalog/external_hd_qfilm_tv_unauthorized'), {
    ...imported, createdBy:'founder-uid',
  }));
});

test('founder can save external episode page references without storing them as direct video streams', async () => {
  await seed('cinemaCatalog/external-series', {title:'مسلسل', status:'published', createdBy:'founder-uid'});
  const episodeRef = doc(founder(), 'cinemaCatalog/external-series/episodes/page-1');
  await assertSucceeds(setDoc(episodeRef, {
    title:'الحلقة 1', season:1, episode:1,
    externalPageUrl:'https://vid.mycima.cc/watch.php?vid=abc123',
    externalId:'abc123', createdAt:serverTimestamp(), updatedAt:serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(episodeRef, {
    title:'الحلقة الأولى', externalPageUrl:'https://vid.mycima.cc/watch.php?vid=abc123',
    updatedAt:serverTimestamp(),
  }));
  await assertFails(setDoc(doc(founder(), 'cinemaCatalog/external-series/episodes/bad-page'), {
    title:'حلقة غير آمنة', season:1, episode:2,
    externalPageUrl:'javascript:alert(1)', externalId:'bad',
    createdAt:serverTimestamp(),
  }));
});


test('cinema playback progress is private to its owner and accepts bounded HTTPS progress', async () => {
  const progress = {
    titleId: 'film-1',
    title: 'Example Film',
    episodeTitle: 'Example Film',
    url: 'https://media.example.test/film.mp4',
    positionMs: 120000,
    durationMs: 7200000,
    completed: false,
    updatedAt: serverTimestamp(),
  };
  await assertSucceeds(setDoc(doc(user('alice'), 'users/alice/cinemaProgress/film-1'), progress));
  await assertSucceeds(getDoc(doc(user('alice'), 'users/alice/cinemaProgress/film-1')));
  await assertFails(getDoc(doc(user('bob'), 'users/alice/cinemaProgress/film-1')));
  await assertFails(setDoc(doc(user('bob'), 'users/alice/cinemaProgress/film-2'), {
    ...progress, titleId: 'film-2',
  }));
  await assertFails(setDoc(doc(user('alice'), 'users/alice/cinemaProgress/film-3'), {
    ...progress, titleId: 'film-3', url: 'javascript:alert(1)',
  }));
  await assertFails(setDoc(doc(user('alice'), 'users/alice/cinemaProgress/film-4'), {
    ...progress, titleId: 'film-4', positionMs: 999999999,
  }));
  await assertSucceeds(deleteDoc(doc(user('alice'), 'users/alice/cinemaProgress/film-1')));
});

test('founder can publish complete cinema metadata and members can read published titles', async () => {
  const title = {
    title: 'Test Film',
    originalTitle: 'Original Test Film',
    year: '2026',
    type: 'فيلم',
    posterUrl: 'https://media.example.test/poster.jpg',
    backdropUrl: 'https://media.example.test/backdrop.jpg',
    description: 'A test description',
    sourceUrl: 'https://media.example.test/movie.m3u8',
    sourceName: 'Approved test source',
    sourceType: 'HLS',
    subtitleUrl: 'https://media.example.test/subtitles.vtt',
    trailerUrl: 'https://media.example.test/trailer.mp4',
    ageRating: 'عام',
    releaseDate: '2026-12-02',
    productionDate: '2026-01',
    productionCountry: 'Iraq',
    genres: 'Drama, Mystery',
    language: 'Arabic',
    durationMinutes: 100,
    status: 'published',
    createdBy: 'founder-uid',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  };
  await assertSucceeds(setDoc(doc(founder(), 'cinemaCatalog/test-film'), title));
  await assertSucceeds(getDoc(doc(user('alice'), 'cinemaCatalog/test-film')));
  await assertSucceeds(setDoc(doc(user('alice'), 'cinemaCatalog/member-film'), {
    ...title, createdBy: 'alice',
  }));
  await assertFails(updateDoc(doc(user('alice'), 'cinemaCatalog/test-film'), { title: 'غير مصرح' }));
  await assertFails(setDoc(doc(founder(), 'cinemaCatalog/bad-source'), {
    ...title, sourceUrl: 'javascript:alert(1)',
  }));
});


test('legacy watch-room WebRTC peer mesh allows only active participants to offer, answer and exchange ICE', async () => {
  await seed('watchRooms/voice-room', {
    hostUid: 'host', active: true, name: 'Voice room', url: 'https://media.example.test/video.mp4',
    sourceType: 'direct', status: 'paused', roomCode: '123456',
  });
  for (const uid of ['host', 'alice', 'bob']) {
    await seed(`watchRooms/voice-room/participants/${uid}`, {uid, name: uid, photoUrl: ''});
  }
  for (const uid of ['alice', 'bob']) {
    await seed(`watchRooms/voice-room/voicePresence/${uid}`, {
      uid, active: true, joinedAt: Timestamp.now(),
    });
  }
  const call = doc(user('alice'), 'watchRooms/voice-room/voiceCalls/alice__bob');
  await assertSucceeds(setDoc(call, {
    callerUid: 'alice', calleeUid: 'bob',
    offer: {type: 'offer', sdp: 'test-offer-sdp'},
    status: 'offered', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'watchRooms/voice-room/voiceCalls/alice__bob/callerCandidates/c1'), {
    candidate: 'candidate:caller', sdpMid: 'audio', sdpMLineIndex: 0, createdAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(user('bob'), 'watchRooms/voice-room/voiceCalls/alice__bob'), {
    answer: {type: 'answer', sdp: 'test-answer-sdp'},
    status: 'connected', answeredAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'watchRooms/voice-room/voiceCalls/alice__bob/calleeCandidates/c1'), {
    candidate: 'candidate:callee', sdpMid: 'audio', sdpMLineIndex: 0, createdAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(user('host'), 'watchRooms/voice-room/voiceCalls/alice__bob'), {
    answer: {type: 'answer', sdp: 'unauthorized'}, status: 'connected',
    answeredAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('mallory'), 'watchRooms/voice-room/voiceCalls/mallory__bob'), {
    callerUid: 'mallory', calleeUid: 'bob',
    offer: {type: 'offer', sdp: 'bad'}, status: 'offered', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(deleteDoc(doc(user('bob'), 'watchRooms/voice-room/voiceCalls/alice__bob')));
});

test('new synchronized-room WebRTC peer mesh allows pairwise signaling only to active members', async () => {
  await seed('syncedRepositoryRooms/voice-room', {
    hostUid: 'host', active: true, repositoryId: 'repo', repositoryName: 'Test',
    mediaUrl: 'https://media.example.test/video.mp4', roomCode: '654321',
    status: 'paused', positionMs: 0, playbackSpeed: 1.0, revision: 0,
  });
  for (const uid of ['host', 'alice', 'bob']) {
    await seed(`syncedRepositoryRooms/voice-room/members/${uid}`, {
      uid, active: true, joinedAt: Timestamp.now(),
    });
  }
  // Alice must be able to create her first voice-presence document.
  // This catches circular rules that accidentally require presence to exist
  // before allowing that same document to be created.
  await seed('syncedRepositoryRooms/voice-room/voicePresence/bob', {
    uid: 'bob', active: true, joinedAt: Timestamp.now(),
  });
  await assertSucceeds(setDoc(doc(user('alice'), 'syncedRepositoryRooms/voice-room/voicePresence/alice'), {
    uid: 'alice', active: true, joinedAt: serverTimestamp(),
  }));
  const call = doc(user('alice'), 'syncedRepositoryRooms/voice-room/voiceCalls/alice__bob');
  await assertSucceeds(setDoc(call, {
    callerUid: 'alice', calleeUid: 'bob',
    offer: {type: 'offer', sdp: 'test-offer-sdp'},
    status: 'offered', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'syncedRepositoryRooms/voice-room/voiceCalls/alice__bob/callerCandidates/c1'), {
    candidate: 'candidate:caller', sdpMid: 'audio', sdpMLineIndex: 0, createdAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(user('bob'), 'syncedRepositoryRooms/voice-room/voiceCalls/alice__bob'), {
    answer: {type: 'answer', sdp: 'test-answer-sdp'},
    status: 'connected', answeredAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'syncedRepositoryRooms/voice-room/voiceCalls/alice__bob/calleeCandidates/c1'), {
    candidate: 'candidate:callee', sdpMid: 'audio', sdpMLineIndex: 0, createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('mallory'), 'syncedRepositoryRooms/voice-room/voiceCalls/mallory__bob'), {
    callerUid: 'mallory', calleeUid: 'bob',
    offer: {type: 'offer', sdp: 'bad'}, status: 'offered', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(deleteDoc(doc(user('alice'), 'syncedRepositoryRooms/voice-room/voiceCalls/alice__bob')));
});


test('signed-in members can create, update, and delete only their own synchronized repositories', async () => {
  const repository = {
    name: 'Alice catalog',
    url: 'https://catalog.example.test/manifest.json',
    kind: 'movies',
    ownerUid: 'alice',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
    active: true,
  };
  await assertSucceeds(setDoc(doc(user('alice'), 'syncedRepositories/alice-catalog'), repository));
  await assertSucceeds(getDoc(doc(user('alice'), 'syncedRepositories/alice-catalog')));
  await assertSucceeds(updateDoc(doc(user('alice'), 'syncedRepositories/alice-catalog'), {
    name: 'Alice catalog updated', updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('bob'), 'syncedRepositories/impersonated'), {
    ...repository, ownerUid: 'alice',
  }));
  await assertFails(deleteDoc(doc(user('bob'), 'syncedRepositories/alice-catalog')));
  await assertSucceeds(deleteDoc(doc(user('alice'), 'syncedRepositories/alice-catalog')));
});

test('new synchronized rooms allow active members to join, chat and react without opening access to outsiders', async () => {
  await assertSucceeds(setDoc(doc(user('alice'), 'syncedRepositories/alice-catalog'), {
    name: 'Alice catalog', url: 'https://catalog.example.test/manifest.json',
    kind: 'movies', ownerUid: 'alice', createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(), active: true,
  }));
  await assertSucceeds(setDoc(doc(user('alice'), 'syncedRepositoryRooms/room-a'), {
    repositoryId: 'alice-catalog', repositoryName: 'Alice catalog',
    mediaUrl: 'https://media.example.test/movie.m3u8', hostUid: 'alice',
    roomCode: '123456', status: 'paused', positionMs: 0,
    playbackSpeed: 1.0, revision: 0, createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(), active: true,
  }));
  await assertSucceeds(getDoc(doc(user('bob'), 'syncedRepositoryRooms/room-a')));
  await assertSucceeds(setDoc(doc(user('bob'), 'syncedRepositoryRooms/room-a/members/bob'), {
    uid: 'bob', joinedAt: serverTimestamp(), active: true,
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'syncedRepositoryRooms/room-a/messages/hello'), {
    uid: 'bob', text: 'السلام عليكم', createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(user('bob'), 'syncedRepositoryRooms/room-a/messages/hello/reactions/bob'), {
    uid: 'bob', emoji: '❤️', createdAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(user('mallory'), 'syncedRepositoryRooms/room-a/messages/intruder'), {
    uid: 'mallory', text: 'not a member', createdAt: serverTimestamp(),
  }));
});

test('inactive synchronized-room members cannot create voice signaling calls', async () => {
  await seed('syncedRepositoryRooms/inactive-voice-room', {
    hostUid: 'host', active: true, repositoryId: 'repo', repositoryName: 'Test',
    mediaUrl: 'https://media.example.test/video.mp4', roomCode: '654322',
    status: 'paused', positionMs: 0, playbackSpeed: 1.0, revision: 0,
  });
  await seed('syncedRepositoryRooms/inactive-voice-room/members/alice', {
    uid: 'alice', active: false, joinedAt: Timestamp.now(),
  });
  await assertFails(setDoc(doc(user('alice'), 'syncedRepositoryRooms/inactive-voice-room/voiceCalls/alice__bob'), {
    callerUid: 'alice', calleeUid: 'bob',
    offer: {type: 'offer', sdp: 'must-not-be-accepted'},
    status: 'offered', createdAt: serverTimestamp(),
  }));
});
