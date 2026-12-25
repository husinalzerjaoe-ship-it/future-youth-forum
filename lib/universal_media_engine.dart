import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

/// Shared source registry for phone and TV media workflows.
/// Stores user-entered playlist endpoints and parsed stream candidates.
class MediaSourceEntry {
  const MediaSourceEntry({required this.id, required this.name, required this.url,
    required this.kind, required this.itemCount, required this.updatedAt,
    this.status = 'unknown', this.latencyMs, this.error = ''});
  final String id, name, url, kind, status, error;
  final int itemCount;
  final int? latencyMs;
  final DateTime updatedAt;
  Map<String, dynamic> toJson() => {'id':id,'name':name,'url':url,'kind':kind,
    'itemCount':itemCount,'updatedAt':updatedAt.toIso8601String(),'status':status,
    'latencyMs':latencyMs,'error':error};
  factory MediaSourceEntry.fromJson(Map<String,dynamic> j) => MediaSourceEntry(
    id: j['id']?.toString() ?? '', name:j['name']?.toString() ?? 'مصدر',
    url:j['url']?.toString() ?? '', kind:j['kind']?.toString() ?? 'playlist',
    itemCount:(j['itemCount'] as num?)?.toInt() ?? 0,
    updatedAt:DateTime.tryParse(j['updatedAt']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
    status:j['status']?.toString() ?? 'unknown',
    latencyMs:(j['latencyMs'] as num?)?.toInt(), error:j['error']?.toString() ?? '');
}

class MediaStreamCandidate {
  const MediaStreamCandidate({required this.title, required this.url, required this.group,
    required this.sourceName, required this.sourceUrl, this.logo = ''});
  final String title, url, group, sourceName, sourceUrl, logo;
}

class UniversalMediaHubPage extends StatefulWidget {
  const UniversalMediaHubPage({super.key, this.tvMode = false});
  final bool tvMode;
  @override State<UniversalMediaHubPage> createState() => _UniversalMediaHubPageState();
}

class _UniversalMediaHubPageState extends State<UniversalMediaHubPage> {
  static const _storageKey = 'alfredo_universal_media_sources_v1';
  static const _itemsKey = 'alfredo_universal_media_items_v1';
  final List<MediaSourceEntry> _sources = [];
  final List<MediaStreamCandidate> _items = [];
  final _url = TextEditingController();
  final _name = TextEditingController();
  bool _loading = true, _busy = false;
  String _query = '', _filter = 'الكل';

