import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'native_webrtc_audio_room.dart';
import 'repository_hub.dart';
import 'universal_media_player.dart';
import 'package:xml/xml.dart' as xml;

bool _validMedia(String value) =>
    UniversalMediaLink.classify(value) == MediaLinkKind.direct;

bool _isHttpUrl(String value) => UniversalMediaLink.parse(value) != null;


/// A fully separate repository/room namespace. It deliberately does not use
/// the legacy watchRooms collection or alter the legacy WatchParty flow.
class SyncedRepositoryHubPage extends StatefulWidget {
  const SyncedRepositoryHubPage({super.key});
  @override
  State<SyncedRepositoryHubPage> createState() => _SyncedRepositoryHubPageState();
}

class _SyncedRepositoryHubPageState extends State<SyncedRepositoryHubPage> {
  final _db = FirebaseFirestore.instance;
  final _name = TextEditingController();
  final _url = TextEditingController();
  bool _saving = false;
  RepositoryKind _newRepositoryKind = RepositoryKind.movies;
  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';
  bool get _isFounder => FirebaseAuth.instance.currentUser?.email?.toLowerCase() == 'husinalzerjaoe@gmail.com';

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _addRepository() async {
    final name = _name.text.trim();
    final url = _url.text.trim();
    final uri = Uri.tryParse(url);
    if (name.isEmpty || uri == null || !uri.hasAuthority ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      _notice('اكتب اسم المستودع ورابط HTTP أو HTTPS صحيح');
      return;
    }
    if (_uid.isEmpty) {
      _notice('سجّل الدخول أولاً');
      return;
    }
    setState(() => _saving = true);
    try {
      await _db.collection('syncedRepositories').add({
        'name': name,
        'url': url,
        'kind': _newRepositoryKind.name,
        'ownerUid': _uid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'active': true,
      });
      _name.clear();
      _url.clear();
    } catch (e) {
      _notice('تعذرت إضافة المستودع: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('مستودع مشاهدة متزامنة')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_isFounder) ...[
            const Text('مستودعات مستقلة', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            const Text('أضف مستودعاتك هنا. هذا القسم منفصل عن المستودعات القديمة وغرف المزامنة القديمة.'),
            const SizedBox(height: 14),
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'اسم المستودع', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: _url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'رابط المستودع أو الفهرس', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            DropdownButtonFormField<RepositoryKind>(
              value: _newRepositoryKind,
              decoration: const InputDecoration(labelText: 'نوع المستودع', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: RepositoryKind.movies, child: Text('أفلام ومسلسلات وأنمي')),
                DropdownMenuItem(value: RepositoryKind.manga, child: Text('مانغا ومانهوا وويبتون')),
              ],
              onChanged: (value) => setState(() => _newRepositoryKind = value ?? RepositoryKind.movies),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _saving ? null : _addRepository,
              icon: const Icon(Icons.add),
              label: Text(_saving ? 'جارٍ الحفظ…' : 'إضافة مستودع'),
            ),
            const SizedBox(height: 12),
            ],
            // Joining a room is available to every signed-in member; only
            // repository creation remains founder-only.
            OutlinedButton.icon(
              onPressed: _joinByCode,
              icon: const Icon(Icons.login),
              label: const Text('الانضمام إلى غرفة برمز'),
            ),
            const SizedBox(height: 20),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _db.collection('syncedRepositories').orderBy('createdAt', descending: true).snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) return Text('تعذر تحميل المستودعات: ${snapshot.error}');
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final docs = snapshot.data!.docs;
                if (docs.isEmpty) return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('ماكو مستودعات بعد. أضف أول مستودع من الأعلى.')),
                );
                return Column(children: docs.map((doc) {
                  final data = doc.data();
                  return Card(
                    child: ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.video_library_outlined)),
                      title: Text((data['name'] ?? 'مستودع').toString()),
                      subtitle: Text((data['url'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) async {
                          if (value == 'delete' && data['ownerUid'] == _uid) {
                            await doc.reference.delete();
                          } else if (value == 'room') {
                            _createRoom(doc.id, (data['name'] ?? 'مستودع').toString());
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(value: 'room', child: Text('إنشاء غرفة مشاهدة')),
                          if (data['ownerUid'] == _uid)
                            const PopupMenuItem(value: 'delete', child: Text('حذف المستودع')),
                        ],
                      ),
                      onTap: () => Navigator.push(context, MaterialPageRoute(
                        builder: (_) => SyncedRepositoryCatalogPage(
                          repositoryId: doc.id,
                          repositoryName: (data['name'] ?? 'مستودع').toString(),
                          sourceUrl: (data['url'] ?? '').toString(),
                          kind: data['kind'] == 'manga' ? RepositoryKind.manga : RepositoryKind.movies,
                        ),
                      )),
                    ),
                  );
                }).toList());
              },
            ),
            const SizedBox(height: 20),
            const Text('غرف المشاهدة المباشرة', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _db.collection('syncedRepositoryRooms')
                  .where('active', isEqualTo: true).limit(40).snapshots(),
              builder: (context, rooms) {
                if (rooms.hasError) return Text('تعذر تحميل الغرف المباشرة: ${rooms.error}');
                if (!rooms.hasData) return const LinearProgressIndicator();
                final activeRooms = rooms.data!.docs;
                if (activeRooms.isEmpty) return const Text('ماكو غرف مشاهدة مباشرة حالياً.');
                return Column(children: activeRooms.map((room) {
                  final data = room.data();
                  return Card(child: ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.live_tv_rounded)),
                    title: Text((data['repositoryName'] ?? 'غرفة مشاهدة').toString()),
                    subtitle: Text('رمز: ${data['roomCode'] ?? '—'} • ${data['status'] == 'playing' ? 'يعرض الآن' : 'متوقف'}'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.push(context, MaterialPageRoute(
                      builder: (_) => SyncedRepositoryRoomPage(roomId: room.id),
                    )),
                  ));
                }).toList());
              },
            ),
            const SizedBox(height: 16),
            const Card(child: Padding(
              padding: EdgeInsets.all(14),
              child: Text('المزامنة الجديدة مستقلة عن watchRooms؛ والغرف المباشرة وقائمة المحتوى والدردشة والتفاعلات تعمل ضمن مساحة المستودع المتزامن. الصوت الجماعي مستقل عبر WebRTC بين أعضاء الغرفة، ويحتاج السماح بالمايك واتصالاً مستقراً.'),
            )),
          ],
        ),
      ),
    );
  }

  Future<void> _joinByCode() async {
    final codeController = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('الانضمام إلى غرفة'),
          content: TextField(
            controller: codeController,
            keyboardType: TextInputType.number,
            maxLength: 6,
            decoration: const InputDecoration(labelText: 'رمز الغرفة المكوّن من 6 أرقام'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(context, codeController.text.trim()), child: const Text('بحث')),
          ],
        ),
      ),
    );
    codeController.dispose();
    if (code == null || code.length != 6 || _uid.isEmpty) return;
    try {
      final matches = await _db.collection('syncedRepositoryRooms')
          .where('roomCode', isEqualTo: code)
          .where('active', isEqualTo: true)
          .limit(1).get();
      if (matches.docs.isEmpty) {
        _notice('ما لكيت غرفة فعّالة بهذا الرمز');
        return;
      }
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(
        builder: (_) => SyncedRepositoryRoomPage(roomId: matches.docs.first.id),
      ));
    } catch (e) {
      _notice('تعذر البحث عن الغرفة: $e');
    }
  }

  Future<void> _createRoom(String repositoryId, String repositoryName) async {
    final controller = TextEditingController();
    final media = await showDialog<String>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إنشاء غرفة مشاهدة'),
          content: TextField(controller: controller, keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'رابط فيديو مباشر MP4 أو HLS')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('إنشاء')),
          ],
        ),
      ),
    );
    controller.dispose();
    if (media == null || media.isEmpty || _uid.isEmpty) return;
    final uri = Uri.tryParse(media);
    if (uri == null || !uri.hasAuthority || (uri.scheme != 'https' && uri.scheme != 'http')) {
      _notice('الرابط غير صحيح');
      return;
    }
    try {
      final ref = await _db.collection('syncedRepositoryRooms').add({
        'repositoryId': repositoryId,
        'repositoryName': repositoryName,
        'mediaUrl': media,
        'hostUid': _uid,
        'roomCode': _roomCode(),
        'status': 'paused',
        'positionMs': 0,
        'playbackSpeed': 1.0,
        'revision': 0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'active': true,
      });
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => SyncedRepositoryRoomPage(roomId: ref.id)));
    } catch (e) {
      _notice('تعذر إنشاء الغرفة: $e');
    }
  }

  String _roomCode() {
    final n = DateTime.now().microsecondsSinceEpoch;
    return (100000 + (n % 900000)).toString();
  }
}


