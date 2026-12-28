import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'universal_media_player.dart';
import 'watch_party.dart';

/// Independent media-library utilities inspired by common open-source
/// workflows in Jellyfin, Kodi and VLC. No upstream source code is copied.
class OpenMediaEntry {
  const OpenMediaEntry({
    required this.title,
    required this.url,
    this.category = 'عام',
    this.kind = 'unknown',
    this.favorite = false,
    this.watchLater = false,
    this.lastOpened = 0,
  });

  final String title;
  final String url;
  final String category;
  final String kind;
  final bool favorite;
  final bool watchLater;
  final int lastOpened;

  OpenMediaEntry copyWith({
    String? title,
    String? category,
    String? kind,
    bool? favorite,
    bool? watchLater,
    int? lastOpened,
  }) => OpenMediaEntry(
    title: title ?? this.title,
    url: url,
    category: category ?? this.category,
    kind: kind ?? this.kind,
    favorite: favorite ?? this.favorite,
    watchLater: watchLater ?? this.watchLater,
    lastOpened: lastOpened ?? this.lastOpened,
  );

  Map<String, dynamic> toJson() => {
    'title': title, 'url': url, 'category': category, 'kind': kind,
    'favorite': favorite, 'watchLater': watchLater, 'lastOpened': lastOpened,
  };

  factory OpenMediaEntry.fromJson(Map<String, dynamic> value) => OpenMediaEntry(
    title: (value['title'] ?? 'بدون عنوان').toString(),
    url: (value['url'] ?? '').toString(),
    category: (value['category'] ?? 'عام').toString(),
    kind: (value['kind'] ?? 'unknown').toString(),
    favorite: value['favorite'] == true,
    watchLater: value['watchLater'] == true,
    lastOpened: (value['lastOpened'] as num?)?.toInt() ?? 0,
  );
}

class OpenMediaToolsPage extends StatefulWidget {
  const OpenMediaToolsPage({super.key});

  static List<OpenMediaEntry> parseM3u(String text) {
    final lines = const LineSplitter().convert(text);
    final result = <OpenMediaEntry>[];
    var title = '';
    var category = 'عام';
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF')) {
        final comma = line.lastIndexOf(',');
        title = comma >= 0 ? line.substring(comma + 1).trim() : 'قناة / فيديو';
        final group = RegExp(r'group-title="([^"]+)"').firstMatch(line);
        category = group?.group(1) ?? 'عام';
        continue;
      }
      if (line.startsWith('#')) continue;
      final uri = Uri.tryParse(line);
      if (uri == null || !uri.hasAuthority ||
          (uri.scheme != 'http' && uri.scheme != 'https')) continue;
      result.add(OpenMediaEntry(
        title: title.isEmpty ? uri.host : title,
        url: line,
        category: category,
        kind: _kindFor(line),
      ));
      title = '';
      category = 'عام';
    }
    return result;
  }

  static String _kindFor(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.m3u8')) return 'HLS';
    if (path.endsWith('.mpd')) return 'DASH';
    if (RegExp(r'\.(mp4|mkv|webm|mov|ts)$').hasMatch(path)) return 'فيديو مباشر';
    if (RegExp(r'\.(mp3|m4a|aac|ogg|flac)$').hasMatch(path)) return 'صوت';
    return 'صفحة / رابط';
  }

  static List<String> parseHlsVariants(String text) {
    final lines = const LineSplitter().convert(text);
    final variants = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
      final resolution = RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(line)?.group(1);
      final bandwidth = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line)?.group(1);
      final label = resolution != null ? resolution + 'p' :
          (bandwidth != null ? (int.parse(bandwidth) ~/ 1000).toString() + ' kbps' : 'جودة متاحة');
      if (i + 1 < lines.length && lines[i + 1].trim().isNotEmpty &&
          !lines[i + 1].trim().startsWith('#')) {
        variants.add(label + '|' + lines[i + 1].trim());
      }
    }
    return variants;
  }

  @override
  State<OpenMediaToolsPage> createState() => _OpenMediaToolsPageState();
}