  @override void initState() { super.initState(); _load(); }
  @override void dispose() { _url.dispose(); _name.dispose(); super.dispose(); }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _sources.addAll(decoded.whereType<Map>().map((e) => MediaSourceEntry.fromJson(Map<String,dynamic>.from(e))));
        }
      }
      final savedItems = prefs.getString(_itemsKey);
      if (savedItems != null) {
        final decodedItems = jsonDecode(savedItems);
        if (decodedItems is List) {
          _items.addAll(decodedItems.whereType<Map>().map((e) => MediaStreamCandidate(
            title:e['title']?.toString() ?? 'عنصر', url:e['url']?.toString() ?? '',
            group:e['group']?.toString() ?? 'عام', sourceName:e['sourceName']?.toString() ?? '',
            sourceUrl:e['sourceUrl']?.toString() ?? '', logo:e['logo']?.toString() ?? ''))
            .where((e) => e.url.isNotEmpty));
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(_sources.map((e) => e.toJson()).toList()));
    await prefs.setString(_itemsKey, jsonEncode(_items.map((e) => {'title':e.title,'url':e.url,
      'group':e.group,'sourceName':e.sourceName,'sourceUrl':e.sourceUrl,'logo':e.logo}).toList()));
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  String _sourceId(String url) => base64Url.encode(utf8.encode(url)).replaceAll('=', '');

  Future<void> _loadCachedPlaylist(MediaSourceEntry source) async {
    // Source metadata is persistent. Playlist items are refreshed on demand to avoid
    // retaining large catalog payloads in preferences.
  }

  Future<void> _addSource() async {
    final uri = Uri.tryParse(_url.text.trim());
    if (uri == null || !{'http','https'}.contains(uri.scheme) || uri.host.isEmpty) {
      _message('أدخل رابط مصدر HTTP أو HTTPS صحيح.'); return;
    }
    setState(() => _busy = true);
    try {
      final response = await http.get(uri, headers: const {'Accept':'application/x-mpegURL, text/plain, application/json, */*'})
        .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) throw Exception('HTTP ${response.statusCode}');
      if (response.bodyBytes.length > 64 * 1024 * 1024) throw Exception('حجم القائمة يتجاوز 64 ميغابايت.');
      final body = utf8.decode(response.bodyBytes, allowMalformed: true);
      final sourceName = _name.text.trim().isEmpty ? uri.host : _name.text.trim();
      final parsed = _looksLikeHlsStream(body) ? <MediaStreamCandidate>[
        MediaStreamCandidate(title:sourceName,url:uri.toString(),group:'بث مباشر',sourceName:sourceName,sourceUrl:uri.toString())
      ] : _parsePlaylist(body, uri, sourceName);
      if (parsed.isEmpty) throw Exception('لم يتم العثور على روابط بث صالحة في القائمة.');
      final name = _name.text.trim().isEmpty ? uri.host : _name.text.trim();
      final id = _sourceId(uri.toString());
      final entry = MediaSourceEntry(id:id,name:name,url:uri.toString(),kind:'M3U / M3U8',
        itemCount:parsed.length,updatedAt:DateTime.now(),status:'online');
      _sources.removeWhere((s) => s.id == id);
      _sources.insert(0, entry);
      _items.removeWhere((item) => item.sourceUrl == uri.toString());
      _items.addAll(parsed);
      await _save();
      _url.clear(); _name.clear();
      _message('تمت إضافة $name مع ${parsed.length} عنصر.');
    } catch (e) { _message('تعذرت إضافة المصدر: $e'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  bool _looksLikeHlsStream(String body) => body.contains('#EXT-X-TARGETDURATION') || body.contains('#EXT-X-STREAM-INF') || body.contains('#EXT-X-MEDIA-SEQUENCE');

  List<MediaStreamCandidate> _parsePlaylist(String text, Uri base, String sourceName) {
    final result = <MediaStreamCandidate>[];
    String title = '', group = 'عام', logo = '';
    final attr = RegExp(r'''([A-Za-z0-9_-]+)\s*=\s*["']([^"']*)["']''');
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#EXTINF')) {
        final comma = line.indexOf(',');
        final head = comma < 0 ? line : line.substring(0, comma);
        final values = <String,String>{};
        for (final match in attr.allMatches(head)) {
          values[match.group(1)!.toLowerCase()] = match.group(2)!;
        }
        title = comma >= 0 ? line.substring(comma + 1).trim() : (values['tvg-name'] ?? '');
        if (title.isEmpty) title = values['tvg-id'] ?? 'عنصر بث';
        group = values['group-title'] ?? 'عام';
        logo = values['tvg-logo'] ?? '';
        continue;
      }
      if (line.startsWith('#')) continue;
      final candidate = Uri.tryParse(line);
      if (candidate == null) continue;
      final resolved = candidate.hasScheme ? candidate : base.resolveUri(candidate);
      if (!{'http','https'}.contains(resolved.scheme) || resolved.host.isEmpty) continue;
      result.add(MediaStreamCandidate(title:title.isEmpty ? resolved.host : title,
        url:resolved.toString(),group:group,sourceName:sourceName,sourceUrl:base.toString(),logo:logo));
      title = ''; group = 'عام'; logo = '';
    }
    return result;
  }

  Future<void> _importFile() async {
    try {
      final picked = await FilePicker.platform.pickFiles(type:FileType.custom,
        allowedExtensions:['m3u','m3u8','txt'],withData:true);
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.first;
      final bytes = file.bytes;
      if (bytes == null) throw Exception('تعذر قراءة الملف.');
      if (bytes.length > 64 * 1024 * 1024) throw Exception('الملف أكبر من 64 ميغابايت.');
      final name = file.name;
      final parsed = _parsePlaylist(utf8.decode(bytes,allowMalformed:true),
        Uri.parse('https://local-import.invalid/'),name);
      if (parsed.isEmpty) throw Exception('الملف لا يحتوي روابط صالحة.');
      final id = _sourceId('file:$name');
      _sources.removeWhere((s)=>s.id==id);
      _sources.insert(0,MediaSourceEntry(id:id,name:name,url:'file:$name',kind:'ملف M3U',
        itemCount:parsed.length,updatedAt:DateTime.now(),status:'imported'));
      _items.removeWhere((e)=>e.sourceUrl=='file:$name');
      _items.addAll(parsed.map((e)=>MediaStreamCandidate(title:e.title,url:e.url,group:e.group,
        sourceName:name,sourceUrl:'file:$name',logo:e.logo)));
      await _save();
      _message('تم استيراد ${parsed.length} عنصر من الملف.');
    } catch(e) { _message('فشل استيراد الملف: $e'); }
  }

  Future<void> _checkSource(MediaSourceEntry source) async {
    final stopwatch = Stopwatch()..start();
    String status = 'offline', error = '';
    try {
      final uri = Uri.parse(source.url);
      if (source.url.startsWith('file:')) { status = 'imported'; }
      else {
        final response = await http.get(uri,headers:const {'Range':'bytes=0-0','Accept':'*/*'})
          .timeout(const Duration(seconds:15));
        if (response.statusCode >= 200 && response.statusCode < 400) status = 'online';
        else { status = 'error'; error = 'HTTP ${response.statusCode}'; }
      }
    } catch(e) { error = e.toString(); }
    stopwatch.stop();
    final index = _sources.indexWhere((e)=>e.id==source.id);
    if (index >= 0) {
      _sources[index] = MediaSourceEntry(id:source.id,name:source.name,url:source.url,kind:source.kind,
        itemCount:source.itemCount,updatedAt:DateTime.now(),status:status,
        latencyMs:stopwatch.elapsedMilliseconds,error:error);
      await _save();
      if (mounted) setState(() {});
    }
  }

  Future<void> _checkAll() async {
    if (_sources.isEmpty) return;
    setState(()=>_busy=true);
    for (final source in List<MediaSourceEntry>.from(_sources)) { await _checkSource(source); }
    if (mounted) setState(()=>_busy=false);
    _message('اكتمل فحص المصادر.');
  }

  Future<void> _removeSource(MediaSourceEntry source) async {
    setState(() {
      _sources.removeWhere((e)=>e.id==source.id);
      _items.removeWhere((e)=>e.sourceUrl==source.url || e.sourceUrl=='file:${source.name}');
    });
    await _save();
  }

  List<MediaStreamCandidate> get _visible {
    final q = _query.trim().toLowerCase();
    return _items.where((e) {
      final category = _filter=='الكل' || e.group==_filter;
      return category && (q.isEmpty || e.title.toLowerCase().contains(q) ||
        e.sourceName.toLowerCase().contains(q) || e.group.toLowerCase().contains(q));
    }).toList();
  }

  @override Widget build(BuildContext context) {
    final items = _visible;
    final groups = <String>{'الكل',..._items.map((e)=>e.group)}.toList();
    return Directionality(textDirection:TextDirection.rtl,child:Scaffold(
      appBar:widget.tvMode ? null : AppBar(title:const Text('Alfredo Media Engine'),
        actions:[IconButton(tooltip:'فحص جميع المصادر',onPressed:_busy?null:_checkAll,icon:const Icon(Icons.network_check_rounded)),
          IconButton(tooltip:'استيراد ملف',onPressed:_busy?null:_importFile,icon:const Icon(Icons.file_open_rounded))]),
      body:_loading ? const Center(child:CircularProgressIndicator()) : ListView(padding:const EdgeInsets.all(16),children:[
        Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(
          borderRadius:BorderRadius.circular(22),
          gradient:const LinearGradient(colors:[Color(0xff171c35),Color(0xff332052)])),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('مركز المصادر الموحد',style:TextStyle(fontSize:21,fontWeight:FontWeight.w900,color:Colors.white)),
            const SizedBox(height:6),Text('${_sources.length} مصدر • ${_items.length} عنصر مفهرس',
              style:const TextStyle(color:Colors.white70)),
            const SizedBox(height:14),TextField(controller:_name,decoration:const InputDecoration(
              labelText:'اسم المصدر (اختياري)',filled:true,fillColor:Color(0x33202030))),
            const SizedBox(height:8),TextField(controller:_url,keyboardType:TextInputType.url,
              decoration:const InputDecoration(labelText:'رابط قائمة M3U / M3U8',hintText:'https://…',
                filled:true,fillColor:Color(0x33202030))),
            const SizedBox(height:10),FilledButton.icon(onPressed:_busy?null:_addSource,
              icon:_busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):
                const Icon(Icons.add_link_rounded),label:const Text('إضافة وفهرسة المصدر')),
          ])),
        const SizedBox(height:18),
        Row(children:[const Expanded(child:Text('مصادري',style:TextStyle(fontSize:19,fontWeight:FontWeight.w900))),
          TextButton.icon(onPressed:_busy?null:_checkAll,icon:const Icon(Icons.refresh),label:const Text('فحص الكل'))]),
        if(_sources.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('أضف رابط قائمة أو استورد ملف M3U حتى تظهر المصادر هنا.')),
        ..._sources.map((source)=>Card(child:ListTile(
          leading:Icon(source.status=='online'?Icons.cloud_done_rounded:
            source.status=='offline'||source.status=='error'?Icons.cloud_off_rounded:Icons.cloud_queue_rounded),
          title:Text(source.name,maxLines:1,overflow:TextOverflow.ellipsis),
          subtitle:Text('${source.kind} • ${source.itemCount} عنصر • ${source.status}'
            '${source.latencyMs==null?'':' • ${source.latencyMs} ms'}'
            '${source.error.isEmpty?'':'\n${source.error}'}'),
          isThreeLine:source.error.isNotEmpty,
          trailing:PopupMenuButton<String>(onSelected:(v){if(v=='check')_checkSource(source);if(v=='delete')_removeSource(source);},
            itemBuilder:(_)=>const [PopupMenuItem(value:'check',child:Text('فحص المصدر')),
              PopupMenuItem(value:'delete',child:Text('حذف المصدر'))]),
        ))),
        const Divider(height:28),
        const Text('فهرس المحتوى',style:TextStyle(fontSize:19,fontWeight:FontWeight.w900)),
        TextField(onChanged:(v)=>setState(()=>_query=v),decoration:const InputDecoration(
          prefixIcon:Icon(Icons.search),hintText:'ابحث عن قناة أو عنصر أو مصدر')),
        const SizedBox(height:8),
        SizedBox(height:42,child:ListView(scrollDirection:Axis.horizontal,children:groups.map((g)=>
          Padding(padding:const EdgeInsetsDirectional.only(end:6),child:ChoiceChip(label:Text(g),
            selected:_filter==g,onSelected:(_)=>setState(()=>_filter=g)))).toList())),
        if(items.isEmpty) const Padding(padding:EdgeInsets.all(16),child:Text('لا توجد نتائج. أضف مصدراً أو غيّر البحث.')),
        ...items.take(250).map((item)=>ListTile(dense:true,leading:const Icon(Icons.play_circle_outline),
          title:Text(item.title,maxLines:1,overflow:TextOverflow.ellipsis),
          subtitle:Text('${item.group} • ${item.sourceName}',maxLines:1,overflow:TextOverflow.ellipsis),
          trailing:const Icon(Icons.play_arrow_rounded),
          onTap:()=>showDialog<void>(context:context,builder:(_)=>_MediaEnginePlayer(candidate:item)))),
        if(items.length>250) Padding(padding:const EdgeInsets.all(12),child:Text('يتم عرض أول 250 نتيجة من أصل ${items.length}. استخدم البحث للتصفية.')),
      ]),
    ));
  }
}