class SyncedRepositoryCatalogPage extends StatefulWidget {
  const SyncedRepositoryCatalogPage({
    super.key,
    required this.repositoryId,
    required this.repositoryName,
    required this.sourceUrl,
    this.kind = RepositoryKind.movies,
  });
  final String repositoryId;
  final String repositoryName;
  final String sourceUrl;
  final RepositoryKind kind;
  @override
  State<SyncedRepositoryCatalogPage> createState() => _SyncedRepositoryCatalogPageState();
}

class _SyncedRepositoryCatalogPageState extends State<SyncedRepositoryCatalogPage> {
  late Future<List<Map<String, dynamic>>> _catalog;
  final TextEditingController _search = TextEditingController();
  final List<Map<String, dynamic>> _extraItems = [];
  Timer? _searchTimer;
  int _catalogOffset = 0;
  bool _hasMore = false;
  bool _loadingMore = false;

  @override
  void dispose() {
    _searchTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _catalog = _loadCatalog();
  }

  RepositorySource get _source => RepositorySource(
    id: widget.repositoryId,
    name: widget.repositoryName,
    url: widget.sourceUrl,
    kind: widget.kind,
  );

  Map<String, dynamic> _mapRepoItem(RepoItem item) => <String, dynamic>{
    'title': item.title,
    'description': item.description,
    'streamUrl': item.streamUrl,
    'pageUrl': item.pageUrl,
    'poster': item.poster,
    'category': item.category,
    'mediaType': item.mediaType,
    'language': item.language,
    'tags': item.tags,
    'streamApiUrl': item.streamApiUrl,
    'chapters': item.chapters.map((chapter) => {
      'title': chapter.title,
      'url': chapter.url,
      'pages': chapter.pages,
      'streamApiUrl': chapter.streamApiUrl,
    }).toList(),
  };