class _OpenMediaToolsPageState extends State<OpenMediaToolsPage> {
  static const _storageKey = 'open_media_tools_library_v1';
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final List<OpenMediaEntry> _entries = [];
  String _filter = 'الكل';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _entries.addAll(decoded.whereType<Map>().map(
            (e) => OpenMediaEntry.fromJson(Map<String, dynamic>.from(e)),
          ));
        }
      }
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(_entries.map((e) => e.toJson()).toList()));
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Future<String?> _ask(String title, {String hint = '', String initial = ''}) async {
    final controller = TextEditingController(text: initial);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          maxLines: 7,
          decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: const Text('تأكيد')),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  Future<void> _addEntries(List<OpenMediaEntry> incoming) async {
    var added = 0;
    for (final item in incoming) {
      if (!_entries.any((e) => e.url == item.url)) {
        _entries.add(item);
        added++;
      }
    }
    await _save();
    if (mounted) setState(() {});
    _message('تمت إضافة ' + added.toString() + ' عنصر');
  }

  Future<void> _importM3uUrl() async {
    final url = await _ask('استيراد قائمة M3U من رابط', hint: 'https://example.com/list.m3u');
    if (url == null || url.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      final response = await http.get(Uri.parse(url.trim())).timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) throw Exception('HTTP ' + response.statusCode.toString());
      await _addEntries(OpenMediaToolsPage.parseM3u(utf8.decode(response.bodyBytes, allowMalformed: true)));
    } catch (error) {
      _message('تعذر استيراد القائمة: ' + error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importM3uFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: ['m3u', 'm3u8', 'txt'], withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final bytes = picked.files.first.bytes;
    if (bytes == null) { _message('تعذر قراءة الملف'); return; }
    await _addEntries(OpenMediaToolsPage.parseM3u(utf8.decode(bytes, allowMalformed: true)));
  }

  Future<void> _pasteMany() async {
    final raw = await _ask('إضافة روابط متعددة', hint: 'ضع كل رابط بسطر مستقل');
    if (raw == null) return;
    final items = <OpenMediaEntry>[];
    for (final line in const LineSplitter().convert(raw)) {
      final url = line.trim();
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasAuthority || (uri.scheme != 'http' && uri.scheme != 'https')) continue;
      items.add(OpenMediaEntry(title: uri.host, url: url, kind: OpenMediaToolsPage._kindFor(url)));
    }
    await _addEntries(items);
  }

  Future<void> _importJson() async {
    final raw = await _ask('استيراد نسخة JSON', hint: 'الصق محتوى النسخة الاحتياطية');
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) throw const FormatException('صيغة غير صحيحة');
      await _addEntries(decoded.whereType<Map>().map((e) => OpenMediaEntry.fromJson(Map<String, dynamic>.from(e))).toList());
    } catch (error) {
      _message('ملف النسخة غير صالح: ' + error.toString());
    }
  }

  Future<void> _exportJson() async {
    await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(_entries.map((e) => e.toJson()).toList())));
    _message('تم نسخ النسخة الاحتياطية JSON');
  }

  Future<void> _exportM3u() async {
    final out = StringBuffer('#EXTM3U\n');
    for (final e in _entries) {
      out.writeln('#EXTINF:-1 group-title="' + e.category.replaceAll('"', '') + '",' + e.title.replaceAll('\n', ' '));
      out.writeln(e.url);
    }
    await Clipboard.setData(ClipboardData(text: out.toString()));
    _message('تم نسخ قائمة M3U');
  }

  Future<void> _testSource() async {
    final raw = await _ask('فحص رابط المصدر', hint: 'https://example.com/video.m3u8');
    if (raw == null) return;
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasAuthority || (uri.scheme != 'http' && uri.scheme != 'https')) {
      _message('الرابط غير صالح'); return;
    }
    setState(() => _busy = true);
    final watch = Stopwatch()..start();
    try {
      final response = await http.get(uri, headers: {'Range': 'bytes=0-1023'})
          .timeout(const Duration(seconds: 15));
      watch.stop();
      _message('HTTP ' + response.statusCode.toString() + ' • ' + watch.elapsedMilliseconds.toString() + 'ms • ' + OpenMediaToolsPage._kindFor(raw));
    } catch (error) {
      _message('فشل الاتصال: ' + error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _inspectHls() async {
    final raw = await _ask('تحليل جودات HLS', hint: 'رابط ملف master.m3u8');
    if (raw == null) return;
    setState(() => _busy = true);
    try {
      final response = await http.get(Uri.parse(raw.trim())).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) throw Exception('HTTP ' + response.statusCode.toString());
      final variants = OpenMediaToolsPage.parseHlsVariants(utf8.decode(response.bodyBytes, allowMalformed: true));
      if (!mounted) return;
      showDialog<void>(context: context, builder: (c) => AlertDialog(
        title: const Text('الجودات الموجودة'),
        content: SizedBox(width: double.maxFinite, child: variants.isEmpty
          ? const Text('لم يتم العثور على جودات متعددة في هذا الملف')
          : ListView(shrinkWrap: true, children: variants.map((v) => ListTile(
              dense: true, title: Text(v.split('|').first), subtitle: Text(v.split('|').last, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () async { await Clipboard.setData(ClipboardData(text: Uri.parse(raw.trim()).resolve(v.split('|').last).toString())); if (c.mounted) Navigator.pop(c); _message('تم نسخ رابط الجودة'); },
            )).toList())),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('إغلاق'))],
      ));
    } catch (error) {
      _message('تعذر تحليل الملف: ' + error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _subtitlePreview() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom, allowedExtensions: ['srt', 'vtt', 'ass', 'ssa', 'txt'], withData: true,
    );
    if (picked == null || picked.files.isEmpty || picked.files.first.bytes == null) return;
    final text = utf8.decode(picked.files.first.bytes!, allowMalformed: true);
    if (!mounted) return;
    showDialog<void>(context: context, builder: (c) => AlertDialog(
      title: Text(picked.files.first.name),
      content: SizedBox(width: double.maxFinite, height: 360, child: SingleChildScrollView(child: SelectableText(text))),
      actions: [
        TextButton(onPressed: () async { await Clipboard.setData(ClipboardData(text: text)); if (c.mounted) Navigator.pop(c); _message('تم نسخ الترجمة'); }, child: const Text('نسخ')),
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('إغلاق')),
      ],
    ));
  }

  Future<void> _deduplicate() async {
    final seen = <String>{};
    final before = _entries.length;
    _entries.removeWhere((e) => !seen.add(e.url.trim().toLowerCase()));
    await _save();
    if (mounted) setState(() {});
    _message('تم حذف ' + (before - _entries.length).toString() + ' رابط مكرر');
  }

  Future<void> _toggleFlag(OpenMediaEntry entry, {required bool favorite}) async {
    final index = _entries.indexOf(entry);
    if (index < 0) return;
    _entries[index] = entry.copyWith(
      favorite: favorite ? !entry.favorite : entry.favorite,
      watchLater: favorite ? entry.watchLater : !entry.watchLater,
    );
    await _save();
    if (mounted) setState(() {});
  }

  Future<void> _play(OpenMediaEntry entry, {bool sync = false}) async {
    final index = _entries.indexOf(entry);
    if (index >= 0) {
      _entries[index] = entry.copyWith(lastOpened: DateTime.now().millisecondsSinceEpoch);
      await _save();
    }
    if (!mounted) return;
    final page = sync
      ? WatchPartyLobbyPage(initialUrl: entry.url, initialName: entry.title, cinemaMode: true, forceDirect: true)
      : UniversalMediaPlayerPage(initialUrl: entry.url, title: entry.title);
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() {});
  }

  Future<void> _rename(OpenMediaEntry entry) async {
    final name = await _ask('تعديل اسم العنصر', initial: entry.title);
    if (name == null || name.trim().isEmpty) return;
    final index = _entries.indexOf(entry);
    if (index < 0) return;
    _entries[index] = entry.copyWith(title: name.trim());
    await _save();
    if (mounted) setState(() {});
  }

  Future<void> _chooseCategory() async {
    final categories = _entries.map((e) => e.category).toSet().toList()..sort();
    if (categories.isEmpty) { _message('لا توجد تصنيفات بعد'); return; }
    final selected = await showDialog<String>(context: context, builder: (c) => AlertDialog(
      title: const Text('اختر التصنيف'),
      content: SizedBox(width: double.maxFinite, child: ListView(shrinkWrap: true, children: categories.map((v) => ListTile(title: Text(v), onTap: () => Navigator.pop(c, v))).toList())),
    ));
    if (selected != null && mounted) setState(() => _filter = selected);
  }

  List<OpenMediaEntry> get _visible {
    final q = _search.text.trim().toLowerCase();
    return _entries.where((e) {
      final mode = _filter == 'المفضلة' ? e.favorite :
          _filter == 'للمشاهدة لاحقاً' ? e.watchLater :
          _filter == 'آخر ما شاهدت' ? e.lastOpened > 0 :
          _filter == 'الكل' ? true : e.category == _filter;
      return mode && (q.isEmpty || e.title.toLowerCase().contains(q) ||
          e.url.toLowerCase().contains(q) || e.category.toLowerCase().contains(q));
    }).toList()..sort((a, b) => b.lastOpened.compareTo(a.lastOpened));
  }

  Widget _tool(String title, IconData icon, VoidCallback action, {Color color = const Color(0xFF8B78FF)}) {
    return SizedBox(width: 164, child: Card(
      color: const Color(0xFF1A2038),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _busy ? null : action,
        child: Padding(padding: const EdgeInsets.all(12), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: color, size: 25),
            const SizedBox(height: 8),
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
          ],
        )),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      backgroundColor: const Color(0xFF101426),
      appBar: AppBar(title: const Text('مختبر المكتبة المفتوحة'), backgroundColor: const Color(0xFF171D33)),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        const Text('أدوات مستوحاة من تجارب Jellyfin وKodi وVLC — إضافات مستقلة داخل تطبيقك.', style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 12),
        if (_busy) const LinearProgressIndicator(),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _tool('استيراد M3U من رابط', Icons.link, _importM3uUrl),
          _tool('استيراد ملف M3U', Icons.playlist_add, _importM3uFile),
          _tool('إضافة روابط جماعية', Icons.playlist_add_check, _pasteMany),
          _tool('تصدير قائمة M3U', Icons.ios_share, _exportM3u),
          _tool('نسخة احتياطية JSON', Icons.backup, _exportJson),
          _tool('استعادة JSON', Icons.restore, _importJson),
          _tool('فحص المصدر والسرعة', Icons.speed, _testSource, color: Colors.tealAccent),
          _tool('اكتشاف جودات HLS', Icons.high_quality, _inspectHls, color: Colors.tealAccent),
          _tool('حذف الروابط المكررة', Icons.content_cut, _deduplicate, color: Colors.orangeAccent),
          _tool('قراءة ملف ترجمة', Icons.subtitles, _subtitlePreview),
          _tool('عرض الكل', Icons.video_library, () => setState(() => _filter = 'الكل')),
          _tool('المفضلة', Icons.favorite, () => setState(() => _filter = 'المفضلة'), color: Colors.pinkAccent),
          _tool('شاهد لاحقاً', Icons.watch_later, () => setState(() => _filter = 'للمشاهدة لاحقاً')),
          _tool('سجل المشاهدة', Icons.history, () => setState(() => _filter = 'آخر ما شاهدت')),
          _tool('تنظيم حسب التصنيف', Icons.category, _chooseCategory),
          _tool('بحث داخل المكتبة', Icons.search, () => _searchFocus.requestFocus()),
        ]),
        const SizedBox(height: 16),
        TextField(
          controller: _search,
          focusNode: _searchFocus,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'ابحث بالاسم أو الرابط أو التصنيف',
            hintStyle: const TextStyle(color: Colors.white54),
            prefixIcon: const Icon(Icons.search),
            filled: true, fillColor: const Color(0xFF1A2038),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 7, children: ['الكل', 'المفضلة', 'للمشاهدة لاحقاً', 'آخر ما شاهدت'].map((v) =>
          ChoiceChip(label: Text(v), selected: _filter == v, onSelected: (_) => setState(() => _filter = v))).toList()),
        const SizedBox(height: 8),
        Text('عناصر المكتبة: ' + _entries.length.toString() + ' • المعروض: ' + visible.length.toString(),
          style: const TextStyle(color: Colors.white70)),
        if (visible.isEmpty)
          const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('أضف قائمة M3U أو روابطك الخاصة للبدء', style: TextStyle(color: Colors.white60))))
        else
          ...visible.map((entry) => Card(
            color: const Color(0xFF1A2038),
            child: ListTile(
              leading: Icon(entry.kind == 'صوت' ? Icons.audiotrack : Icons.play_circle_fill, color: const Color(0xFF8B78FF)),
              title: Text(entry.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              subtitle: Text(entry.category + ' • ' + entry.kind + '\n' + entry.url,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60)),
              isThreeLine: true,
              trailing: PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'favorite') _toggleFlag(entry, favorite: true);
                  if (v == 'later') _toggleFlag(entry, favorite: false);
                  if (v == 'rename') _rename(entry);
                  if (v == 'copy') Clipboard.setData(ClipboardData(text: entry.url));
                  if (v == 'play') _play(entry);
                  if (v == 'sync') _play(entry, sync: true);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'favorite', child: Text(entry.favorite ? 'إزالة من المفضلة' : 'إضافة للمفضلة')),
                  PopupMenuItem(value: 'later', child: Text(entry.watchLater ? 'إزالة من شاهد لاحقاً' : 'شاهد لاحقاً')),
                  const PopupMenuItem(value: 'rename', child: Text('تعديل الاسم')),
                  const PopupMenuItem(value: 'copy', child: Text('نسخ الرابط')),
                  const PopupMenuItem(value: 'play', child: Text('تشغيل بالمشغل الشامل')),
                  const PopupMenuItem(value: 'sync', child: Text('فتح بغرفة مشاهدة متزامنة')),
                ],
              ),
              onTap: () => _play(entry),
            ),
          )),
      ]),
    ));
  }
}