class _MediaEnginePlayer extends StatefulWidget {
  const _MediaEnginePlayer({required this.candidate});
  final MediaStreamCandidate candidate;
  @override State<_MediaEnginePlayer> createState() => _MediaEnginePlayerState();
}

class _MediaEnginePlayerState extends State<_MediaEnginePlayer> {
  VideoPlayerController? _controller;
  bool _loading = true;
  String? _error;

  @override void initState() { super.initState(); _start(); }

  Future<void> _start() async {
    final old = _controller;
    _controller = null;
    await old?.dispose();
    if (!mounted) return;
    setState(() { _loading = true; _error = null; });
    try {
      final uri = Uri.parse(widget.candidate.url);
      if (!{'http','https'}.contains(uri.scheme) || uri.host.isEmpty) {
        throw const FormatException('رابط بث غير صالح');
      }
      final player = VideoPlayerController.networkUrl(uri, httpHeaders:const {
        'User-Agent':'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0 Safari/537.36',
        'Accept':'*/*',
      });
      _controller = player;
      await player.initialize().timeout(const Duration(seconds:35));
      if (!mounted) return;
      await player.play();
      setState(()=>_loading=false);
    } catch (e) {
      if (mounted) setState(() { _loading=false; _error='تعذر تشغيل هذا المصدر. قد يحتاج إلى صلاحية أو صيغة غير مدعومة.'; });
    }
  }