  Future<List<Map<String, dynamic>>> _loadCatalog({String query = ''}) async {
    _catalogOffset = 0;
    _extraItems.clear();
    final parsed = await RepositoryStore.fetch(_source, searchQuery: query);
    _catalogOffset = parsed.length;
    _hasMore = parsed.length >= 40;
    return parsed.map(_mapRepoItem).toList();
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final parsed = await RepositoryStore.fetch(
        _source,
        skip: _catalogOffset,
        searchQuery: _search.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _extraItems.addAll(parsed.map(_mapRepoItem));
        _catalogOffset += parsed.length;
        _hasMore = parsed.length >= 40;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تحميل المزيد: $e')),
      );
    }
  }

  void _onCatalogSearch(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      setState(() {
        _extraItems.clear();
        _catalog = _loadCatalog(query: value.trim());
      });
    });
  }

  Future<String> _resolveCatalogStream(Map<String, dynamic> item) async {
    final direct = (item['streamUrl'] ?? '').toString();
    if (_validMedia(direct)) return direct;
    final api = (item['streamApiUrl'] ?? '').toString();
    if (_isHttpUrl(api)) {
      try {
        final response = await http.get(Uri.parse(api), headers: const {
          'Accept': 'application/json, */*',
          'User-Agent': 'LoveVerse-SyncedCatalog/1.0',
        }).timeout(const Duration(seconds: 20));
        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = jsonDecode(response.body);
          final streams = decoded is Map
              ? (decoded['streams'] ?? decoded['data']?['streams'])
              : null;
          if (streams is List) {
            for (final stream in streams.whereType<Map>()) {
              final candidate = (stream['url'] ?? stream['streamUrl'] ?? '').toString();
              if (_validMedia(candidate)) return candidate;
            }
          }
        }
      } catch (_) {
        // Fall through to the provider's page parser.
      }
    }
    final page = (item['pageUrl'] ?? '').toString();
    if (_validMedia(page)) return page;
    if (_isHttpUrl(page)) {
      final parsed = await RepositoryStore.fetch(RepositorySource(
        id: widget.repositoryId,
        name: widget.repositoryName,
        url: page,
        kind: widget.kind,
      ));
      for (final candidate in parsed) {
        if (_validMedia(candidate.streamUrl)) return candidate.streamUrl;
      }
    }
    return '';
  }

  String _favoriteId(Map<String, dynamic> item) =>
      sha256.convert(utf8.encode('${item['title'] ?? ''}|${item['pageUrl'] ?? item['streamUrl'] ?? ''}')).toString();

  CollectionReference<Map<String, dynamic>> _favoriteItems() =>
      FirebaseFirestore.instance
          .collection('syncedRepositories').doc(widget.repositoryId)
          .collection('favorites').doc(FirebaseAuth.instance.currentUser?.uid ?? '')
          .collection('items');

  void _showFavorites() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * 0.7,
            child: Column(children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('المفضلة', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ),
              Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _favoriteItems().orderBy('savedAt', descending: true).snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) return Center(child: Text('تعذر تحميل المفضلة: ${snapshot.error}'));
                  if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                  if (snapshot.data!.docs.isEmpty) return const Center(child: Text('ما عندك عناصر محفوظة بعد.'));
                  return ListView(children: snapshot.data!.docs.map((doc) {
                    final item = doc.data();
                    return ListTile(
                      leading: const Icon(Icons.favorite, color: Colors.pinkAccent),
                      title: Text((item['title'] ?? 'عنصر').toString()),
                      subtitle: Text((item['pageUrl'] ?? item['streamUrl'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        tooltip: 'إزالة من المفضلة',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => doc.reference.delete(),
                      ),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _startRoom(item);
                      },
                    );
                  }).toList());
                },
              )),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleFavorite(Map<String, dynamic> item) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    final ref = _favoriteItems().doc(_favoriteId(item));
    try {
      final current = await ref.get();
      if (current.exists) {
        await ref.delete();
      } else {
        await ref.set({
          'title': (item['title'] ?? '').toString(),
          'pageUrl': (item['pageUrl'] ?? '').toString(),
          'streamUrl': (item['streamUrl'] ?? '').toString(),
          'streamApiUrl': (item['streamApiUrl'] ?? '').toString(),
          'poster': (item['poster'] ?? '').toString(),
          'savedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر حفظ المفضلة: $e')),
      );
    }
  }

  Future<void> _startRoom(Map<String, dynamic> item) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    try {
      final url = await _resolveCatalogStream(item);
      if (!_validMedia(url)) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('المزوّد لم يُرجع رابط تشغيل مباشر. افتح صفحة المصدر أو أضف محلّل المزوّد.'),
        ));
        return;
      }
      final code = (100000 + (DateTime.now().microsecondsSinceEpoch % 900000)).toString();
      final ref = await FirebaseFirestore.instance.collection('syncedRepositoryRooms').add({
        'repositoryId': widget.repositoryId,
        'repositoryName': widget.repositoryName,
        'mediaUrl': url,
        'hostUid': uid,
        'roomCode': code,
        'status': 'paused',
        'positionMs': 0,
        'playbackSpeed': 1.0,
        'revision': 0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'active': true,
      });
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(
        builder: (_) => SyncedRepositoryRoomPage(roomId: ref.id),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('تعذر إنشاء الغرفة: $e'),
      ));
    }
  }

  Future<List<Map<String, dynamic>>> _loadMangaDexChapters(String titleUrl) async {
    final uri = Uri.tryParse(titleUrl);
    if (uri == null || uri.host.toLowerCase() != 'mangadex.org') return [];
    final parts = uri.pathSegments;
    final index = parts.indexOf('title');
    if (index < 0 || index + 1 >= parts.length) return [];
    final mangaId = parts[index + 1];
    final url = Uri.parse('https://api.mangadex.org/chapter').replace(query:
      'manga=${Uri.encodeQueryComponent(mangaId)}'
      '&translatedLanguage%5B%5D=en&translatedLanguage%5B%5D=ar'
      '&limit=100&order%5Bchapter%5D=asc&includes%5B%5D=scanlation_group');
    final response = await http.get(url, headers: const {
      'Accept': 'application/json',
      'User-Agent': 'LoveVerseReader/1.0',
    }).timeout(const Duration(seconds: 25));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('MangaDex HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    final rows = decoded is Map && decoded['data'] is List
        ? (decoded['data'] as List).whereType<Map>()
        : const <Map>[];
    return rows.map((row) {
      final id = (row['id'] ?? '').toString();
      final attrs = row['attributes'] is Map ? row['attributes'] as Map : const {};
      final chapter = (attrs['chapter'] ?? '').toString();
      final volume = (attrs['volume'] ?? '').toString();
      final language = (attrs['translatedLanguage'] ?? '').toString();
      final title = (attrs['title'] ?? '').toString();
      final label = [
        if (volume.isNotEmpty) 'مجلد $volume',
        if (chapter.isNotEmpty) 'فصل $chapter',
        if (title.isNotEmpty) title,
        if (language.isNotEmpty) language.toUpperCase(),
      ].join(' • ');
      return <String, dynamic>{
        'id': id,
        'title': label.isEmpty ? 'فصل مانغا' : label,
        'url': 'https://mangadex.org/chapter/$id',
      };
    }).where((row) => (row['id'] as String).isNotEmpty).toList();
  }

  Future<List<String>> _loadMangaDexPages(String chapterId) async {
    final response = await http.get(
      Uri.parse('https://api.mangadex.org/at-home/server/${Uri.encodeComponent(chapterId)}'),
      headers: const {'Accept': 'application/json', 'User-Agent': 'LoveVerseReader/1.0'},
    ).timeout(const Duration(seconds: 25));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('تعذر جلب صفحات الفصل: HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    if (decoded is! Map || decoded['baseUrl'] is! String ||
        decoded['chapter'] is! Map) throw Exception('استجابة صفحات MangaDex غير مكتملة');
    final chapter = decoded['chapter'] as Map;
    final hash = (chapter['hash'] ?? '').toString();
    final files = chapter['data'] is List ? chapter['data'] as List : const [];
    if (hash.isEmpty || files.isEmpty) throw Exception('هذا الفصل لا يحتوي صفحات متاحة');
    final base = (decoded['baseUrl'] as String).replaceAll(RegExp(r'/+$'), '');
    return files.map((file) => '$base/data/${Uri.encodeComponent(hash)}/${Uri.encodeComponent(file.toString())}').toList();
  }

  Future<void> _showChapters(Map<String, dynamic> item) async {
    var chapters = (item['chapters'] is List ? item['chapters'] as List : const [])
        .whereType<Map>().map((value) => Map<String, dynamic>.from(value)).toList();
    if (chapters.isEmpty && widget.kind == RepositoryKind.manga) {
      final page = (item['pageUrl'] ?? '').toString();
      try {
        chapters = await _loadMangaDexChapters(page);
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تحميل فصول المانغا: $e')),
        );
        return;
      }
    }
    if (chapters.isEmpty || !mounted) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('هذا العنصر لا يحتوي قائمة حلقات أو فصول قابلة للقراءة.'),
      ));
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * 0.72,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('${widget.kind == RepositoryKind.manga ? 'فصول القراءة' : 'الحلقات والفصول'} • ${chapters.length}',
                    style: Theme.of(sheetContext).textTheme.titleLarge),
              ),
              Expanded(child: ListView.builder(
                itemCount: chapters.length,
                itemBuilder: (context, index) {
                  final chapter = chapters[index];
                  final url = (chapter['url'] ?? '').toString();
                  final title = (chapter['title'] ?? 'الحلقة ${index + 1}').toString();
                  return ListTile(
                    leading: Icon(widget.kind == RepositoryKind.manga ? Icons.menu_book : Icons.play_circle_outline),
                    title: Text(title),
                    subtitle: Text(url, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () async {
                      Navigator.pop(sheetContext);
                      var pages = (chapter['pages'] is List ? chapter['pages'] as List : const [])
                          .map((value) => value.toString()).where(_isHttpUrl).toList();
                      if (widget.kind == RepositoryKind.manga && pages.isEmpty &&
                          (chapter['id'] ?? '').toString().isNotEmpty) {
                        try {
                          pages = await _loadMangaDexPages(chapter['id'].toString());
                        } catch (e) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('تعذر فتح الفصل من MangaDex: $e')),
                          );
                        }
                      }
                      // Generic manga repositories often expose chapter HTML pages
                      // instead of a prebuilt image list; reuse the existing parser.
                      if (widget.kind == RepositoryKind.manga && pages.isEmpty && _isHttpUrl(url)) {
                        try {
                          pages = await RepositoryStore.fetchChapterPages(url);
                        } catch (e) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('تعذر استخراج صور الفصل: $e')),
                          );
                        }
                      }
                      if (widget.kind == RepositoryKind.manga && pages.isNotEmpty) {
                        if (!mounted) return;
                        Navigator.push(context, MaterialPageRoute(
                          builder: (_) => _MangaChapterReaderPage(
                            title: '${item['title'] ?? ''} • $title',
                            pages: pages,
                          ),
                        ));
                        return;
                      }
                      final selected = <String, dynamic>{
                        ...item,
                        'title': '${item['title'] ?? ''} • $title',
                        'streamUrl': url,
                        'streamApiUrl': (chapter['streamApiUrl'] ?? item['streamApiUrl'] ?? '').toString(),
                        'pageUrl': url,
                      };
                      if (_validMedia(url)) {
                        _startRoom(selected);
                      } else {
                        _openPage(selected);
                      }
                    },
                  );
                },
              )),
            ]),
          ),
        ),
      ),
    );
  }

  void _openPage(Map<String, dynamic> item) {
    final pageUrl = (item['pageUrl'] ?? '').toString();
    if (!_isHttpUrl(pageUrl)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('ماكو صفحة مصدر صالحة لهذا العنصر.'),
      ));
      return;
    }
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => UniversalMediaPlayerPage(
        initialUrl: pageUrl,
        title: (item['title'] ?? 'تصفح المصدر').toString(),
        forceWeb: true,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.repositoryName), actions: [IconButton(tooltip: 'المفضلة', onPressed: _showFavorites, icon: const Icon(Icons.favorite_border)), IconButton(tooltip: 'تحديث الفهرس', onPressed: () => setState(() => _catalog = _loadCatalog()), icon: const Icon(Icons.refresh))]),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: _catalog,
          builder: (context, snapshot) {
            if (snapshot.hasError) return Center(child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text('تعذر قراءة الفهرس: ${snapshot.error}\n\nيدعم هذا المحمّل JSON وOPDS 2 وAtom OPDS وRSS/Media RSS، مع صفحات متعددة وبحث داخل النتائج. دعم HTML ومحلّلات مزوّدين خاصين ما زال يحتاج إضافات منفصلة.'),
            ));
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final allItems = <Map<String, dynamic>>[...snapshot.data!, ..._extraItems];
            final query = _search.text.trim().toLowerCase();
            final items = allItems.where((item) => query.isEmpty ||
                '${item['title'] ?? ''} ${item['description'] ?? ''}'.toLowerCase().contains(query)).toList();
            return ListView(
              padding: const EdgeInsets.all(12),
              children: [
                TextField(controller: _search, onChanged: _onCatalogSearch, decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'ابحث داخل المستودع', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                if (allItems.isEmpty) const Center(child: Text('الفهرس فارغ')),
                if (items.isEmpty && allItems.isNotEmpty) const Center(child: Text('ماكو نتائج مطابقة')),
                ...items.map((item) {
                return Card(child: ListTile(
                  leading: CircleAvatar(child: Icon(widget.kind == RepositoryKind.manga ? Icons.menu_book_rounded : Icons.movie_outlined)),
                  title: Text((item['title'] ?? '').toString()),
                  subtitle: Text(
                    '${(item['description'] ?? '').toString()}'
                    '${(item['chapters'] is List && (item['chapters'] as List).isNotEmpty) ? ' • ${(item['chapters'] as List).length} حلقة/فصل' : ''}',
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: Wrap(spacing: 2, children: [
                    if (widget.kind == RepositoryKind.manga || (item['chapters'] is List && (item['chapters'] as List).isNotEmpty))
                      IconButton(
                        tooltip: widget.kind == RepositoryKind.manga ? 'قراءة الفصول' : 'عرض الحلقات والفصول',
                        icon: const Icon(Icons.list_alt),
                        onPressed: () => _showChapters(item),
                      ),
                    if ((item['pageUrl'] ?? '').toString().isNotEmpty)
                      IconButton(
                        tooltip: 'فتح صفحة المصدر',
                        icon: const Icon(Icons.open_in_browser),
                        onPressed: () => _openPage(item),
                      ),
                    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream: _favoriteItems().doc(_favoriteId(item)).snapshots(),
                      builder: (context, favorite) => IconButton(
                        tooltip: favorite.data?.exists == true ? 'إزالة من المفضلة' : 'حفظ بالمفضلة',
                        icon: Icon(favorite.data?.exists == true ? Icons.favorite : Icons.favorite_border),
                        onPressed: () => _toggleFavorite(item),
                      ),
                    ),
                    if (widget.kind == RepositoryKind.movies) IconButton(
                      tooltip: 'إنشاء غرفة مشاهدة',
                      icon: const Icon(Icons.groups_rounded),
                      onPressed: () => _startRoom(item),
                    ),
                  ]),
                  onTap: () {
                    if (widget.kind == RepositoryKind.manga || (item['chapters'] is List && (item['chapters'] as List).isNotEmpty)) {
                      _showChapters(item);
                    } else if (_validMedia((item['streamUrl'] ?? '').toString())) {
                      _startRoom(item);
                    } else {
                      _openPage(item);
                    }
                  },
                ));
                }),
                if (_hasMore || _loadingMore)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Center(child: OutlinedButton.icon(
                      onPressed: _loadingMore ? null : _loadMore,
                      icon: _loadingMore
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.expand_more),
                      label: Text(_loadingMore ? 'جاري التحميل…' : 'تحميل المزيد'),
                    )),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class SyncedRepositoryRoomPage extends StatefulWidget {
  const SyncedRepositoryRoomPage({super.key, required this.roomId});
  final String roomId;
  @override
  State<SyncedRepositoryRoomPage> createState() => _SyncedRepositoryRoomPageState();
}

class _SyncedRepositoryRoomPageState extends State<SyncedRepositoryRoomPage> {
  final _db = FirebaseFirestore.instance;
  final _chat = TextEditingController();
  VideoPlayerController? _player;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _roomSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _memberSub;
  Timer? _syncTimer;
  DocumentSnapshot<Map<String, dynamic>>? _lastRoomSnapshot;
  bool _host = false;
  bool _applyingRemote = false;
  bool _joined = false;
  String? _error;
  String _roomCode = '';
  String _mediaUrl = '';
  String _roomName = '';
  String _hostUid = '';
  List<MapEntry<String, Uri>> _qualities = [];
  String _qualityLabel = 'تلقائي';
  List<_RoomSubtitleCue> _subtitleCues = [];
  String _subtitleLabel = '';
  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';
  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  DocumentReference<Map<String, dynamic>> get _room =>
      _db.collection('syncedRepositoryRooms').doc(widget.roomId);

  @override
  void initState() {
    super.initState();
    _join();
  }

  Future<void> _join() async {
    try {
      final snap = await _room.get();
      if (!snap.exists) throw StateError('الغرفة غير موجودة');
      final data = snap.data()!;
      _hostUid = (data['hostUid'] ?? '').toString();
      _host = _hostUid == _uid;
      _roomCode = (data['roomCode'] ?? '').toString();
      _mediaUrl = (data['mediaUrl'] ?? '').toString();
      _roomName = (data['repositoryName'] ?? 'غرفة مشاهدة').toString();
      await _room.collection('members').doc(_uid).set({
        'uid': _uid, 'joinedAt': FieldValue.serverTimestamp(), 'active': true,
      }, SetOptions(merge: true));
      _player = VideoPlayerController.networkUrl(Uri.parse(_mediaUrl));
      await _player!.initialize();
      _qualities = await _fetchRoomQualities(Uri.parse(_mediaUrl));
      _player!.addListener(_onLocalPlayerChanged);
      _roomSub = _room.snapshots().listen(_applyRoomState);
      _memberSub = _room.collection('members').where('active', isEqualTo: true).snapshots().listen((_) {
        if (mounted) setState(() {});
      });
      _syncTimer = Timer.periodic(Duration(seconds: _host ? 10 : 2), (_) {
        if (_host && _player != null && _player!.value.isInitialized) {
          _publish(status: _player!.value.isPlaying ? 'playing' : 'paused',
              position: _player!.value.position);
        } else if (_lastRoomSnapshot != null) {
          _applyRoomState(_lastRoomSnapshot!);
        }
      });
      if (mounted) setState(() => _joined = true);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر دخول الغرفة: $e');
    }
  }

  void _onLocalPlayerChanged() {
    if (mounted) setState(() {});
  }

  Future<List<MapEntry<String, Uri>>> _fetchRoomQualities(Uri master) async {
    final isHls = master.path.toLowerCase().endsWith('.m3u8');
    final isDash = master.path.toLowerCase().endsWith('.mpd');
    if (!isHls && !isDash) return [];
    try {
      final response = await http.get(master, headers: const {'Accept': '*/*'})
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) return [];
      if (isDash) return UniversalDashQualityParser.parse(response.body, master);
      final lines = response.body.split(RegExp(r'\r?\n'));
      final result = <MapEntry<String, Uri>>[];
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
        final info = line.substring('#EXT-X-STREAM-INF:'.length);
        final next = lines.skip(i + 1).map((v) => v.trim())
            .firstWhere((v) => v.isNotEmpty && !v.startsWith('#'), orElse: () => '');
        if (next.isEmpty) continue;
        final height = RegExp(r'RESOLUTION=\d+x(\d+)', caseSensitive: false).firstMatch(info)?.group(1);
        final bandwidth = RegExp(r'BANDWIDTH=(\d+)', caseSensitive: false).firstMatch(info)?.group(1);
        final label = height != null ? '${height}p' :
            bandwidth != null ? '${(int.parse(bandwidth) / 1000).round()} kbps' : 'جودة متاحة';
        result.add(MapEntry(label, master.resolve(next)));
      }
      return result;
    } catch (_) { return []; }
  }

  Future<void> _chooseRoomQuality() async {
    final master = Uri.tryParse(_mediaUrl);
    if (master == null ||
        (!master.path.toLowerCase().endsWith('.m3u8') &&
         !master.path.toLowerCase().endsWith('.mpd'))) {
      _notice('اختيار الجودة يحتاج رابط HLS بصيغة m3u8 أو DASH بصيغة mpd');
      return;
    }
    final selected = await showModalBottomSheet<MapEntry<String, Uri>?>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('جودة المشاهدة على جهازك')),
          ListTile(leading: const Icon(Icons.auto_awesome), title: const Text('تلقائي / الأصلية'),
            onTap: () => Navigator.pop(sheet, MapEntry('تلقائي', master))),
          ..._qualities.map((q) => ListTile(
            leading: const Icon(Icons.hd),
            title: Text(q.key),
            onTap: () => Navigator.pop(sheet, q),
          )),
        ])),
      ),
    );
    if (selected == null || _player == null) return;
    final old = _player!;
    final position = old.value.position;
    final playing = old.value.isPlaying;
    final speed = old.value.playbackSpeed;
    await old.pause();
    final replacement = VideoPlayerController.networkUrl(selected.value);
    try {
      await replacement.initialize().timeout(const Duration(seconds: 40));
      await replacement.setPlaybackSpeed(speed);
      await replacement.seekTo(position);
      if (playing) await replacement.play();
      old.removeListener(_onLocalPlayerChanged);
      _player = replacement;
      replacement.addListener(_onLocalPlayerChanged);
      _qualityLabel = selected.key;
      await old.dispose();
      if (mounted) setState(() {});
    } catch (e) {
      await replacement.dispose();
      if (playing) await old.play();
      _notice('تعذر تغيير الجودة: $e');
    }
  }

  Future<void> _loadRoomSubtitle() async {
    final input = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (dialog) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة ترجمة خارجية'),
          content: TextField(
            controller: input,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'رابط SRT أو VTT'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialog, input.text.trim()), child: const Text('تحميل')),
          ],
        ),
      ),
    );
    input.dispose();
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority || !['http', 'https'].contains(uri.scheme)) {
      _notice('رابط الترجمة غير صالح');
      return;
    }
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final body = utf8.decode(response.bodyBytes, allowMalformed: true)
          .replaceFirst('\uFEFF', '').replaceAll('\r', '');
      final cues = <_RoomSubtitleCue>[];
      final blocks = body.split(RegExp(r'\n\s*\n'));
      final timePattern = RegExp(r'(\d{2}):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2})[,.](\d{3})');
      Duration parseTime(Match m, int offset) => Duration(
        hours: int.parse(m.group(offset)!),
        minutes: int.parse(m.group(offset + 1)!),
        seconds: int.parse(m.group(offset + 2)!),
        milliseconds: int.parse(m.group(offset + 3)!),
      );
      for (final block in blocks) {
        final lines = block.split('\n');
        final timeIndex = lines.indexWhere((line) => timePattern.hasMatch(line));
        if (timeIndex < 0) continue;
        final match = timePattern.firstMatch(lines[timeIndex])!;
        final text = lines.skip(timeIndex + 1).join(' ')
            .replaceAll(RegExp(r'<[^>]*>'), '').replaceAll(r'\N', ' ').trim();
        if (text.isNotEmpty) cues.add(_RoomSubtitleCue(
          parseTime(match, 1), parseTime(match, 5), text));
      }
      if (cues.isEmpty) throw Exception('لم أجد توقيتات ترجمة صالحة داخل الملف');
      if (!mounted) return;
      setState(() { _subtitleCues = cues; _subtitleLabel = uri.pathSegments.isEmpty ? 'ترجمة خارجية' : uri.pathSegments.last; });
      _notice('تم تحميل الترجمة: ${cues.length} سطر');
    } catch (e) {
      _notice('تعذر تحميل الترجمة: $e');
    }
  }

  String _activeRoomSubtitle() {
    final position = _player?.value.position ?? Duration.zero;
    for (final cue in _subtitleCues) {
      if (position >= cue.start && position <= cue.end) return cue.text;
    }
    return '';
  }

  Future<void> _applyRoomState(DocumentSnapshot<Map<String, dynamic>> snapshot) async {
    _lastRoomSnapshot = snapshot;
    final data = snapshot.data();
    if (data == null) return;
    final nextMediaUrl = (data['mediaUrl'] ?? '').toString();
    if (nextMediaUrl.isNotEmpty && nextMediaUrl != _mediaUrl) {
      _mediaUrl = nextMediaUrl;
      final previous = _player;
      if (previous != null) {
        previous.removeListener(_onLocalPlayerChanged);
        await previous.dispose();
      }
      final replacement = VideoPlayerController.networkUrl(Uri.parse(_mediaUrl));
      _player = replacement;
      _qualityLabel = 'تلقائي';
      _qualities = await _fetchRoomQualities(Uri.parse(_mediaUrl));
      await replacement.initialize();
      replacement.addListener(_onLocalPlayerChanged);
      if (mounted) setState(() {});
    }
    if (_player == null || !_player!.value.isInitialized) return;
    _applyingRemote = true;
    try {
      var targetMs = (data['positionMs'] as num?)?.toInt() ?? 0;
      if (data['status'] == 'playing' && data['updatedAt'] is Timestamp) {
        final elapsed = DateTime.now().difference((data['updatedAt'] as Timestamp).toDate()).inMilliseconds;
        if (elapsed > 0 && elapsed < 60000) targetMs += elapsed;
      }
      final target = Duration(milliseconds: targetMs);
      final current = _player!.value.position;
      if ((current - target).inMilliseconds.abs() > 1200) await _player!.seekTo(target);
      final speed = (data['playbackSpeed'] as num?)?.toDouble() ?? 1.0;
      if ((_player!.value.playbackSpeed - speed).abs() > 0.01) {
        await _player!.setPlaybackSpeed(speed.clamp(0.5, 2.0));
      }
      if (data['status'] == 'playing' && !_player!.value.isPlaying) {
        await _player!.play();
      } else if (data['status'] != 'playing' && _player!.value.isPlaying) {
        await _player!.pause();
      }
    } catch (_) {
      // A later room snapshot retries synchronization after transient player errors.
    } finally {
      _applyingRemote = false;
    }
  }

  Future<void> _publish({String? status, Duration? position, double? speed}) async {
    if (!_host || _player == null) return;
    try {
      await _room.update({
        if (status != null) 'status': status,
        if (position != null) 'positionMs': position.inMilliseconds,
        if (speed != null) 'playbackSpeed': speed,
        'revision': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'انقطع الاتصال بالمزامنة: $e');
    }
  }

  Future<void> _toggleReaction(DocumentReference<Map<String, dynamic>> message, String emoji) async {
    final reaction = message.collection('reactions').doc(_uid);
    try {
      final current = await reaction.get();
      if (current.exists && current.data()?['emoji'] == emoji) {
        await reaction.delete();
      } else {
        await reaction.set({
          'uid': _uid,
          'emoji': emoji,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      _notice('تعذر إرسال التفاعل: $e');
    }
  }

  Future<void> _sendChat() async {
    final text = _chat.text.trim();
    if (text.isEmpty || _uid.isEmpty) return;
    _chat.clear();
    try {
      await _room.collection('messages').add({
        'uid': _uid,
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      if (mounted) {
        _chat.text = text;
        _notice('تعذر إرسال الرسالة: $e');
      }
    }
  }

  Future<void> _addQueueItem() async {
    final titleController = TextEditingController();
    final urlController = TextEditingController();
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة إلى قائمة المشاهدة'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: titleController, decoration: const InputDecoration(labelText: 'اسم الفيلم أو الحلقة')),
            TextField(controller: urlController, keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'رابط MP4 أو HLS')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, {
              'title': titleController.text.trim(), 'url': urlController.text.trim(),
            }), child: const Text('إضافة')),
          ],
        ),
      ),
    );
    titleController.dispose();
    urlController.dispose();
    if (result == null) return;
    final title = result['title'] ?? '';
    final url = result['url'] ?? '';
    final uri = Uri.tryParse(url);
    if (title.isEmpty || uri == null || !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      _notice('تحقق من اسم المحتوى والرابط');
      return;
    }
    try {
      await _room.collection('queue').add({
        'title': title, 'url': url, 'addedBy': _uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      _notice('تعذرت إضافة العنصر للقائمة: $e');
    }
  }

  Future<void> _removeQueueItem(DocumentReference<Map<String, dynamic>> item) async {
    if (!_host) return;
    try {
      await item.delete();
    } catch (e) {
      _notice('تعذر حذف العنصر من القائمة: $e');
    }
  }

  Future<void> _openFullscreen() async {
    final player = _player;
    if (player == null || !player.value.isInitialized) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _SyncedRoomFullscreenPage(
        controller: player,
        isHost: _host,
        onSeek: (position) => _publish(
          position: position,
          status: player.value.isPlaying ? 'playing' : 'paused',
        ),
        onSpeed: (speed) => _publish(speed: speed),
      ),
    ));
  }

  Future<void> _closeRoom() async {
    if (!_host) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إنهاء غرفة المشاهدة؟'),
          content: const Text('سيتم إغلاق الغرفة ومنع الانضمام الجديد إليها.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إنهاء الغرفة')),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      await _room.update({
        'active': false,
        'status': 'paused',
        'updatedAt': FieldValue.serverTimestamp(),
        'revision': FieldValue.increment(1),
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _notice('تعذر إنهاء الغرفة: $e');
    }
  }

  Future<void> _playQueueItem(QueryDocumentSnapshot<Map<String, dynamic>> item) async {
    if (!_host) return;
    try {
      await _room.update({
        'mediaUrl': item.data()['url'],
        'status': 'paused',
        'positionMs': 0,
        'playbackSpeed': 1.0,
        'revision': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await item.reference.delete();
    } catch (e) {
      _notice('تعذر تشغيل العنصر من القائمة: $e');
    }
  }



  @override
  void dispose() {
    _roomSub?.cancel();
    _memberSub?.cancel();
    _syncTimer?.cancel();
    _player?.removeListener(_onLocalPlayerChanged);
    _player?.dispose();
    _chat.dispose();
    if (_joined && _uid.isNotEmpty) {
      _room.collection('members').doc(_uid).set({'active': false, 'leftAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Scaffold(appBar: AppBar(title: const Text('غرفة مشاهدة')), body: Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(_error!))));
    if (!_joined || _player == null || !_player!.value.isInitialized) {
      return Scaffold(appBar: AppBar(title: const Text('غرفة مشاهدة')), body: const Center(child: CircularProgressIndicator()));
    }
    final player = _player!;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(_roomName), actions: [
          IconButton(tooltip: 'ملء الشاشة', onPressed: _openFullscreen, icon: const Icon(Icons.fullscreen_rounded)),
          IconButton(tooltip: 'اتصال صوتي مستقل', onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => NativeWebRtcAudioRoomPage(roomId: widget.roomId))), icon: const Icon(Icons.headset_mic_rounded)),
          IconButton(tooltip: 'نسخ رمز الغرفة', onPressed: () => Clipboard.setData(ClipboardData(text: _roomCode)), icon: const Icon(Icons.vpn_key)),
          if (_host) IconButton(tooltip: 'إنهاء الغرفة', onPressed: _closeRoom, icon: const Icon(Icons.stop_circle_outlined)),
        ]),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          AspectRatio(
            aspectRatio: player.value.aspectRatio == 0 ? 16 / 9 : player.value.aspectRatio,
            child: Stack(fit: StackFit.expand, children: [
              VideoPlayer(player),
              if (_activeRoomSubtitle().isNotEmpty)
                Positioned(left: 12, right: 12, bottom: 18,
                  child: IgnorePointer(child: DecoratedBox(
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.78), borderRadius: BorderRadius.circular(8)),
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      child: Text(_activeRoomSubtitle(), textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600))),
                  )),
                ),
            ]),
          ),
          Wrap(alignment: WrapAlignment.center, spacing: 10, children: [
            OutlinedButton.icon(onPressed: _chooseRoomQuality,
              icon: const Icon(Icons.hd), label: Text(_qualityLabel)),
            OutlinedButton.icon(onPressed: _loadRoomSubtitle,
              icon: const Icon(Icons.subtitles), label: Text(_subtitleLabel.isEmpty ? 'إضافة ترجمة' : _subtitleLabel)),
            if (_subtitleCues.isNotEmpty)
              TextButton.icon(onPressed: () => setState(() { _subtitleCues = []; _subtitleLabel = ''; }),
                icon: const Icon(Icons.subtitles_off), label: const Text('إيقاف الترجمة')),
          ]),
          if (_host)
            Slider(
              min: 0,
              max: player.value.duration.inMilliseconds.clamp(1, 2147483647).toDouble(),
              value: player.value.position.inMilliseconds.clamp(0, player.value.duration.inMilliseconds.clamp(1, 2147483647)).toDouble(),
              onChanged: (value) => player.seekTo(Duration(milliseconds: value.round())),
              onChangeEnd: (value) => _publish(position: Duration(milliseconds: value.round()), status: player.value.isPlaying ? 'playing' : 'paused'),
            )
          else
            VideoProgressIndicator(player, allowScrubbing: false, padding: const EdgeInsets.symmetric(vertical: 10)),
          if (_host) Wrap(alignment: WrapAlignment.center, spacing: 12, children: [
            PopupMenuButton<double>(
              tooltip: 'سرعة المشاهدة المتزامنة',
              onSelected: (value) async {
                await player.setPlaybackSpeed(value);
                await _publish(speed: value);
              },
              itemBuilder: (_) => [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                  .map((value) => PopupMenuItem(value: value, child: Text('${value}x')))
                  .toList(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('${player.value.playbackSpeed}x'),
              ),
            ),
            IconButton(onPressed: () async { await player.seekTo(player.value.position - const Duration(seconds: 10)); await _publish(position: player.value.position); }, icon: const Icon(Icons.replay_10)),
            IconButton(tooltip: 'رجوع 30 ثانية', onPressed: () async { await player.seekTo(player.value.position - const Duration(seconds: 30)); await _publish(position: player.value.position); }, icon: const Icon(Icons.replay_30)),
            IconButton(onPressed: () async {
              if (player.value.isPlaying) { await player.pause(); await _publish(status: 'paused', position: player.value.position); }
              else { await player.play(); await _publish(status: 'playing', position: player.value.position); }
              if (mounted) setState(() {});
            }, icon: Icon(player.value.isPlaying ? Icons.pause_circle : Icons.play_circle)),
            IconButton(onPressed: () async { await player.seekTo(player.value.position + const Duration(seconds: 10)); await _publish(position: player.value.position); }, icon: const Icon(Icons.forward_10)),
            IconButton(tooltip: 'تقديم 30 ثانية', onPressed: () async { await player.seekTo(player.value.position + const Duration(seconds: 30)); await _publish(position: player.value.position); }, icon: const Icon(Icons.forward_30)),
          ]),
          if (!_host) const Text('التحكم بالمشاهدة للمضيف، والتشغيل يتزامن تلقائياً مع الغرفة.'),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text('رمز الغرفة: $_roomCode', style: const TextStyle(fontWeight: FontWeight.bold))),
            IconButton(tooltip: 'نسخ الرمز', onPressed: () => Clipboard.setData(ClipboardData(text: _roomCode)), icon: const Icon(Icons.copy)),
          ]),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _room.collection('members').where('active', isEqualTo: true).snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return Text('تعذر تحميل الأعضاء: ${snap.error}');
              if (!snap.hasData) return const LinearProgressIndicator();
              final members = snap.data!.docs;
              return ExpansionTile(
                leading: const Icon(Icons.people_alt_outlined),
                title: Text('الأعضاء المتصلون (${members.length})'),
                children: members.map((member) {
                  final uid = member.id;
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.account_circle_outlined),
                    title: Text(uid == _uid ? 'أنت' : 'عضو ${uid.length > 8 ? uid.substring(0, 8) : uid}'),
                    subtitle: Text(uid == _hostUid ? 'المضيف' : 'مشاهد'),
                    trailing: _host && uid != _uid ? IconButton(
                      tooltip: 'إزالة العضو من الغرفة',
                      icon: const Icon(Icons.person_remove_alt_1),
                      onPressed: () async {
                        try {
                          // Remove voice presence first so peers close the audio
                          // connection before the room membership is revoked.
                          await _room.collection('voicePresence').doc(uid).delete();
                          await member.reference.delete();
                        } catch (e) { _notice('تعذرت إزالة العضو: $e'); }
                      },
                    ) : null,
                  );
                }).toList(),
              );
            },
          ),
          const Divider(),
          Row(children: [
            const Expanded(child: Text('قائمة المشاهدة المشتركة', style: TextStyle(fontWeight: FontWeight.bold))),
            TextButton.icon(onPressed: _addQueueItem, icon: const Icon(Icons.add), label: const Text('إضافة')),
          ]),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _room.collection('queue').orderBy('createdAt').snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return Text('تعذر تحميل قائمة المشاهدة: ${snap.error}');
              if (!snap.hasData) return const LinearProgressIndicator();
              if (snap.data!.docs.isEmpty) return const Text('القائمة فارغة حالياً.');
              return Column(children: snap.data!.docs.map((item) => ListTile(
                dense: true,
                leading: const Icon(Icons.queue_play_next),
                title: Text((item.data()['title'] ?? 'محتوى').toString()),
                subtitle: Text((item.data()['url'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: _host ? Wrap(spacing: 0, children: [
                  IconButton(tooltip: 'تشغيل للجميع', icon: const Icon(Icons.play_circle_fill), onPressed: () => _playQueueItem(item)),
                  IconButton(tooltip: 'حذف من القائمة', icon: const Icon(Icons.delete_outline), onPressed: () => _removeQueueItem(item.reference)),
                ]) : null,
              )).toList());
            },
          ),
          const Divider(),
          const Text('دردشة الغرفة', style: TextStyle(fontWeight: FontWeight.bold)),
          SizedBox(height: 180, child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _room.collection('messages').orderBy('createdAt').limitToLast(100).snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return Text('تعذر تحميل الدردشة: ${snap.error}');
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              return ListView(children: snap.data!.docs.map((d) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: d.reference.collection('reactions').snapshots(),
                builder: (context, reactions) {
                  final values = reactions.data?.docs ?? const [];
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ListTile(
                      dense: true,
                      title: Text((d.data()['text'] ?? '').toString()),
                      subtitle: Text(d.data()['uid'] == _uid ? 'أنت' : 'عضو'),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 14, bottom: 6),
                      child: Wrap(spacing: 4, children: ['👍', '❤️', '😂', '🔥'].map((emoji) {
                        final count = values.where((item) => item.data()['emoji'] == emoji).length;
                        final mine = values.any((item) => item.id == _uid && item.data()['emoji'] == emoji);
                        return TextButton(
                          onPressed: () => _toggleReaction(d.reference, emoji),
                          child: Text('$emoji $count', style: TextStyle(fontWeight: mine ? FontWeight.bold : FontWeight.normal)),
                        );
                      }).toList()),
                    ),
                    const Divider(height: 1),
                  ]);
                },
              )).toList());
            },
          )),
          Row(children: [
            Expanded(child: TextField(controller: _chat, decoration: const InputDecoration(hintText: 'اكتب رسالة…'))),
            IconButton(onPressed: _sendChat, icon: const Icon(Icons.send)),
          ]),
        ]),
      ),
    );
  }
}


class _MangaChapterReaderPage extends StatefulWidget {
  const _MangaChapterReaderPage({required this.title, required this.pages});
  final String title;
  final List<String> pages;
  @override
  State<_MangaChapterReaderPage> createState() => _MangaChapterReaderPageState();
}

class _MangaChapterReaderPageState extends State<_MangaChapterReaderPage> {
  final PageController _controller = PageController();
  int _index = 0;
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: [
        Center(child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('${_index + 1} / ${widget.pages.length}'),
        )),
      ]),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.pages.length,
        onPageChanged: (value) => setState(() => _index = value),
        itemBuilder: (context, index) => InteractiveViewer(
          minScale: 0.8, maxScale: 4,
          child: Center(child: Image.network(
            widget.pages[index],
            fit: BoxFit.contain,
            loadingBuilder: (context, child, progress) => progress == null
                ? child
                : const Center(child: CircularProgressIndicator()),
            errorBuilder: (context, error, stack) => const Center(
              child: Text('تعذر تحميل صفحة الفصل من المصدر'),
            ),
          )),
        ),
      ),
    ),
  );
}


class _RoomSubtitleCue {
  const _RoomSubtitleCue(this.start, this.end, this.text);
  final Duration start;
  final Duration end;
  final String text;
}


/// Immersive local fullscreen view for the new synchronized-repository room.
/// It reuses the room controller, so no second decoder or playback clock is
/// created and the existing room synchronization remains authoritative.
class _SyncedRoomFullscreenPage extends StatefulWidget {
  const _SyncedRoomFullscreenPage({
    required this.controller,
    required this.isHost,
    required this.onSeek,
    required this.onSpeed,
  });
  final VideoPlayerController controller;
  final bool isHost;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onSpeed;