  @override void dispose() { _controller?.dispose(); super.dispose(); }

  @override Widget build(BuildContext context) {
    final player = _controller;
    return Dialog(
      backgroundColor:const Color(0xff101528),
      insetPadding:const EdgeInsets.all(14),
      child:Padding(padding:const EdgeInsets.all(14),child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[Expanded(child:Text(widget.candidate.title,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold))),
            IconButton(onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close,color:Colors.white70))]),
          const SizedBox(height:8),
          AspectRatio(aspectRatio:16/9,child:ColoredBox(color:Colors.black,child:Center(
            child:_loading ? const CircularProgressIndicator() :
              _error!=null || player==null || !player.value.isInitialized
                ? Column(mainAxisSize:MainAxisSize.min,children:[
                    Text(_error??'تعذر تشغيل البث',style:const TextStyle(color:Colors.white),textAlign:TextAlign.center),
                    TextButton.icon(onPressed:_start,icon:const Icon(Icons.refresh),label:const Text('إعادة المحاولة'))])
                : Stack(fit:StackFit.expand,children:[
                    VideoPlayer(player),
                    Center(child:ValueListenableBuilder<VideoPlayerValue>(valueListenable:player,
                      builder:(_,v,__)=>IconButton.filledTonal(iconSize:48,
                        onPressed:()=>v.isPlaying?player.pause():player.play(),
                        icon:Icon(v.isPlaying?Icons.pause:Icons.play_arrow)))),
                    Align(alignment:Alignment.bottomCenter,child:VideoProgressIndicator(player,allowScrubbing:true)),
                  ])))),
          const SizedBox(height:8),
          Text('\${widget.candidate.sourceName} • \${widget.candidate.group}',
            style:const TextStyle(color:Colors.white70,fontSize:12)),
        ])),
    );
  }
}