  @override
  State<_SyncedRoomFullscreenPage> createState() => _SyncedRoomFullscreenPageState();
}

class _SyncedRoomFullscreenPageState extends State<_SyncedRoomFullscreenPage> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.controller.value;
    final durationMs = value.duration.inMilliseconds.clamp(1, 2147483647);
    final positionMs = value.position.inMilliseconds.clamp(0, durationMs);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(child: AspectRatio(
              aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
              child: VideoPlayer(widget.controller),
            )),
            Positioned(
              top: 8, right: 8,
              child: IconButton.filledTonal(
                tooltip: 'إغلاق ملء الشاشة',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.fullscreen_exit),
              ),
            ),
            if (widget.isHost)
              Positioned(
                left: 12, right: 12, bottom: 12,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Slider(
                    min: 0,
                    max: durationMs.toDouble(),
                    value: positionMs.toDouble(),
                    onChanged: (v) => widget.controller.seekTo(Duration(milliseconds: v.round())),
                    onChangeEnd: (v) => widget.onSeek(Duration(milliseconds: v.round())),
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'رجوع 30 ثانية',
                        onPressed: () async {
                          final next = value.position - const Duration(seconds: 30);
                          await widget.controller.seekTo(next < Duration.zero ? Duration.zero : next);
                          widget.onSeek(widget.controller.value.position);
                        },
                        icon: const Icon(Icons.replay_30),
                      ),
                      IconButton.filled(
                        onPressed: () async {
                          if (widget.controller.value.isPlaying) {
                            await widget.controller.pause();
                          } else {
                            await widget.controller.play();
                          }
                          if (mounted) setState(() {});
                        },
                        icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'تقديم 30 ثانية',
                        onPressed: () async {
                          final next = value.position + const Duration(seconds: 30);
                          final end = value.duration;
                          await widget.controller.seekTo(next > end ? end : next);
                          widget.onSeek(widget.controller.value.position);
                        },
                        icon: const Icon(Icons.forward_30),
                      ),
                      PopupMenuButton<double>(
                        tooltip: 'سرعة التشغيل',
                        onSelected: (speed) async {
                          await widget.controller.setPlaybackSpeed(speed);
                          widget.onSpeed(speed);
                          if (mounted) setState(() {});
                        },
                        itemBuilder: (_) => [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                            .map((speed) => PopupMenuItem(value: speed, child: Text('${speed}x')))
                            .toList(),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text('${value.playbackSpeed}x', style: const TextStyle(color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}

