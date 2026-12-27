import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:async';
import 'package:xml/xml.dart' as xml;
import 'compatible_extension_engine.dart';
import 'universal_media_player.dart';
import 'watch_party.dart';

enum RepositoryKind { movies, manga }
const _repoAccent = Color(0xFFB68CFF);
bool _httpUrl(String s) { final u=Uri.tryParse(s.trim()); return u!=null && (u.scheme=='http'||u.scheme=='https') && u.host.isNotEmpty; }
String _normalizeRepoSearch(String value) => value.toLowerCase()
    .replaceAll(RegExp('[ًٌٍَُِّْٰـ]'), '')
    .replaceAll(RegExp(r'[أإآ]'), 'ا').replaceAll('ى','ي').replaceAll('ة','ه');
const _movieSections=<String>['الكل','أفلام عربية','مسلسلات عربية','أفلام أجنبية','مسلسلات أجنبية','أكشن','رعب','كوميديا','دراما','رومانسي','مغامرات','خيال علمي','أنمي','شونين','شوجو','سينين','جوسي','إيسيكاي','أنمي رياضي'];
bool _repoCategoryMatches(RepoItem item,String selected) {
  if(selected=='الكل') return true;
  final raw=_normalizeRepoSearch('${item.title} ${item.description} ${item.category} ${item.tags} ${item.mediaType}');
  final lang=_normalizeRepoSearch(item.language);
  final type=_normalizeRepoSearch(item.mediaType);
  final isSeries=type=='series'||RegExp(r'series|tv|مسلسل').hasMatch(raw);
  final isMovie=type=='movie'||RegExp(r'movie|film|فيلم').hasMatch(raw);
  final isAnime=RegExp(r'anime|انمي|ياباني|japanese').hasMatch(raw);
  final arabic=RegExp(r'\bar\b|arabic|عربي|العراق|سوريا|مصر|السعوديه|الكويت|الامارات|لبنان|الاردن|المغرب|تونس|الجزائر').hasMatch(lang+' '+raw);
  final foreign=lang.isNotEmpty&&!RegExp(r'\bar\b|arabic|عربي').hasMatch(lang)&&!RegExp(r'العراق|سوريا|مصر|السعوديه|الكويت|الامارات|لبنان|الاردن|المغرب|تونس|الجزائر').hasMatch(lang);
  if(selected=='أفلام عربية') return isMovie&&arabic;
  if(selected=='مسلسلات عربية') return isSeries&&arabic;
  if(selected=='أفلام أجنبية') return isMovie&&foreign;
  if(selected=='مسلسلات أجنبية') return isSeries&&foreign;
  if(selected=='أنمي') return isAnime;
  if(selected=='شونين') return isAnime&&RegExp(r'shounen|shonen|شونين').hasMatch(raw);
  if(selected=='شوجو') return isAnime&&RegExp(r'shoujo|شوجو').hasMatch(raw);
  if(selected=='سينين') return isAnime&&RegExp(r'seinen|سينين').hasMatch(raw);
  if(selected=='جوسي') return isAnime&&RegExp(r'josei|جوسي').hasMatch(raw);
  if(selected=='إيسيكاي') return isAnime&&RegExp(r'isekai|ايسيكاي').hasMatch(raw);
  if(selected=='أنمي رياضي') return isAnime&&RegExp(r'sports|sport|رياضي').hasMatch(raw);
  const terms={'أكشن':r'action|اكشن','رعب':r'horror|رعب','كوميديا':r'comedy|كوميديا','دراما':r'drama|دراما','رومانسي':r'romance|romantic|رومانسي','مغامرات':r'adventure|مغامرات','خيال علمي':r'sci.?fi|science fiction|خيال علمي'};
  return terms[selected]!=null&&RegExp(terms[selected]!).hasMatch(raw);
}
bool _repoMatches(RepoItem item,String query) {
  if(query.isEmpty)return true;
  final haystack=_normalizeRepoSearch('${item.title} ${item.description} ${item.category}');
  return _normalizeRepoSearch(query).split(RegExp(r'\s+')).where((x)=>x.isNotEmpty).every(haystack.contains);
}
List<RepoItem> _groupSeriesEpisodes(List<RepoItem> input) {
  final groups=<String,List<RepoItem>>{};
  final output=<RepoItem>[];
  for(final item in input) {
    if(item.seriesGroupId.isEmpty) {
      output.add(item);
    } else {
      groups.putIfAbsent(item.seriesGroupId,()=>[]).add(item);
    }
  }
  for(final entry in groups.entries) {
    final members=entry.value;
    if(members.length==1) {
      final only=members.first;
      output.add(RepoItem(
        title:only.title,kind:only.kind,poster:only.poster,description:only.description,
        category:only.category,mediaType:'series',language:only.language,tags:only.tags,
        seriesGroupId:only.seriesGroupId,
        chapters:[RepoChapter(only.episodeLabel.isEmpty?only.title:only.episodeLabel,
          only.pageUrl,streamApiUrl:only.streamApiUrl)],
      ));
      continue;
    }
    final first=members.first;
    final seen=<String>{};
    final chapters=<RepoChapter>[];
    for(final episode in members) {
      final endpoint=episode.streamApiUrl.isNotEmpty?episode.streamApiUrl:episode.pageUrl;
      if(endpoint.isEmpty||!seen.add(endpoint))continue;
      chapters.add(RepoChapter(
        episode.episodeLabel.isEmpty?episode.title:episode.episodeLabel,
        episode.pageUrl,streamApiUrl:episode.streamApiUrl,
      ));
    }
    output.add(RepoItem(
      title:first.title,kind:first.kind,poster:first.poster,description:first.description,
      category:first.category,mediaType:'series',language:first.language,tags:first.tags,
      seriesGroupId:first.seriesGroupId,chapters:chapters,
    ));
  }
  return output;
}

String _inferRepoCategory(String value) {
  final v=value.toLowerCase();
  if(RegExp(r'anime|أنمي').hasMatch(v)) return 'أنمي';
  if(RegExp(r'horror|رعب').hasMatch(v)) return 'رعب';
  if(RegExp(r'series|tv|show|مسلسل|مسلسلات').hasMatch(v)) return 'مسلسلات';
  if(RegExp(r'movie|film|فيلم|أفلام').hasMatch(v)) return 'أفلام';
  final year=RegExp(r'202[0-9]').firstMatch(v)?.group(0);
  if(year!=null) return year;
  return 'غير مصنف';
}

class RepositorySource {
  const RepositorySource({required this.id,required this.name,required this.url,required this.kind,this.ownerUid=''});
  final String id,name,url; final RepositoryKind kind; final String ownerUid;
  Map<String,dynamic> toMap()=>{'id':id,'name':name,'url':url,'kind':kind.name,'ownerUid':ownerUid};
  factory RepositorySource.fromMap(Map<String,dynamic> m)=>RepositorySource(id:(m['id']??'').toString(),name:(m['name']??'مستودع').toString(),url:(m['url']??'').toString(),kind:m['kind']=='manga'?RepositoryKind.manga:RepositoryKind.movies,ownerUid:(m['ownerUid']??'').toString());
}
class RepoChapter {
  const RepoChapter(this.title,this.url,{this.pages=const [],this.streamApiUrl='' });
  final String title,url,streamApiUrl; final List<String> pages;
}
class RepoItem {
  const RepoItem({required this.title,required this.kind,this.poster='',this.description='',this.pageUrl='',this.streamUrl='',this.streamApiUrl='',this.chapters=const [],this.category='غير مصنف',this.mediaType='',this.language='',this.tags='',this.seriesGroupId='',this.episodeLabel=''});
  final String title,poster,description,pageUrl,streamUrl,streamApiUrl,category,mediaType,language,tags,seriesGroupId,episodeLabel; final RepositoryKind kind; final List<RepoChapter> chapters;
  factory RepoItem.fromMap(Map<String,dynamic> m,RepositoryKind kind){
    final meta=m['metadata'] is Map?Map<String,dynamic>.from(m['metadata'] as Map):<String,dynamic>{};
    final raw=m['chapters']??m['chapterList']??m['chapter_list']??m['episodes']??m['volumes']??m['readingOrder']; final chapters=<RepoChapter>[];
    if(raw is List){for(var i=0;i<raw.length;i++){final e=raw[i];if(e is Map){final p=e['pages']??e['images']??e['pageUrls']??e['page_urls'];final chapterUrl=(e['url']??e['link']??e['href']??'').toString();chapters.add(RepoChapter((e['title']??e['name']??('الفصل '+(i+1).toString())).toString(),chapterUrl,pages:p is List?p.map((x)=>x is Map?(x['url']??x['src']??x['href']??'').toString():x.toString()).where(_httpUrl).toList():const [],streamApiUrl:(e['streamApiUrl']??e['stream_api_url']??'').toString()));}else if(e is String&&_httpUrl(e)){chapters.add(RepoChapter('الفصل '+(i+1).toString(),e));}}}
    String textValue(dynamic v)=>v is List?v.join(' '):(v??'').toString();
    final genreText=textValue(m['genres']??meta['genres']??m['genre']??m['tags']??'');
    final languageText=textValue(m['language']??m['lang']??meta['language']??meta['lang']??'');
    final countryText=textValue(m['country']??meta['country']??'');
    final mediaTypeText=(m['type']??meta['type']??'').toString();
    return RepoItem(mediaType:mediaTypeText,language:'$languageText $countryText',tags:genreText,title:(m['title']??m['name']??meta['title']??'بدون عنوان').toString(),kind:kind,poster:(m['poster']??m['posterUrl']??m['poster_url']??m['cover']??m['coverUrl']??m['cover_url']??m['thumbnail']??m['thumbnailUrl']??m['image']??m['imageUrl']??m['image_url']??meta['cover']??meta['image']??'').toString(),description:(m['description']??m['overview']??meta['description']??'').toString(),pageUrl:(m['pageUrl']??m['detailUrl']??m['url']??m['link']??'').toString(),streamUrl:(m['streamUrl']??m['videoUrl']??m['sourceUrl']??m['playUrl']??'').toString(),streamApiUrl:(m['streamApiUrl']??'').toString(),category:_inferRepoCategory((m['category']??m['genre']??m['type']??m['group']??m['catalog']??'').toString()+' '+(m['title']??m['name']??meta['title']??'').toString()+' '+(m['description']??m['overview']??'').toString()),chapters:chapters);
  }
}

/// Normalizes an OPDS 2.0 publication into the fields consumed by RepoItem.
/// Relative links are resolved against the catalog URL and only HTTP(S) URLs
/// are retained. Reading-order links become chapter entries for the reader.
Map<String,dynamic> normalizeOpds2Publication(Map<String,dynamic> input, Uri baseUri) {
  final m=Map<String,dynamic>.from(input);
  final metadata=m['metadata'] is Map
      ? Map<String,dynamic>.from(m['metadata'] as Map)
      : <String,dynamic>{};
  final links=m['links'] is List
      ? (m['links'] as List).whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList()
      : <Map<String,dynamic>>[];
  String relOf(Map link) => (link['rel'] is List
      ? (link['rel'] as List).join(' ')
      : (link['rel']??'')).toString().toLowerCase();
  String hrefOf(Map link) {
    final raw=(link['href']??link['url']??'').toString();
    final uri=Uri.tryParse(raw);
    if(uri==null||raw.trim().isEmpty)return '';
    final resolved=baseUri.resolveUri(uri);
    return (resolved.scheme=='http'||resolved.scheme=='https')&&resolved.host.isNotEmpty
        ? resolved.toString() : '';
  }
  if((m['poster']??m['cover'])==null) {
    dynamic image;
    final images=m['images'] is List ? m['images'] as List : const [];
    if(images.isNotEmpty)image=images.first;
    if(image==null) {
      for(final link in links) {
        final rel=relOf(link);
        if(rel.contains('cover')||rel.contains('image')||rel.contains('thumbnail')){image=link;break;}
      }
    }
    final rawImage=image is Map ? (image['href']??image['url']??'').toString() : image is String ? image : (metadata['cover']??'').toString();
    if(rawImage.trim().isNotEmpty) {
      final resolved=hrefOf({'href':rawImage});
      if(resolved.isNotEmpty)m['poster']=resolved;
    }
  }
  if(m['chapters']==null) {
    final reading=m['readingOrder'] is List ? m['readingOrder'] as List : <dynamic>[];
    if(reading.isNotEmpty) {
      m['chapters']=reading.whereType<Map>().map((x)=> {
        'title':x['title']??x['name']??'فصل',
        'url':hrefOf(x),
      }).where((x)=>(x['url']??'').toString().isNotEmpty).toList();
    } else {
      final chapterLinks=links.where((x)=>relOf(x).contains('chapter') ||
        (x['title']??'').toString().toLowerCase().contains('chapter')).toList();
      if(chapterLinks.isNotEmpty) {
        m['chapters']=chapterLinks.map((x)=>{'title':x['title']??'فصل','url':hrefOf(x)}).toList();
      }
    }
  }
  if((m['pageUrl']??m['url']??m['link'])==null) {
    for(final link in links) {
      final rel=relOf(link);
      if(rel.contains('self')||rel.contains('alternate')) {
        final resolved=hrefOf(link);
        if(resolved.isNotEmpty){m['pageUrl']=resolved;break;}
      }
    }
  }
  if(m['description']==null) m['description']=metadata['description']??metadata['subtitle']??'';
  if(m['language']==null) m['language']=metadata['language'];
  if(m['title']==null && metadata['title']!=null)m['title']=metadata['title'];
  return m;
}

class RepositoryStore {
  static const key='loveverse_repositories_v1';

  /// Public starter catalogs are available in guest mode. CloudStream entries
  /// expose repository metadata only; .cs3 execution requires a real runtime.
  static List<RepositorySource> builtInSources(RepositoryKind kind) {
    if(kind==RepositoryKind.manga) return const <RepositorySource>[
      RepositorySource(id:'builtin_mangadex',name:'MangaDex — كتالوج مانجا عالمي',url:'https://api.mangadex.org/manga',kind:RepositoryKind.manga),
    ];
    return const <RepositorySource>[
      RepositorySource(id:'builtin_internet_archive',name:'Internet Archive — أفلام أرشيفية',url:'https://archive.org/advancedsearch.php',kind:RepositoryKind.movies),
      RepositorySource(id:'builtin_3arabi_cloudstream',name:'3arabi CloudStream — فهرس الإضافات',url:'https://raw.githubusercontent.com/Abodabodd/re-3arabi/refs/heads/main/repo.json',kind:RepositoryKind.movies),
      RepositorySource(id:'builtin_cloudstream_extensions',name:'CloudStream Official Extensions — فهرس',url:'https://raw.githubusercontent.com/recloudstream/extensions/master/repo.json',kind:RepositoryKind.movies),
      RepositorySource(id:'builtin_arabian_addons',name:'Arabian Addons — Stremio',url:'https://arabian.yamado.workers.dev/manifest.json',kind:RepositoryKind.movies),
      RepositorySource(id:'builtin_arabian_sources',name:'Arabian Sources — Stremio',url:'https://arabian.yamado.workers.dev/sources/manifest.json',kind:RepositoryKind.movies),
    ];
  }
  static CollectionReference<Map<String,dynamic>> get _shared =>
      FirebaseFirestore.instance.collection('repositorySources');

  static Future<List<RepositorySource>> _loadLegacyLocal() async {
    final p=await SharedPreferences.getInstance();
    final out=<RepositorySource>[];
    for(final raw in p.getStringList(key)??const <String>[]){try{
      final m=jsonDecode(raw);
      if(m is Map)out.add(RepositorySource.fromMap(Map<String,dynamic>.from(m)));
    }catch(_){}}
    return out;
  }

  static Future<void> migrateLegacyIfNeeded() async {
    final cloud=await _shared.limit(1).get();
    if(cloud.docs.isNotEmpty)return;
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null)return;
    final legacy=await _loadLegacyLocal();
    for(final source in legacy){
      if(!_httpUrl(source.url))continue;
      await _shared.doc(source.id).set({
        'id':source.id,'name':source.name,'url':source.url,
        'kind':source.kind.name,'ownerUid':uid,
        'createdAt':FieldValue.serverTimestamp(),
        'updatedAt':FieldValue.serverTimestamp(),
      });
    }
  }

  static Stream<QuerySnapshot<Map<String,dynamic>>> watch(RepositoryKind kind) =>
      _shared.where('kind',isEqualTo:kind.name).snapshots();

  static Future<void> add(RepositorySource source) async {
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null)throw StateError('سجّل الدخول أولاً.');
    await _shared.doc(source.id).set({
      'id':source.id,'name':source.name,'url':source.url,
      'kind':source.kind.name,'ownerUid':uid,
      'createdAt':FieldValue.serverTimestamp(),
      'updatedAt':FieldValue.serverTimestamp(),
    });
  }

  static Future<void> delete(RepositorySource source) async {
    await _shared.doc(source.id).delete();
  }
  static String _text(String input) => input
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&amp;', '&').replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'").replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _absolute(String base, String value) {
    final v=value.trim();
    if(v.isEmpty || v.startsWith('data:') || v.startsWith('javascript:')) return '';
    try { return Uri.parse(base).resolve(v).toString(); } catch (_) { return ''; }
  }

  static List<String> _htmlImages(String body, String base) {
    final out=<String>{};
    final tag=RegExp(r'<img\b[^>]*>',caseSensitive:false);
    final attrs=RegExp(r'''(?:src|data-src|data-original|data-lazy-src)\s*=\s*["']([^"']+)["']''',caseSensitive:false);
    for(final m in tag.allMatches(body)) {
      final a=attrs.firstMatch(m.group(0)!);
      if(a==null) continue;
      final u=_absolute(base,a.group(1)!);
      if(_httpUrl(u) && !u.toLowerCase().contains('logo')) out.add(u);
    }
    return out.toList();
  }

  /// Read MangaDex chapter listings and use the official At-Home image API.
  static Future<List<RepoChapter>> fetchMangaDexChapters(String mangaId) async {
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(mangaId)) {
      throw Exception('معرّف MangaDex غير صالح.');
    }
    final uri = Uri.https('api.mangadex.org', '/chapter', {
      'manga': mangaId,
      'limit': '100',
      'offset': '0',
      'order[chapter]': 'asc',
      'includes[]': 'scanlation_group',
      'translatedLanguage[]': ['ar', 'en', 'es'],
    });
    final response = await http.get(uri, headers: const {
      'Accept': 'application/json',
      'User-Agent': 'LoveVerseReader/1.0 (Android)',
    }).timeout(const Duration(seconds: 25));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('MangaDex chapters HTTP ' + response.statusCode.toString());
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    final rows = decoded is Map && decoded['data'] is List
        ? (decoded['data'] as List).whereType<Map>().toList()
        : <Map>[];
    final chapters = <RepoChapter>[];
    for (final row in rows) {
      final id = (row['id'] ?? '').toString();
      if (id.isEmpty) continue;
      final attrs = row['attributes'] is Map
          ? Map<String, dynamic>.from(row['attributes'] as Map)
          : <String, dynamic>{};
      final number = (attrs['chapter'] ?? '').toString().trim();
      final title = (attrs['title'] ?? '').toString().trim();
      final language = (attrs['translatedLanguage'] ?? '').toString();
      var label = 'الفصل ' + (number.isEmpty ? '؟' : number);
      if (title.isNotEmpty) label += ' • ' + title;
      if (language.isNotEmpty) label += ' • ' + language;
      chapters.add(RepoChapter(label, 'https://api.mangadex.org/at-home/server/' + id));
    }
    if (chapters.isEmpty) throw Exception('لا توجد فصول مترجمة متاحة لهذا العنوان.');
    return chapters;
  }

  static Future<List<String>> fetchMangaDexChapterPages(String chapterId) async {
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(chapterId)) {
      throw Exception('معرّف الفصل غير صالح.');
    }
    final uri = Uri.https('api.mangadex.org', '/at-home/server/' + chapterId);
    final response = await http.get(uri, headers: const {
      'Accept': 'application/json',
      'User-Agent': 'LoveVerseReader/1.0 (Android)',
    }).timeout(const Duration(seconds: 25));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('MangaDex chapter server HTTP ' + response.statusCode.toString());
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true));
    if (decoded is! Map || decoded['baseUrl'] == null || decoded['chapter'] is! Map) {
      throw Exception('استجابة خادم صفحات MangaDex غير مكتملة.');
    }
    final chapter = decoded['chapter'] as Map;
    final hash = (chapter['hash'] ?? '').toString();
    final files = chapter['data'] is List
        ? (chapter['data'] as List).whereType<String>().toList()
        : <String>[];
    if (hash.isEmpty || files.isEmpty) throw Exception('الفصل لا يحتوي صوراً متاحة.');
    final base = (decoded['baseUrl'] ?? '').toString();
    return files.map((file) => base + '/data/' + hash + '/' + Uri.encodeComponent(file)).toList();
  }

  static Future<List<String>> fetchChapterPages(String url) async {
    if (!_httpUrl(url)) return const [];
    final response = await http.get(Uri.parse(url), headers: {
      'Accept': 'text/html,application/xhtml+xml,application/json,image/avif,image/webp,image/apng,*/*',
      'User-Agent': 'Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 Chrome/131.0 Mobile Safari/537.36',
      'Referer': Uri.parse(url).origin + '/',
    }).timeout(const Duration(seconds: 25));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ' + response.statusCode.toString());
    }
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    final pages = _htmlImages(body, url);
    if (pages.isEmpty) throw Exception('لم أجد صور صفحات داخل رابط الفصل.');
    return pages;
  }

  static List<String> _htmlVideoLinks(String body, String base) {
    final out=<String>{};
    final tagPattern=RegExp(r'<(?:video|source)\b[^>]*>',caseSensitive:false);
    final metaPattern=RegExp(r'<meta\b[^>]*(?:property|name)\s*=\s*["\x27](?:og:video(?::url)?|twitter:player:stream)["\x27][^>]*>',caseSensitive:false);
    final attrs=RegExp(r'''(?:src|href|data-src|data-video|data-url|content)\s*=\s*["']([^"']+)["']''',caseSensitive:false);
    for(final pattern in [tagPattern,metaPattern]) {
      for(final match in pattern.allMatches(body)) {
        final value=attrs.firstMatch(match.group(0)??'')?.group(1);
        if(value==null) continue;
        final url=_absolute(base,value);
        if(_httpUrl(url)) out.add(url);
      }
    }
    final embedded=RegExp(r'''https?:\/\/[^\s"'<>\\]+?\.(?:m3u8|mpd|mp4|m4v|webm)(?:\?[^\s"'<>\\]*)?''',caseSensitive:false);
    for(final match in embedded.allMatches(body)) {
      final value=match.group(0)!.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
      final url=_absolute(base,value);
      if(_httpUrl(url)) out.add(url);
    }
    return out.toList();
  }

  static List<String> _htmlPlayerFrames(String body, String base) {
    final out=<String>{};
    final tags=RegExp(r'<iframe\b[^>]*>',caseSensitive:false);
    final attrs=RegExp(r'''(?:src|data-src|data-lazy-src)\s*=\s*["']([^"']+)["']''',caseSensitive:false);
    for(final match in tags.allMatches(body)) {
      final value=attrs.firstMatch(match.group(0)??'')?.group(1);
      if(value==null) continue;
      final url=_absolute(base,value);
      if(_httpUrl(url)) out.add(url);
    }
    return out.toList();
  }

  static List<RepoItem> _parseHtml(String body, RepositorySource source,{int skip=0}) {
    final titleMatch=RegExp(r'<title[^>]*>(.*?)</title>',caseSensitive:false,dotAll:true).firstMatch(body);
    final pageTitle=titleMatch==null?'مانجا':_text(titleMatch.group(1)!);
    final images=_htmlImages(body,source.url);
    if(source.kind==RepositoryKind.movies) {
      final videos=_htmlVideoLinks(body,source.url);
      if(videos.isNotEmpty) {
        return videos.map((url)=>RepoItem(title:pageTitle,kind:source.kind,pageUrl:source.url,
          streamUrl:url,category:_inferRepoCategory(pageTitle),mediaType:'direct-video')).toList();
      }
      final frames=_htmlPlayerFrames(body,source.url);
      if(frames.isNotEmpty) {
        return frames.map((url)=>RepoItem(title:pageTitle,kind:source.kind,pageUrl:url,
          streamUrl:url,category:_inferRepoCategory(pageTitle),mediaType:'embedded-player')).toList();
      }
    }
    final chapters=<RepoChapter>[];
    final anchor=RegExp(r'<a\b([^>]*)>(.*?)</a>',caseSensitive:false,dotAll:true);
    final href=RegExp(r'''href\s*=\s*["']([^"']+)["']''',caseSensitive:false);
    final chapterWord=RegExp(r'(chapter|chap|الفصل|فصل|الحلقة|volume|vol\.?|\d{1,4})',caseSensitive:false);
    final seen=<String>{};
    for(final m in anchor.allMatches(body)) {
      final h=href.firstMatch(m.group(1)??'');
      if(h==null) continue;
      final url=_absolute(source.url,h.group(1)!);
      final label=_text(m.group(2)??'');
      if(!_httpUrl(url) || url==source.url || label.isEmpty || !chapterWord.hasMatch(label) || !seen.add(url)) continue;
      chapters.add(RepoChapter(label,url));
    }
    final chapterPage=RegExp(r'(chapter|chap|الفصل|فصل|/ch[-/]|/chapter[-/])',caseSensitive:false).hasMatch(source.url+' '+pageTitle);
    if(images.length>=3 && (chapterPage || (chapters.isEmpty && !body.toLowerCase().contains('<a ')))) {
      return [RepoItem(title:pageTitle,kind:source.kind,pageUrl:source.url,
        chapters:[RepoChapter('الفصل الحالي',source.url,pages:images)])];
    }
    if(chapters.isNotEmpty) {
      return [RepoItem(title:pageTitle,kind:source.kind,pageUrl:source.url,chapters:chapters)];
    }
    // A listing page: expose linked manga cards with their cover and detail URL.
    final out=<RepoItem>[];
    for(final m in anchor.allMatches(body)) {
      final h=href.firstMatch(m.group(1)??'');
      if(h==null) continue;
      final url=_absolute(source.url,h.group(1)!);
      if(!_httpUrl(url) || url==source.url) continue;
      final block=m.group(0)!;
      final im=_htmlImages(block,source.url);
      final label=_text(m.group(2)??'');
      if(label.isEmpty && im.isEmpty) continue;
      out.add(RepoItem(title:label.isEmpty?'مانجا':label,kind:source.kind,
        poster:im.isEmpty?'':im.first,pageUrl:url));
    }
    if(out.isNotEmpty) return out.skip(skip).take(40).toList();
    throw Exception('تعذر فهم صفحة المستودع. جرّب رابط API أو رابط صفحة الفهرس/الفصل مباشرة.');
  }

  static List<RepoItem> _parseOpdsXml(String body, RepositorySource source,{int skip=0}) {
    final doc=xml.XmlDocument.parse(body);
    final out=<RepoItem>[];
    for(final entry in doc.findAllElements('entry')) {
      String value(String name) { final nodes=entry.findElements(name); return nodes.isEmpty?'':nodes.first.innerText; }
      String link(String rel) {
        for(final e in entry.findElements('link')) {
          if(e.getAttribute('rel')==rel || (rel=='image' && (e.getAttribute('rel')??'').contains('image'))) {
            final href=e.getAttribute('href')??'';
            final absolute=_absolute(source.url,href);
            if(absolute.isNotEmpty) return absolute;
          }
        }
        return '';
      }
      final title=value('title');
      final cover=link('http://opds-spec.org/image');
      final acquisition=link('http://opds-spec.org/acquisition');
      if(title.isNotEmpty) out.add(RepoItem(title:title,kind:source.kind,poster:cover,
        pageUrl:acquisition,streamUrl:acquisition));
    }
    if(out.isEmpty) throw Exception('ملف XML ليس فهرس OPDS يحتوي عناوين.');
    return out.skip(skip).take(40).toList();
  }

  static Future<List<RepoItem>> _fetchStremioCatalogs(String manifestBody, RepositorySource source,{int skip=0,String searchQuery=''}) async {
    final manifest=jsonDecode(manifestBody);
    final addon=StremioAddonManifest.parse(manifest);
    if(addon==null || !addon.supportsResource('catalog')) {
      throw Exception('ملف الإضافة لا يعلن مورد catalog صالحاً وفق صيغة Stremio.');
    }
    final manifestUri=Uri.parse(source.url);
    final base=manifestUri.path.toLowerCase().endsWith('manifest.json')
        ? manifestUri.resolve('.')
        : manifestUri.resolve('manifest.json').resolve('.');
    final catalogs=addon.catalogs;
    if(catalogs.isEmpty) throw Exception('الإضافة لا تحتوي كتالوجات.');
    final requests=catalogs.map((catalog) async {
      final type=(catalog['type']??'').toString();
      final id=(catalog['id']??'').toString();
      final catalogName=(catalog['name']??id).toString();
      // Add-ons may expose provider-defined types such as anime, tv, channel,
      // or hentai. Preserve the native type, but constrain both path segments
      // so a malformed manifest cannot inject URL path components.
      if(!StremioAddonManifest.isSafeResourceSegment(type) ||
          !StremioAddonManifest.isSafeResourceSegment(id)) return <RepoItem>[];
      final extra=(catalog['extra'] is List?(catalog['extra'] as List).whereType<Map>().map((e)=>(e['name']??'').toString()).toSet():<String>{});
      final pathParts=<String>[];
      if(searchQuery.trim().isNotEmpty&&extra.contains('search')) pathParts.add('search=${Uri.encodeComponent(searchQuery.trim())}');
      if(skip>0&&extra.contains('skip')) pathParts.add('skip=$skip');
      final suffix=pathParts.isEmpty?'':'/'+pathParts.join('/');
      final safeType=Uri.encodeComponent(type);
      final safeId=Uri.encodeComponent(id);
      final endpoint=base.resolve('catalog/$safeType/$safeId$suffix.json');
      try {
        final response=await http.get(endpoint,headers:const {
          'Accept':'application/json',
          'User-Agent':'LoveVerse-Stremio/1.0'
        }).timeout(const Duration(seconds:25));
        if(response.statusCode<200||response.statusCode>=300) return <RepoItem>[];
        final payload=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
        if(payload is! Map || payload['metas'] is! List) return <RepoItem>[];
        return (payload['metas'] as List).whereType<Map>().map((raw) {
          final m=Map<String,dynamic>.from(raw);
          final metaId=(m['id']??'').toString();
          final rawTitle=(m['name']??m['title']??'بدون عنوان').toString();
          dynamic parent=m['seriesTitle']??m['seriesName']??m['showTitle']??m['showName']??m['parentTitle']??m['parentName']??m['series'];
          if(parent is Map) parent=parent['title']??parent['name']??'';
          final groupTitle=(parent??'').toString().trim();
          final groupId=(m['seriesId']??m['series_id']??m['showId']??m['show_id']??m['parentId']??m['parent_id']??'').toString().trim();
          final groupKey=groupId.isNotEmpty?groupId:(groupTitle.isNotEmpty?groupTitle.toLowerCase():'');
          final season=(m['season']??'').toString().trim();
          final episode=(m['episode']??m['episodeNumber']??m['episode_number']??'').toString().trim();
          final episodeType=(m['type']??'').toString().toLowerCase()=='episode';
          final isEpisode=groupKey.isNotEmpty&&(season.isNotEmpty||episode.isNotEmpty||episodeType);
          final title=isEpisode&&groupTitle.isNotEmpty?groupTitle:rawTitle;
          if(!StremioAddonManifest.isSafeResourceSegment(metaId)) return null;
          final safeMetaId=Uri.encodeComponent(metaId);
          final metaUrl=base.resolve('meta/$safeType/$safeMetaId.json').toString();
          final streamUrl=base.resolve('stream/$safeType/$safeMetaId.json').toString();
          final genres=(m['genres'] is List?(m['genres'] as List).join(' '):(m['genres']??'').toString());
          final language=(m['language']??m['lang']??'').toString();
          final country=(m['country'] is List?(m['country'] as List).join(' '):(m['country']??'').toString());
          final episodeLabel=rawTitle!='بدون عنوان'?rawTitle:'${season.isEmpty?'':'الموسم $season • '}الحلقة ${episode.isEmpty?'؟':episode}';
          return RepoItem(
            title:title,
            kind:RepositoryKind.movies,
            mediaType:type,
            language:'$language $country',
            tags:genres+' '+catalogName,
            category:_inferRepoCategory(catalogName+' '+type+' '+(m['genres']??'').toString()+' '+(m['year']??'').toString()),
            poster:(m['seriesPoster']??m['showPoster']??m['poster']??m['posterShape']??'').toString(),
            description:(m['seriesDescription']??m['description']??m['year']??'').toString(),
            pageUrl:metaUrl,
            streamApiUrl:streamUrl,
            seriesGroupId:isEpisode?groupKey:'',
            episodeLabel:isEpisode?episodeLabel:'',
          );
        }).whereType<RepoItem>().toList();
      } catch (_) { return <RepoItem>[]; }
    }).toList();
    final groups=await Future.wait(requests);
    final out=groups.expand((x)=>x).toList();
    if(out.isEmpty) throw Exception('تم التعرف على إضافة Stremio، لكن لم تُرجع كتالوجاتها عناوين. قد تحتاج الإضافة إعداد مزوّداتها أولاً.');
    return out;
  }

  static Future<List<RepoItem>> fetch(RepositorySource source,{int skip=0,String searchQuery=''}) async {
    if(!_httpUrl(source.url)) throw Exception('رابط غير صالح');
    var fetchUri=Uri.parse(source.url);
    final isMangaDex=source.kind==RepositoryKind.manga &&
        fetchUri.host.toLowerCase()=='api.mangadex.org' &&
        fetchUri.path.toLowerCase()=='/manga';
    if(isMangaDex) {
      final params=<String,String>{
        'limit':'40',
        'offset':skip.toString(),
        'includes[]':'cover_art',
        'order[followedCount]':'desc',
      };
      if(searchQuery.trim().isNotEmpty) params['title']=searchQuery.trim();
      fetchUri=fetchUri.replace(queryParameters:params);
    }
    final isInternetArchive=fetchUri.host.toLowerCase()=='archive.org' &&
        fetchUri.path.toLowerCase().contains('advancedsearch.php');
    if(isInternetArchive) {
      final term=searchQuery.trim();
      final safeTerm=term.replaceAll('\\',' ').replaceAll('"',' ').replaceAll(RegExp(r'[^\p{L}\p{N} ._-]',unicode:true),' ').trim();
      final q=term.isEmpty ? 'mediatype:movies' :
          'mediatype:movies AND (title:(' + safeTerm + ') OR description:(' + safeTerm + '))';
      fetchUri=fetchUri.replace(queryParameters:{
        'q':q,'fl[]':'identifier,title,description,year,creator,subject',
        'rows':'40','page':(skip~/40+1).toString(),'output':'json',
        'sort[]':'downloads desc',
      });
    }
    if(source.kind==RepositoryKind.manga && fetchUri.path.toLowerCase().endsWith('/index.pb')) {
      fetchUri=fetchUri.replace(path:fetchUri.path.replaceAll('/index.pb','/index.json'));
    }
    final r=await http.get(fetchUri,headers:const {
      'Accept':'application/json, application/opds+json, application/atom+xml, application/xml, text/html, text/plain, */*',
      'User-Agent':'LoveVerseReader/1.0'
    }).timeout(const Duration(seconds:25));
    if(r.statusCode<200||r.statusCode>=300) throw Exception('HTTP '+r.statusCode.toString());
    final body=utf8.decode(r.bodyBytes,allowMalformed:true).trim();
    if(body.isEmpty) throw Exception('المستودع فارغ');
    if(isMangaDex) {
      final decoded=jsonDecode(body);
      final raw=decoded is Map && decoded['data'] is List
          ? (decoded['data'] as List).whereType<Map>().toList()
          : <Map>[];
      if(raw.isEmpty) throw Exception('MangaDex لم يُرجع نتائج لهذا البحث.');
      final out=<RepoItem>[];
      for(final entry in raw) {
        final attributes=entry['attributes'] is Map
            ? Map<String,dynamic>.from(entry['attributes'] as Map)
            : <String,dynamic>{};
        final id=(entry['id']??'').toString();
        if(id.isEmpty) continue;
        final titles=attributes['title'] is Map
            ? Map<String,dynamic>.from(attributes['title'] as Map)
            : <String,dynamic>{};
        final title=(titles['en']??titles['ja-ro']??titles.values.firstOrNull??'مانجا').toString();
        final descriptions=attributes['description'] is Map
            ? Map<String,dynamic>.from(attributes['description'] as Map)
            : <String,dynamic>{};
        final description=(descriptions['en']??descriptions['ar']??descriptions.values.firstOrNull??'').toString();
        var cover='';
        final relationships=entry['relationships'] is List
            ? (entry['relationships'] as List).whereType<Map>()
            : const <Map>[];
        for(final relation in relationships) {
          if(relation['type']!='cover_art') continue;
          final coverId=(relation['id']??'').toString();
          final coverAttributes=relation['attributes'] is Map
              ? Map<String,dynamic>.from(relation['attributes'] as Map)
              : <String,dynamic>{};
          final file=(coverAttributes['fileName']??'').toString();
          if(coverId.isNotEmpty&&file.isNotEmpty) {
            cover='https://uploads.mangadex.org/covers/$id/$file.256.jpg';
            break;
          }
        }
        final tags=attributes['tags'] is List
            ? (attributes['tags'] as List).whereType<Map>().map((tag) {
                final a=tag['attributes'] is Map ? tag['attributes'] as Map : const {};
                final names=a['name'] is Map ? a['name'] as Map : const {};
                return (names['en']??names['ar']??'').toString();
              }).where((x)=>x.isNotEmpty).join(' • ')
            : '';
        out.add(RepoItem(
          title:title,
          kind:RepositoryKind.manga,
          poster:cover,
          description:description,
          pageUrl:'https://mangadex.org/title/$id',
          category:tags.isEmpty?'مانجا':tags,
          mediaType:'manga',
          language:(attributes['originalLanguage']??'').toString(),
          tags:tags,
        ));
      }
      if(out.isEmpty) throw Exception('لم أجد عناوين مانجا قابلة للعرض في نتيجة MangaDex.');
      return out;
    }
    if(isInternetArchive) {
      final decoded=jsonDecode(body);
      final docs=decoded is Map && decoded['response'] is Map &&
          decoded['response']['docs'] is List
          ? (decoded['response']['docs'] as List).whereType<Map>().toList()
          : <Map>[];
      if(docs.isEmpty) throw Exception('Internet Archive لم يُرجع نتائج لهذا البحث.');
      final resolved=await Future.wait(docs.take(24).map((raw) async {
        final id=(raw['identifier']??'').toString().trim();
        if(id.isEmpty || !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(id)) return null;
        try {
          final metaUri=Uri.https('archive.org','/metadata/$id');
          final metaResponse=await http.get(metaUri,headers:const {'Accept':'application/json'})
              .timeout(const Duration(seconds:18));
          if(metaResponse.statusCode<200||metaResponse.statusCode>=300) return null;
          final meta=jsonDecode(utf8.decode(metaResponse.bodyBytes,allowMalformed:true));
          final files=meta is Map && meta['files'] is List
              ? (meta['files'] as List).whereType<Map>().toList()
              : <Map>[];
          final candidates=files.where((file) {
            final name=(file['name']??'').toString().toLowerCase();
            final format=(file['format']??'').toString().toLowerCase();
            return (name.endsWith('.mp4')||name.endsWith('.m4v')||
                name.endsWith('.webm')||name.endsWith('.ogv')) &&
                !name.contains('_thumb') && !name.contains('sample') &&
                file['private']?.toString()!='true' &&
                (format.contains('mpeg4')||format.contains('webm')||
                 format.contains('ogg')||name.endsWith('.mp4')||
                 name.endsWith('.webm')||name.endsWith('.ogv'));
          }).toList();
          if(candidates.isEmpty) return null;
          candidates.sort((a,b) {
            final asize=int.tryParse((a['size']??'0').toString())??0;
            final bsize=int.tryParse((b['size']??'0').toString())??0;
            return bsize.compareTo(asize);
          });
          final fileName=(candidates.first['name']??'').toString();
          if(fileName.isEmpty) return null;
          final encoded=fileName.split('/').map(Uri.encodeComponent).join('/');
          final stream='https://archive.org/download/$id/$encoded';
          final title=(raw['title']??id).toString();
          final subjects=raw['subject'] is List?(raw['subject'] as List).join(' '):(raw['subject']??'').toString();
          return RepoItem(
            title:title,kind:RepositoryKind.movies,
            poster:'https://archive.org/services/img/$id',
            description:(raw['year']??'').toString() + ' • Internet Archive • ' + _text((raw['description']??'').toString()),
            pageUrl:'https://archive.org/details/$id',streamUrl:stream,
            category:_inferRepoCategory('$title $subjects'),
            mediaType:'movie',language:'متعدد اللغات',tags:subjects,
          );
        } catch (_) { return null; }
      }));
      final out=resolved.whereType<RepoItem>().toList();
      if(out.isEmpty) throw Exception('وجدنا نتائج في Internet Archive لكن لم نعثر على ملفات فيديو قابلة للتشغيل بينها.');
      return out;
    }
    if(body.startsWith('#EXTM3U')) {
      if(source.kind==RepositoryKind.manga) throw Exception('قوائم M3U للفيديو وليست مستودعات مانجا.');
      final out=<RepoItem>[]; var title='فيديو'; var category='أفلام';
      for(final line in const LineSplitter().convert(body)) {
        final v=line.trim();
        if(v.startsWith('#EXTINF:')) {
          final n=v.lastIndexOf(','); if(n>=0) title=v.substring(n+1).trim();
          final group=RegExp(r'''group-title="([^"]+)"''',caseSensitive:false).firstMatch(v)?.group(1);
          category=group?.trim().isNotEmpty==true?group!.trim():_inferRepoCategory(title);
        }
        else if(_httpUrl(v)&&!v.startsWith('#')) { out.add(RepoItem(title:title,kind:source.kind,streamUrl:v,category:category)); title='فيديو'; category='أفلام'; }
      }
      return out.skip(skip).take(40).toList();
    }
    dynamic data;
    try { data=jsonDecode(body); } catch (_) {}
    if(source.kind==RepositoryKind.manga && data is Map && data['plugins'] is List) {
      final out=<RepoItem>[];
      for(final rawPlugin in (data['plugins'] as List).whereType<Map>()) {
        final p=Map<String,dynamic>.from(rawPlugin);
        final entry=(p['entry']??'').toString();
        if(entry.isEmpty) continue;
        final scriptUri=fetchUri.resolve(entry);
        String home='';
        try {
          final script=await http.get(scriptUri,headers:const {'Accept':'text/javascript,*/*','User-Agent':'LoveVerseReader/1.0'}).timeout(const Duration(seconds:18));
          if(script.statusCode>=200&&script.statusCode<300) {
            final match=RegExp(r'''(?:const|let|var)\s+BASE\s*=\s*["'](https?://[^"']+)["']''').firstMatch(utf8.decode(script.bodyBytes,allowMalformed:true));
            home=match?.group(1)??'';
          }
        } catch (_) {}
        if(!_httpUrl(home)) continue;
        out.add(RepoItem(title:(p['name']??p['id']??'مانجا').toString(),
          kind:RepositoryKind.manga,poster:(p['icon']??'').toString(),
          description:(p['lang']??'all').toString()+' • مزوّد Harbor',
          pageUrl:home,category:(p['lang']??'عربي').toString()));
      }
      if(out.isNotEmpty) return out;
      throw Exception('تم التعرف على Harbor لكن تعذر استخراج مواقع المزوّدات من ملفات الإضافات.');
    }
    if(source.kind==RepositoryKind.manga && data is Map && data['extensionList'] is Map) {
      final extRoot=data['extensionList'] as Map;
      final extensions=extRoot['extensions'];
      if(extensions is List) {
        final out=<RepoItem>[];
        for(final rawExt in extensions.whereType<Map>()) {
          final ext=Map<String,dynamic>.from(rawExt);
          final resources=ext['resources'] is Map?Map<String,dynamic>.from(ext['resources'] as Map):<String,dynamic>{};
          final sources=ext['sources'];
          if(sources is! List) continue;
          for(final rawSource in sources.whereType<Map>()) {
            final sourceData=Map<String,dynamic>.from(rawSource);
            final home=(sourceData['baseUrl']??sourceData['homeUrl']??'').toString();
            if(!_httpUrl(home)) continue;
            out.add(RepoItem(title:(sourceData['name']??ext['name']??'مانجا').toString(),
              kind:RepositoryKind.manga,poster:(resources['iconUrl']??'').toString(),
              description:(sourceData['language']??'all').toString()+' • '+(ext['versionName']??'').toString(),
              pageUrl:home,category:(sourceData['language']??'all').toString()));
          }
        }
        if(out.isNotEmpty) return out;
      }
    }
    if(CompatibleProviderCatalog.isManifest(data)) {
      final providers=CompatibleProviderCatalog.providers(data);
      final out=<RepoItem>[];
      for(final provider in providers) {
        final endpoint=CompatibleProviderCatalog.catalogUri(fetchUri,provider);
        if(endpoint==null) continue;
        try {
          final response=await http.get(endpoint,headers:const {
            'Accept':'application/json',
            'User-Agent':'LoveVerse-CompatibleProvider/1.0'
          }).timeout(const Duration(seconds:20));
          if(response.statusCode<200||response.statusCode>=300) continue;
          final payload=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
          for(final raw in CompatibleProviderCatalog.parseItems(payload)) {
            final mapped=Map<String,dynamic>.from(raw);
            final item=RepoItem.fromMap(mapped,source.kind);
            out.add(RepoItem(
              title:item.title,kind:item.kind,poster:item.poster,
              description:item.description,pageUrl:item.pageUrl,
              streamUrl:item.streamUrl,streamApiUrl:item.streamApiUrl,
              chapters:item.chapters,category:item.category,
              mediaType:item.mediaType,language:item.language,tags:item.tags,
            ));
          }
        } catch (_) {}
      }
      if(out.isEmpty) throw Exception('تم التعرف على صيغة مزوّدات LoveVerse لكن لم تُرجع أي عناوين قابلة للقراءة.');
      return out.skip(skip).take(40).toList();
    }
    if(data is Map && data['resources'] is List && data['catalogs'] is List) {
      return _fetchStremioCatalogs(body,source,skip:skip,searchQuery:searchQuery);
    }
    // CloudStream repository manifests expose metadata in repo.json and
    // plugins.json. This catalog layer never treats .cs3 files as runnable.
    final cloudStreamManifest = CloudStreamRepositoryManifest.parse(data, fetchUri);
    if(cloudStreamManifest != null) {
      final out=<RepoItem>[];
      for(final listUri in cloudStreamManifest.pluginLists) {
        try {
          final response=await http.get(listUri,headers:const {
            'Accept':'application/json',
            'User-Agent':'LoveVerse-ExtensionCatalog/1.0'
          }).timeout(const Duration(seconds:20));
          if(response.statusCode<200||response.statusCode>=300) continue;
          final pluginData=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
          for(final plugin in CloudStreamPluginInfo.parseList(pluginData,listUri)) {
            if(!plugin.isEnabled) continue;
            out.add(RepoItem(
              title:plugin.name,
              kind:source.kind,
              poster:plugin.iconUrl,
              description:'إضافة CloudStream • ${plugin.language} • v${plugin.version} • تحتاج محرك توافق للمصادر',
              pageUrl:plugin.url,
              category:'إضافات CloudStream',
              mediaType:'cloudstream-extension',
              language:plugin.language,
              tags:'${plugin.description} ${plugin.tvTypes.join(' ')} ${plugin.fileHash}',
            ));
          }
        } catch (_) {}
      }
      if(out.isEmpty) throw Exception('تم التعرف على مستودع CloudStream لكن لم نجد إضافات مفعّلة قابلة للقراءة.');
      return out.skip(skip).take(200).toList();
    }
    if(data is Map || data is List) {
      dynamic list=data;
      if(data is Map) {
        // Common generic JSON and OPDS 2.0 collection shapes.
        for(final k in ['items','manga','comics','books','publications','entries','chapters','volumes','results','data','catalog','content']) {
          if(data[k] is List) { list=data[k]; break; }
          if(data[k] is Map) {
            final nested=data[k] as Map;
            for(final nk in ['items','manga','chapters','results','data','publications']) {
              if(nested[nk] is List) { list=nested[nk]; break; }
            }
            if(list is List) break;
          }
        }
      }
      if(list is List) {
        final out=<RepoItem>[];
        for(final e in (list is List ? list.take(2000) : const [])) {
          if(e is Map) {
            final m=Map<String,dynamic>.from(e);
            out.add(RepoItem.fromMap(normalizeOpds2Publication(m,Uri.parse(source.url)),source.kind));
          }
        }
        if(out.isNotEmpty) return out.skip(skip).take(40).toList();
      }
    }
    if(body.startsWith('<') && (body.contains('<feed') || body.contains('<entry'))) {
      try { return _parseOpdsXml(body,source,skip:skip); } catch (_) {}
    }
    if(body.startsWith('<') || RegExp(r'<(html|body|div|a|img)\b',caseSensitive:false).hasMatch(body)) {
      return _parseHtml(body,source,skip:skip);
    }
    throw Exception('الصيغة غير مدعومة حالياً. الصيغ المدعومة: JSON الشائع، OPDS/Atom XML، صفحات HTML القابلة للاستخراج. ملفات الإضافات الثنائية أو المشفّرة تحتاج محوّلاً خاصاً.');
  }
}

class RepositoryHubPage extends StatelessWidget {
  const RepositoryHubPage({super.key,this.tvMode=false});
  final bool tvMode;
  @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:const Text('المستودعات')),body:ListView(padding:const EdgeInsets.all(16),children:[
    _RepoCategory(tvMode:tvMode,kind:RepositoryKind.movies,title:'مستودعات الأفلام والمسلسلات',subtitle:'أفلام • مسلسلات • أنمي • قوائم M3U',icon:Icons.movie_filter,colors:const [Color(0xFF4A2E75),Color(0xFF171A36)]),
    if(!tvMode) const SizedBox(height:14),
    if(!tvMode) _RepoCategory(tvMode:tvMode,kind:RepositoryKind.manga,title:'مستودعات المانجا',subtitle:'مانجا • مانهوا • فصول • قارئ صفحات',icon:Icons.menu_book,colors:const [Color(0xFF174E58),Color(0xFF171A36)]),
    const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('يدعم JSON وOPDS وHTML، وفهارس Harbor، وKeiyoushi عبر نسخة JSON من الفهرس الثنائي. تُعرض مواقع المزوّدات داخل التطبيق مع استخراج صفحات HTML المتاحة؛ الإضافات الثنائية التي تتطلب تشغيل APK/JAR أو محرك JavaScript خاص لا تُنفّذ كإضافات أصلية.',style:TextStyle(color:Colors.white70))))
  ])));
}
class _RepoCategory extends StatelessWidget {
  const _RepoCategory({required this.kind,required this.title,required this.subtitle,required this.icon,required this.colors,this.tvMode=false});
  final RepositoryKind kind; final bool tvMode;final String title,subtitle;final IconData icon;final List<Color> colors;
  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RepositoryCategoryPage(kind: kind,tvMode:tvMode))),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(gradient: LinearGradient(colors: colors)),
          child: Row(children: [
            CircleAvatar(child: Icon(icon)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ])),
            const Icon(Icons.chevron_left),
          ]),
        ),
      ),
    );
  }
}
class RepositoryCategoryPage extends StatefulWidget {
  const RepositoryCategoryPage({super.key,required this.kind,this.tvMode=false});final RepositoryKind kind; final bool tvMode;
  @override State<RepositoryCategoryPage> createState()=>_RepositoryCategoryPageState();
}
class _RepositoryCategoryPageState extends State<RepositoryCategoryPage> {
  List<RepositorySource> sources=[];
  final Map<String,List<RepoItem>> items={};
  final Map<String,String> errors={};
  final Map<String,int> _nextSkip={};
  final Map<String,int> _visibleCounts={};
  final Set<String> _hiddenItems=<String>{};
  final ScrollController _scroll=ScrollController();
  final TextEditingController _search=TextEditingController();
  String _query='';
  String _sourceQuery='';
  final Map<String,DateTime> _lastChecked=<String,DateTime>{};
  final Set<String> _favorites=<String>{};
  final Set<String> _watchlist=<String>{};
  final Map<String,int> _ratings=<String,int>{};
  final List<String> _searchHistory=<String>[];
  String _sortMode='source';
  bool _favoritesOnly=false;
  Timer? _searchDebounce;
  final Set<String> _refreshingSources=<String>{};
  String _category='الكل';
  StreamSubscription<QuerySnapshot<Map<String,dynamic>>>? _sourceSub;
  bool loading=true,_loadingMore=false;
  String get title=>widget.kind==RepositoryKind.movies?'مستودعات الأفلام والمسلسلات':'مستودعات المانجا';

  @override void initState(){super.initState();_scroll.addListener(_onScroll);_loadHidden();_loadPersonalLibrary();_load();}
  Future<void> _loadPersonalLibrary() async {
    final p=await SharedPreferences.getInstance();
    if(!mounted)return;
    setState((){
      _favorites.addAll(p.getStringList('loveverse_repo_favorites_v1')??const <String>[]);
      _watchlist.addAll(p.getStringList('loveverse_repo_watchlist_v1')??const <String>[]);
      _searchHistory.addAll(p.getStringList('loveverse_repo_search_history_v1')??const <String>[]);
      final raw=p.getString('loveverse_repo_ratings_v1');
      if(raw!=null){try{final m=jsonDecode(raw);if(m is Map){for(final e in m.entries){final n=e.value;if(n is num)_ratings[e.key]=n.toInt();}}}catch(_){}}
    });
  }
  Future<void> _persistPersonalLibrary() async {
    final p=await SharedPreferences.getInstance();
    await p.setStringList('loveverse_repo_favorites_v1',_favorites.toList());
    await p.setStringList('loveverse_repo_watchlist_v1',_watchlist.toList());
    await p.setStringList('loveverse_repo_search_history_v1',_searchHistory.take(30).toList());
    await p.setString('loveverse_repo_ratings_v1',jsonEncode(_ratings));
  }
  Future<void> _togglePersonal(Set<String> target,String key,String storage) async {
    setState(()=>target.contains(key)?target.remove(key):target.add(key));
    await _persistPersonalLibrary();
  }
  Future<void> _searchRemoteCatalogs() async {
    final term=_query.trim();
    if(term.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('اكتب اسم فيلم أو مسلسل أولاً.')));return;}
    var searched=0,failed=0;
    for(final source in sources){
      if(!mounted)return;
      try{
        final result=await RepositoryStore.fetch(source,searchQuery:term);
        if(result.isNotEmpty){setState(()=>items[source.id]=_groupSeriesEpisodes(result));searched++;}
      }catch(_){failed++;}
    }
    if(!mounted)return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('اكتمل البحث داخل الكتالوجات: $searched مستودع أعاد نتائج${failed>0?' • تعذر فحص $failed':''}.')));
  }

  Future<void> _addPresetRepositories() async {
    if(widget.kind!=RepositoryKind.movies)return;
    await _refreshSources(RepositoryStore.builtInSources(widget.kind));
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content:Text('تم فحص كتالوجات المكتبة المفتوحة. فهارس CloudStream تعرض بيانات الإضافات فقط؛ تشغيل ملفات cs3 يحتاج محركاً متوافقاً.')));
  }

  Future<void> _recordSearch(String value) async {
    final v=value.trim();if(v.length<2)return;
    _searchHistory.remove(v);_searchHistory.insert(0,v);
    await _persistPersonalLibrary();
  }
  Future<void> _showPersonalLibrary() async {
    final fav=_favorites.toList(),later=_watchlist.toList(),history=_searchHistory.toList();
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(sheet)=>Directionality(
      textDirection:TextDirection.rtl,child:SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('مكتبتي الشخصية',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
          const SizedBox(height:8),
          Text('المفضلة: ${fav.length} • شاهد لاحقاً: ${later.length} • عمليات البحث: ${history.length}'),
          const Divider(),
          const Text('آخر عمليات البحث',style:TextStyle(fontWeight:FontWeight.bold)),
          if(history.isEmpty)const Text('لا يوجد سجل بحث بعد'),
          ...history.take(8).map((q)=>ListTile(dense:true,leading:const Icon(Icons.history),title:Text(q),onTap:(){Navigator.pop(sheet);_search.text=q;setState(()=>_query=q);})),
          Align(alignment:Alignment.centerLeft,child:TextButton(onPressed:()async{_searchHistory.clear();await _persistPersonalLibrary();if(sheet.mounted)Navigator.pop(sheet);if(mounted)setState((){});},child:const Text('مسح سجل البحث'))),
        ],
      )))));
  }
  Future<void> _loadHidden() async { final p=await SharedPreferences.getInstance(); if(mounted)setState(()=>_hiddenItems.addAll(p.getStringList('loveverse_hidden_repo_items_v1')??const <String>[])); }
  String _itemKey(RepoItem e)=>'${e.title}|${e.pageUrl}|${e.streamUrl}|${e.streamApiUrl}';
  Future<void> _hideItem(RepoItem e) async { _hiddenItems.add(_itemKey(e)); final p=await SharedPreferences.getInstance(); await p.setStringList('loveverse_hidden_repo_items_v1',_hiddenItems.toList()); if(mounted)setState((){}); }
  @override void dispose(){_sourceSub?.cancel();_scroll.dispose();_searchDebounce?.cancel();_search.dispose();super.dispose();}
  void _onScroll(){
    if(!_loadingMore&&_scroll.hasClients&&
      _scroll.position.maxScrollExtent-_scroll.position.pixels<520){_loadMore();}
  }

  Future<void> _loadMore() async {
    if(_loadingMore)return;
    _loadingMore=true;
    if(mounted)setState((){});
    try{
      for(final source in sources){
        final all=items[source.id]??const <RepoItem>[];
        final shown=_visibleCounts[source.id]??20;
        if(shown<all.length)_visibleCounts[source.id]=(shown+20).clamp(0,all.length);
      }
      if(mounted)setState((){});
      final pending=sources.where((s)=>_nextSkip.containsKey(s.id)).toList();
      for(final source in pending){
        final skip=_nextSkip[source.id]??20;
        final more=await RepositoryStore.fetch(source,skip:skip);
        if(!mounted)return;
        if(more.isEmpty){_nextSkip.remove(source.id);continue;}
        final old=items[source.id]??const <RepoItem>[];
        final seen=old.map((e)=>'${e.title}|${e.poster}|${e.streamApiUrl}').toSet();
        final unique=more.where((e)=>seen.add('${e.title}|${e.poster}|${e.streamApiUrl}')).toList();
        if(unique.isEmpty){_nextSkip.remove(source.id);}
        else{
          setState(()=>items[source.id]=_groupSeriesEpisodes([...old,...unique]));
          _visibleCounts[source.id]=(_visibleCounts[source.id]??20)+unique.length;
          _nextSkip[source.id]=skip+20;
        }
      }
    }catch(_){}
    finally{_loadingMore=false;if(mounted)setState((){});}
  }

  Future<void> _load() async {
    try{
      final builtIns=RepositoryStore.builtInSources(widget.kind);
      // Starter catalogs work without account creation or Firestore.
      if(FirebaseAuth.instance.currentUser==null){
        if(mounted)setState(()=>sources=builtIns);
        if(mounted)setState(()=>loading=false);
        _refreshSources(builtIns);
        return;
      }
      await RepositoryStore.migrateLegacyIfNeeded();
      await _sourceSub?.cancel();
      _sourceSub=RepositoryStore.watch(widget.kind).listen((snapshot){
        final shared=snapshot.docs.map((d)=>RepositorySource.fromMap(d.data())).toList();
        final next=<RepositorySource>[
          ...builtIns,
          ...shared.where((source)=>!builtIns.any((builtin)=>builtin.url==source.url)),
        ]..sort((a,b)=>a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final previousIds=sources.map((s)=>s.id).toSet();
        if(mounted)setState(()=>sources=next);
        if(loading&&mounted)setState(()=>loading=false);
        final pending=next.where((source)=>!previousIds.contains(source.id)||!items.containsKey(source.id)).toList();
        _refreshSources(pending);
        final current=next.map((s)=>s.id).toSet();
        items.removeWhere((id,_)=>!current.contains(id));
        errors.removeWhere((id,_)=>!current.contains(id));
      },onError:(Object error){
        if(mounted)setState(()=>errors['shared']='تعذر تحميل المستودعات المشتركة: $error');
      });
    }catch(error){
      if(mounted)setState((){loading=false;errors['shared']='تعذر الاتصال بالمستودعات المشتركة: $error';});
    }
  }

  Future<void> _add() async {
    final name=TextEditingController(),url=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(c)=>Directionality(
      textDirection:TextDirection.rtl,child:AlertDialog(
        title:const Text('إضافة مستودع مشترك'),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          TextField(controller:name,decoration:const InputDecoration(labelText:'اسم المستودع')),
          TextField(controller:url,decoration:const InputDecoration(labelText:'رابط JSON أو M3U أو Harbor أو فهرس مانجا'),keyboardType:TextInputType.url),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),
          FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('إضافة للجميع')),
        ],
      )));
    if(ok!=true)return;
    if(name.text.trim().isEmpty||!_httpUrl(url.text)){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('أدخل اسماً ورابط HTTP صحيحاً')));
      return;
    }
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null)return;
    final source=RepositorySource(
      id:'${uid}_${DateTime.now().microsecondsSinceEpoch}',
      name:name.text.trim(),url:url.text.trim(),kind:widget.kind,ownerUid:uid);
    try{
      await RepositoryStore.add(source);
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('انضاف المستودع للمكتبة المشتركة، وراح يظهر لباقي الأعضاء.')));
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('تعذرت إضافة المستودع: $error')));
    }
  }

  Future<void> _refreshSources(List<RepositorySource> pending) async {
    for(final source in pending){if(!mounted)return;await _refresh(source);}
  }

  Future<void> _refresh(RepositorySource source) async {
    if(!_refreshingSources.add(source.id))return;
    try{
      final result=await RepositoryStore.fetch(source);
      _lastChecked[source.id]=DateTime.now();
      if(mounted)setState((){
        items[source.id]=_groupSeriesEpisodes(result);
        _visibleCounts[source.id]=result.length<20?result.length:20;
        errors.remove(source.id);
        if(result.any((x)=>x.streamApiUrl.isNotEmpty))_nextSkip[source.id]=20;
        else if(result.length>=40)_nextSkip[source.id]=40;
        else _nextSkip.remove(source.id);
      });
    }catch(error){
      _lastChecked[source.id]=DateTime.now();
      if(mounted)setState(()=>errors[source.id]=error.toString());
    }finally{_refreshingSources.remove(source.id);}
  }

  Future<void> _showSourceDetails(RepositorySource source) async {
    final list=items[source.id]??const <RepoItem>[];
    final error=errors[source.id];
    final last=_lastChecked[source.id];
    final movies=list.where((e)=>e.mediaType=='movie').length;
    final series=list.where((e)=>e.mediaType=='series').length;
    final anime=list.where((e)=>_repoCategoryMatches(e,'أنمي')).length;
    await showModalBottomSheet<void>(
      context:context,
      isScrollControlled:true,
      builder:(sheet)=>Directionality(
        textDirection:TextDirection.rtl,
        child:SafeArea(child:Padding(
          padding:const EdgeInsets.all(20),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[
              const CircleAvatar(child:Icon(Icons.dns_outlined)),
              const SizedBox(width:12),
              Expanded(child:Text(source.name,style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold))),
              IconButton(onPressed:()=>Navigator.pop(sheet),icon:const Icon(Icons.close)),
            ]),
            const SizedBox(height:12),
            Text(source.url,style:const TextStyle(fontSize:12,color:Colors.white60)),
            const SizedBox(height:14),
            Wrap(spacing:8,runSpacing:8,children:[
              Chip(avatar:const Icon(Icons.video_library_outlined,size:17),label:Text('${list.length} عنصر')),
              Chip(avatar:const Icon(Icons.movie_outlined,size:17),label:Text('$movies فيلم')),
              Chip(avatar:const Icon(Icons.tv_outlined,size:17),label:Text('$series مسلسل')),
              Chip(avatar:const Icon(Icons.animation_outlined,size:17),label:Text('$anime أنمي')),
            ]),
            ListTile(
              contentPadding:EdgeInsets.zero,
              leading:Icon(error==null?Icons.check_circle_outline:Icons.error_outline,color:error==null?Colors.greenAccent:Colors.orangeAccent),
              title:Text(error==null?'آخر فحص ناجح':'آخر فحص واجه مشكلة'),
              subtitle:Text(last==null?'لم يُسجل فحص بعد':last.toLocal().toString()),
            ),
            if(error!=null)Text(error,style:const TextStyle(color:Colors.orangeAccent)),
            Row(children:[
              Expanded(child:OutlinedButton.icon(onPressed:()async{await Clipboard.setData(ClipboardData(text:source.url));if(sheet.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم نسخ رابط المستودع')));},icon:const Icon(Icons.copy),label:const Text('نسخ الرابط'))),
              const SizedBox(width:8),
              Expanded(child:FilledButton.icon(onPressed:(){Navigator.pop(sheet);_refresh(source);},icon:const Icon(Icons.refresh),label:const Text('فحص الآن'))),
            ]),
          ]),
        )),
      ),
    );
  }

  Future<void> _delete(RepositorySource source) async {
    try{
      await RepositoryStore.delete(source);
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('الحذف متاح لصاحب المستودع أو الإدارة فقط: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final allItems=items.values.expand((x)=>x).toList();
    final query=_normalizeRepoSearch(_query);
    final sourceQuery=_normalizeRepoSearch(_sourceQuery);
    final filteredSources=sources.where((s)=>_normalizeRepoSearch(s.name+' '+s.url).contains(sourceQuery)).toList();
    final totalItems=allItems.length;
    final healthySources=sources.where((s)=>!errors.containsKey(s.id)&&items.containsKey(s.id)).length;
    final categories=widget.kind==RepositoryKind.movies?_movieSections:<String>['الكل',...allItems.map((e)=>e.category).where((e)=>e.isNotEmpty).toSet()];
    return Directionality(
      textDirection:TextDirection.rtl,
      child:Scaffold(
        appBar:AppBar(title:Text(title),actions:[
          IconButton(onPressed:_add,icon:const Icon(Icons.add_link)),
          if(widget.kind==RepositoryKind.movies)IconButton(tooltip:'فحص مصادر المكتبة المفتوحة',onPressed:_addPresetRepositories,icon:const Icon(Icons.library_add)),
          IconButton(tooltip:'مكتبتي الشخصية',onPressed:_showPersonalLibrary,icon:const Icon(Icons.bookmarks_outlined)),
          IconButton(onPressed:()=>sources.forEach(_refresh),icon:const Icon(Icons.refresh)),
        ]),
        floatingActionButton:FloatingActionButton.extended(
          onPressed:_add,icon:const Icon(Icons.add),label:const Text('إضافة مستودع للجميع')),
        body:loading
          ? const Center(child:CircularProgressIndicator())
          : sources.isEmpty
            ? Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(
                mainAxisSize:MainAxisSize.min,children:[
                  const Icon(Icons.dns_outlined,size:54,color:_repoAccent),
                  const SizedBox(height:12),
                  const Text('ماكو مستودعات مشتركة بعد. أضف رابطاً حتى يظهر عند كل الأعضاء.'),
                  const SizedBox(height:12),
                  FilledButton.icon(onPressed:_add,icon:const Icon(Icons.add_link),label:const Text('إضافة مستودع')),
                ])))
            : ListView(
                controller:_scroll,padding:const EdgeInsets.all(12),
                children:[
                  Card(color:const Color(0xFF211C38),child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
                    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      const Text('مركز المستودعات',style:TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
                      Text('${sources.length} مستودع • $totalItems عنصر محمّل',style:const TextStyle(color:Colors.white60,fontSize:12)),
                    ])),
                    Column(children:[Text('$healthySources',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold,color:Colors.greenAccent)),const Text('جاهز',style:TextStyle(fontSize:11,color:Colors.white60))]),
                  ]))),
                  TextField(onChanged:(value)=>setState(()=>_sourceQuery=value.trim()),decoration:const InputDecoration(prefixIcon:Icon(Icons.dns_outlined),hintText:'ابحث باسم المستودع أو رابطه')),
                  const SizedBox(height:8),
                  TextField(controller:_search,onChanged:(value){_searchDebounce?.cancel();_searchDebounce=Timer(const Duration(milliseconds:250),(){if(mounted){setState(()=>_query=value.trim().toLowerCase());_recordSearch(value);}});},decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'ابحث عن فيلم أو مسلسل أو أنمي',suffixIcon:IconButton(tooltip:'بحث داخل كتالوجات الإضافات',onPressed:_searchRemoteCatalogs,icon:const Icon(Icons.travel_explore)))),
                  if(widget.kind==RepositoryKind.movies)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Wrap(spacing:6,runSpacing:5,children:categories.map((c)=>ChoiceChip(label:Text(c),selected:_category==c,onSelected:(_)=>setState(()=>_category=c))).toList())),
                  Wrap(spacing:8,runSpacing:6,children:[
                    FilterChip(label:const Text('المفضلة فقط'),selected:_favoritesOnly,onSelected:(v)=>setState(()=>_favoritesOnly=v),avatar:const Icon(Icons.favorite,size:16)),
                    ChoiceChip(label:const Text('ترتيب المستودعات'),selected:_sortMode=='source',onSelected:(_)=>setState(()=>_sortMode='source')),
                    ChoiceChip(label:const Text('الأعلى تقييماً'),selected:_sortMode=='rating',onSelected:(_)=>setState(()=>_sortMode='rating')),
                    ChoiceChip(label:const Text('أبجدياً'),selected:_sortMode=='alpha',onSelected:(_)=>setState(()=>_sortMode='alpha')),
                  ]),
                  if(errors.containsKey('shared'))Padding(
                    padding:const EdgeInsets.all(8),child:Text(errors['shared']!,style:const TextStyle(color:Colors.orangeAccent))),
                  ...filteredSources.map((source){
                    final list=items[source.id]??const <RepoItem>[];
                    final visible=(_visibleCounts[source.id]??20).clamp(0,list.length);
                    final queryItems=list.where((e)=>!_hiddenItems.contains(_itemKey(e))&&_repoMatches(e,query)&&_repoCategoryMatches(e,_category)&&(!_favoritesOnly||_favorites.contains(_itemKey(e)))).toList();
                    if(_sortMode=='rating')queryItems.sort((a,b)=>(_ratings[_itemKey(b)]??0).compareTo(_ratings[_itemKey(a)]??0));
                    if(_sortMode=='alpha')queryItems.sort((a,b)=>a.title.toLowerCase().compareTo(b.title.toLowerCase()));
                    final displayItems=queryItems.take(visible).toList(growable:false);
                    final mangaItems=list.where((e)=>_repoMatches(e,query)).take(visible).toList(growable:false);
                    final error=errors[source.id];
                    return Card(
                      child:ExpansionTile(
                        initiallyExpanded:true,
                        leading:CircleAvatar(backgroundColor:error==null?const Color(0xFF284B43):const Color(0xFF553B35),child:Icon(error==null?Icons.dns:Icons.warning_amber_rounded,color:error==null?Colors.greenAccent:Colors.orangeAccent)),
                        title:Text(source.name,style:const TextStyle(fontWeight:FontWeight.bold)),
                        subtitle:Text(error??'${list.length} عنصر • ${_refreshingSources.contains(source.id)?'جاري الفحص':'اضغط لاستعراض المحتوى'}',maxLines:1,overflow:TextOverflow.ellipsis),
                        children:[
                          Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
                            Expanded(child:Text(source.url,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white54))),
                            IconButton(tooltip:'تفاصيل المستودع',onPressed:()=>_showSourceDetails(source),icon:const Icon(Icons.info_outline)),
                            IconButton(tooltip:'فحص المستودع',onPressed:()=>_refresh(source),icon:_refreshingSources.contains(source.id)?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.refresh)),
                            if(source.ownerUid==FirebaseAuth.instance.currentUser?.uid||
                              FirebaseAuth.instance.currentUser?.email?.toLowerCase()=='husinalzerjaoe@gmail.com')
                              IconButton(onPressed:()=>_delete(source),icon:const Icon(Icons.delete_outline)),
                          ])),
                          if(error!=null)Padding(padding:const EdgeInsets.all(10),child:Text(error,style:const TextStyle(color:Colors.orangeAccent))),
                          if(list.isEmpty&&error==null)const Padding(
                            padding:EdgeInsets.all(18),child:Center(child:CircularProgressIndicator())),
                          if(widget.kind==RepositoryKind.movies)
                            GridView.builder(
                              shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
                              padding:const EdgeInsets.fromLTRB(10,4,10,14),
                              itemCount:displayItems.length,
                              gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount:2,childAspectRatio:.57,crossAxisSpacing:12,mainAxisSpacing:14),
                              itemBuilder:(context,index){
                                final item=displayItems[index];
                                final key=_itemKey(item);
                                return Card(clipBehavior:Clip.antiAlias,color:const Color(0xFF211C38),child:InkWell(
                                  onTap:()async{
                                    await showModalBottomSheet<void>(context:context,showDragHandle:true,builder:(sheet)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:Wrap(children:[
                                      ListTile(title:Text(item.title,style:const TextStyle(fontWeight:FontWeight.bold))),
                                      ListTile(leading:Icon(_favorites.contains(key)?Icons.favorite:Icons.favorite_border),title:Text(_favorites.contains(key)?'إزالة من المفضلة':'إضافة للمفضلة'),onTap:(){Navigator.pop(sheet);_togglePersonal(_favorites,key,'favorites');}),
                                      ListTile(leading:Icon(_watchlist.contains(key)?Icons.bookmark:Icons.bookmark_add_outlined),title:Text(_watchlist.contains(key)?'إزالة من شاهد لاحقاً':'إضافة إلى شاهد لاحقاً'),onTap:(){Navigator.pop(sheet);_togglePersonal(_watchlist,key,'watchlist');}),
                                      ListTile(leading:const Icon(Icons.star_rate),title:const Text('قيّم هذا العمل'),subtitle:Row(children:List.generate(5,(i)=>IconButton(onPressed:(){setState(()=>_ratings[key]=i+1);_persistPersonalLibrary();Navigator.pop(sheet);},icon:Icon(Icons.star,color:i<(_ratings[key]??0)?Colors.amber:Colors.white38))))),
                                      ListTile(leading:const Icon(Icons.info_outline),title:const Text('التفاصيل والتشغيل'),onTap:(){Navigator.pop(sheet);Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMoviePage(item:item,tvMode:widget.tvMode)));}),
                                    ]))));
                                  },
                                  child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                                    Expanded(child:Stack(fit:StackFit.expand,children:[
                                      item.poster.startsWith('http')
                                        ? Image.network(item.poster,cacheWidth:480,fit:BoxFit.cover,
                                            errorBuilder:(_,__,___)=>const ColoredBox(color:Color(0xFF302747),child:Icon(Icons.movie,size:46,color:_repoAccent)))
                                        : const ColoredBox(color:Color(0xFF302747),child:Icon(Icons.movie,size:46,color:_repoAccent)),
                                      Positioned(top:6,left:6,child:Material(color:Colors.black87,shape:const CircleBorder(),child:IconButton(
                                        visualDensity:VisualDensity.compact,iconSize:19,
                                        onPressed:()=>_togglePersonal(_favorites,key,'favorites'),
                                        icon:Icon(_favorites.contains(key)?Icons.favorite:Icons.favorite_border,color:_favorites.contains(key)?Colors.pinkAccent:Colors.white),
                                      ))),
                                      Positioned(top:6,right:6,child:Material(color:Colors.black87,shape:const CircleBorder(),child:IconButton(
                                        visualDensity:VisualDensity.compact,iconSize:19,
                                        onPressed:()=>_togglePersonal(_watchlist,key,'watchlist'),
                                        icon:Icon(_watchlist.contains(key)?Icons.bookmark:Icons.bookmark_add_outlined,color:_watchlist.contains(key)?Colors.amber:Colors.white),
                                      ))),
                                      Positioned(bottom:8,left:8,child:Container(
                                        padding:const EdgeInsets.all(7),decoration:BoxDecoration(color:Colors.black87,borderRadius:BorderRadius.circular(30)),
                                        child:const Icon(Icons.play_arrow,color:Colors.white,size:20))),
                                    ])),
                                    Padding(padding:const EdgeInsets.fromLTRB(9,8,9,10),child:Column(
                                      crossAxisAlignment:CrossAxisAlignment.start,children:[
                                        Row(children:[Expanded(child:Text(item.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:14))),PopupMenuButton<String>(tooltip:'إدارة العنوان',onSelected:(v){if(v=='hide')_hideItem(item);},itemBuilder:(_)=>const [PopupMenuItem(value:'hide',child:Text('إخفاء هذا العنوان من مكتبتي'))])]),
                                        if((_ratings[key]??0)>0)Padding(padding:const EdgeInsets.only(top:3),child:Text('تقييمك: ${'★'*(_ratings[key]??0)}',style:const TextStyle(color:Colors.amber,fontSize:11))),
                                        if(item.description.isNotEmpty)Padding(padding:const EdgeInsets.only(top:4),
                                          child:Text(item.description,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white60))),
                                      ])),
                                  ])));
                              },
                            )
                          else
                            ...mangaItems.map((item)=>ListTile(
                              leading:item.poster.startsWith('http')
                                ?Image.network(item.poster,width:55,height:72,cacheWidth:180,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Icon(Icons.menu_book))
                                :const Icon(Icons.menu_book),
                              title:Text(item.title),subtitle:Text(item.description,maxLines:2,overflow:TextOverflow.ellipsis),
                              onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMangaPage(item:item))),
                            )),
                          if(_loadingMore)const Padding(padding:EdgeInsets.all(12),child:Center(
                            child:SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2)))),
                        ],
                      ),
                    );
                  }),
                ],
              ),
      ),
    );
  }
}
class RepositoryMoviePage extends StatefulWidget {
  const RepositoryMoviePage({super.key,required this.item,this.tvMode=false});
  final RepoItem item; final bool tvMode;
  @override State<RepositoryMoviePage> createState()=>_RepositoryMoviePageState();
}
class _RepositoryMoviePageState extends State<RepositoryMoviePage> {
  bool loading=false,episodesLoading=false;
  List<Map<String,dynamic>> streams=[];
  List<RepoChapter> episodes=[];
  List<RepoItem> providerTitles=[];
  String? error;
  bool get _isAnime3rbExtension => widget.item.mediaType=='cloudstream-extension' && Anime3rbAdapter.matchesPlugin(widget.item.title);
  bool get _isAnime3rbTitle => widget.item.mediaType=='anime3rb-title';
  @override void initState(){super.initState();if(_isAnime3rbExtension)_loadAnime3rbHome();else if(_isAnime3rbTitle)_loadAnime3rbEpisodes();else if(widget.item.chapters.isEmpty&&widget.item.streamApiUrl.isNotEmpty&&widget.item.pageUrl.isNotEmpty)_loadEpisodes();}

  Future<void> _loadAnime3rbHome() async {
    setState(()=>episodesLoading=true);
    try {
      final uri=Uri.parse(Anime3rbAdapter.site);
      final response=await http.get(uri,headers:const {
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent
      }).timeout(const Duration(seconds:25));
      if(response.statusCode<200||response.statusCode>=400) throw Exception('HTTP ${response.statusCode}');
      final found=Anime3rbAdapter.parseHome(utf8.decode(response.bodyBytes,allowMalformed:true),uri);
      if(found.isEmpty) throw Exception('الموقع لم يُرجع بطاقات أنمي قابلة للقراءة.');
      if(mounted)setState(()=>providerTitles=found.map((x)=>RepoItem(
        title:x.title,kind:RepositoryKind.movies,poster:x.poster,
        description:x.latestEpisode,pageUrl:x.url,mediaType:'anime3rb-title',
        category:'أنمي',language:'ar')).toList());
    } catch(e) { if(mounted)setState(()=>error='تعذر تحميل أنميات Anime3rb: $e'); }
    finally { if(mounted)setState(()=>episodesLoading=false); }
  }

  Future<void> _loadAnime3rbEpisodes() async {
    if(!_httpUrl(widget.item.pageUrl)) return;
    setState(()=>episodesLoading=true);
    try {
      final uri=Uri.parse(widget.item.pageUrl);
      final response=await http.get(uri,headers:const {
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent
      }).timeout(const Duration(seconds:25));
      if(response.statusCode<200||response.statusCode>=400) throw Exception('HTTP ${response.statusCode}');
      final found=Anime3rbAdapter.parseEpisodes(utf8.decode(response.bodyBytes,allowMalformed:true),uri);
      if(found.isEmpty) throw Exception('لم نعثر على حلقات قابلة للقراءة في صفحة هذا الأنمي.');
      if(mounted)setState(()=>episodes=found.map((x)=>RepoChapter(x.title,x.url)).toList());
    } catch(e) { if(mounted)setState(()=>error='تعذر تحميل الحلقات: $e'); }
    finally { if(mounted)setState(()=>episodesLoading=false); }
  }

  Future<void> _playAnime3rbEpisode(RepoChapter episode) async {
    if(!_httpUrl(episode.url)) return;
    setState(()=>loading=true);
    try {
      final episodeUri=Uri.parse(episode.url);
      final page=await http.get(episodeUri,headers:const {
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent
      }).timeout(const Duration(seconds:25));
      if(page.statusCode<200||page.statusCode>=400) throw Exception('HTTP ${page.statusCode}');
      final playerUrl=Anime3rbAdapter.parsePlayerUrl(
        utf8.decode(page.bodyBytes,allowMalformed:true),episodeUri);
      if(playerUrl==null) throw Exception('صفحة الحلقة لم تعرض مشغّل فيديو معروفاً.');
      final playerUri=Uri.parse(playerUrl);
      final playerResponse=await http.get(playerUri,headers:{
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent,
        'Referer':Anime3rbAdapter.site,
      }).timeout(const Duration(seconds:25));
      if(playerResponse.statusCode<200||playerResponse.statusCode>=400) throw Exception('HTTP ${playerResponse.statusCode}');
      final streams=Anime3rbAdapter.parsePlayerSources(
        utf8.decode(playerResponse.bodyBytes,allowMalformed:true),playerUri);
      if(streams.isEmpty) throw Exception('لم يعرض الموقع روابط مجانية قابلة للتشغيل لهذه الحلقة.');
      if(!mounted)return;
      final selected=await showModalBottomSheet<Anime3rbStream>(
        context:context,showDragHandle:true,
        builder:(sheet)=>Directionality(textDirection:TextDirection.rtl,
          child:SafeArea(child:ListView(shrinkWrap:true,children:[
            ListTile(title:Text(episode.title),subtitle:const Text('مصادر المشاهدة المتاحة')),
            ...streams.map((stream)=>ListTile(
              leading:const Icon(Icons.play_circle_outline),
              title:Text(stream.label),
              subtitle:Text(stream.quality>0?'جودة ${stream.quality}p':'مصدر متاح'),
              onTap:()=>Navigator.pop(sheet,stream),
            )),
          ]))));
      if(selected!=null&&mounted) {
        Navigator.push(context,MaterialPageRoute(builder:(_)=>
          UniversalMediaPlayerPage(
            initialUrl:selected.url,
            title:'${widget.item.title} • ${episode.title}',
            initialReferer:Anime3rbAdapter.playerReferer,
            initialUserAgent:Anime3rbAdapter.userAgent,
            allowAlternateEngine:true,
          )));
      }
    } catch(e) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('تعذر استخراج رابط الحلقة: $e')));
    } finally { if(mounted)setState(()=>loading=false); }
  }

  Future<void> _loadEpisodes() async {
    if(episodesLoading||widget.item.pageUrl.isEmpty)return;
    setState(()=>episodesLoading=true);
    try{
      final r=await http.get(Uri.parse(widget.item.pageUrl),headers:const {'Accept':'application/json','User-Agent':'LoveVerse-Stremio/1.0'}).timeout(const Duration(seconds:18));
      if(r.statusCode<200||r.statusCode>=300)throw Exception('HTTP ${r.statusCode}');
      final data=jsonDecode(utf8.decode(r.bodyBytes,allowMalformed:true));
      final meta=data is Map?(data['meta'] is Map?data['meta']:data):null;
      final raw=meta is Map?(meta['videos']??meta['episodes']):null;
      if(raw is List){
        final base=Uri.parse(widget.item.streamApiUrl);
        final found=<RepoChapter>[];
        for(final e in raw.whereType<Map>()){
          final id=(e['id']??'').toString();if(id.isEmpty)continue;
          final label=(e['title']??e['name']??'').toString();
          final season=(e['season']??'').toString(),number=(e['episode']??'').toString();
          final title=label.isNotEmpty?label:'${season.isEmpty?'':'الموسم $season • '}الحلقة $number';
          // Replace only the final stream ID path segment. Passing an already
          // percent-encoded ID through Uri.replace(path: ...) double-encodes
          // colons (for example %3A becomes %253A), so Stremio providers
          // cannot match episode IDs and return an empty streams list.
          final segments=base.pathSegments.toList();
          if(segments.isEmpty) continue;
          segments[segments.length-1]='$id.json';
          final endpoint=base.replace(pathSegments:segments).toString();
          found.add(RepoChapter(title,endpoint,streamApiUrl:endpoint));
        }
        if(mounted)setState(()=>episodes=found);
      }
    }catch(e){if(mounted)setState(()=>error='تعذر تحميل قائمة الحلقات: $e');}
    finally{if(mounted)setState(()=>episodesLoading=false);}
  }
  Future<void> _playEpisode(RepoChapter episode) async {
    final endpoint=episode.streamApiUrl.isNotEmpty?episode.streamApiUrl:episode.url;
    if(!_httpUrl(endpoint))return;
    try{
      setState(()=>loading=true);
      final r=await http.get(Uri.parse(endpoint),headers:const {'Accept':'application/json','User-Agent':'LoveVerse-Stremio/1.0'}).timeout(const Duration(seconds:20));
      if(r.statusCode<200||r.statusCode>=300)throw Exception('HTTP ${r.statusCode}');
      final data=jsonDecode(utf8.decode(r.bodyBytes,allowMalformed:true));
      final raw=data is Map?data['streams']:null;
      final found=raw is List?raw.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).where((e)=>_httpUrl(_resolvedStreamUrl(e))).toList():<Map<String,dynamic>>[];
      if(found.isEmpty)throw Exception('لم يعثر المستودع على رابط تشغيل لهذه الحلقة.');
      if(!mounted)return;
      final chosen=await showModalBottomSheet<Map<String,dynamic>>(context:context,showDragHandle:true,builder:(c)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:ListView(shrinkWrap:true,children:[ListTile(title:Text(episode.title),subtitle:const Text('اختَر سيرفر الحلقة')),...found.map((v){return ListTile(leading:const Icon(Icons.play_circle_outline),title:Text((v['name']??v['title']??v['description']??'سيرفر تشغيل').toString()),onTap:()=>Navigator.pop(c,v));})]))));
      if(chosen!=null&&mounted){
        final chosenUrl=_resolvedStreamUrl(chosen);
        final canSync=_syncable(chosenUrl);
        final mode=await showModalBottomSheet<String>(
          context:context,showDragHandle:true,
          builder:(c)=>Directionality(textDirection:TextDirection.rtl,
            child:SafeArea(child:Wrap(children:[
              ListTile(title:Text(episode.title),subtitle:const Text('اختَر طريقة المشاهدة')),
              ListTile(leading:const Icon(Icons.play_arrow),title:const Text('مشاهدة عادية'),subtitle:const Text('تشغيل الحلقة على جهازك فقط'),onTap:()=>Navigator.pop(c,'normal')),
              if(canSync&&!widget.tvMode)ListTile(leading:const Icon(Icons.groups),title:const Text('إنشاء غرفة متزامنة'),subtitle:const Text('شاهد الحلقة مع الآخرين بنفس الوقت'),onTap:()=>Navigator.pop(c,'sync')),
            ]))));
        if(!mounted||mode==null)return;
        if(mode=='sync'){
          Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(
            initialUrl:chosenUrl,initialName:'${widget.item.title} • ${episode.title}',
            cinemaMode:true,
            forceDirect:UniversalMediaLink.classify(chosenUrl)==MediaLinkKind.direct)));
        }else{
          _play(chosenUrl,headers:StremioStreamHeaders.fromStream(chosen));
        }
      }
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر تشغيل الحلقة: $e')));}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> _play(String url,{String referer='',String userAgent='',Map<String,String> headers=const {}}) async {
    if(!_httpUrl(url))return;
    final mode=await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(c)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:Wrap(children:[
      const ListTile(title:Text('اختَر طريقة التشغيل')),
      ListTile(leading:const Icon(Icons.play_circle_outline),title:const Text('المشغّل الاعتيادي'),subtitle:const Text('تشغيل الفيديو داخل التطبيق'),onTap:()=>Navigator.pop(c,'normal')),
      ListTile(leading:const Icon(Icons.web),title:const Text('صفحة السيرفر'),subtitle:const Text('فتح صفحة الموقع داخل التطبيق'),onTap:()=>Navigator.pop(c,'server')),
      ListTile(leading:const Icon(Icons.open_in_browser),title:const Text('متصفح خارجي'),onTap:()=>Navigator.pop(c,'external')),
    ]))));
    if(!mounted||mode==null)return;
    if(mode=='external'){await launchUrl(Uri.parse(url),mode:LaunchMode.externalApplication);return;}
    Navigator.push(context,MaterialPageRoute(builder:(_)=>UniversalMediaPlayerPage(initialUrl:url,title:widget.item.title,forceWeb:mode=='server',initialReferer:referer,initialUserAgent:userAgent,initialHeaders:headers,allowAlternateEngine:true)));
  }
  bool _syncable(String url,{String ytId=''})=>ytId.trim().isNotEmpty||(_httpUrl(url)&&UniversalMediaLink.classify(url)!=MediaLinkKind.invalid);
  String _resolvedStreamUrl(Map<String,dynamic> s){final yt=(s['ytId']??'').toString().trim();if(yt.isNotEmpty)return 'https://www.youtube.com/watch?v=$yt';final primary=(s['url']??'').toString().trim(),external=(s['externalUrl']??'').toString().trim();if(_httpUrl(primary))return primary;if(_httpUrl(external))return external;return primary.isNotEmpty?primary:external;}
  Future<void> _loadStreams() async {
    if(widget.item.streamApiUrl.isEmpty) return;
    setState(()=>loading=true);
    try {
      final r=await http.get(Uri.parse(widget.item.streamApiUrl),headers:const {'Accept':'application/json','User-Agent':'LoveVerse-Stremio/1.0'}).timeout(const Duration(seconds:25));
      if(r.statusCode<200||r.statusCode>=300) throw Exception('HTTP ${r.statusCode}');
      final data=jsonDecode(utf8.decode(r.bodyBytes,allowMalformed:true));
      final raw=data is Map ? data['streams'] : null;
      if(raw is! List) throw Exception('الإضافة لم تُرجع قائمة روابط تشغيل.');
      final found=raw.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).where((e)=>
        _httpUrl(_resolvedStreamUrl(e))
      ).toList();
      if(found.isEmpty) throw Exception('لم تُرجع الإضافة روابط تشغيل مباشرة متوافقة.');
      if(mounted)setState(()=>streams=found);
    } catch(e) { if(mounted)setState(()=>error=e.toString()); }
    finally { if(mounted)setState(()=>loading=false); }
  }
  @override Widget build(BuildContext context) {
    final item=widget.item;
    final direct=item.streamUrl;
    return Directionality(textDirection:TextDirection.rtl,child:Scaffold(
      appBar:AppBar(title:Text(item.title)),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        if(item.poster.startsWith('http'))Image.network(item.poster,height:210,fit:BoxFit.cover),
        Text(item.title,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
        Text(item.description),
        if(item.mediaType=='cloudstream-extension'&&!_isAnime3rbExtension)Card(color:const Color(0xFF4A3822),child:Padding(padding:const EdgeInsets.all(12),child:Text('تم اكتشاف بيانات هذه الإضافة من مستودع CloudStream. هذا المزوّد لا يملك موائم استخراج مخصصاً بعد؛ لن نعرضه كسيرفر تشغيل وهمي.',style:const TextStyle(color:Colors.orangeAccent)))),
        if(_isAnime3rbExtension)const Card(child:Padding(padding:EdgeInsets.all(12),child:Text('موائم Anime3rb: قراءة قائمة الأنميات والحلقات واستخراج المصادر المجانية المتاحة.'))),
        if(episodesLoading)const Padding(padding:EdgeInsets.all(16),child:Center(child:CircularProgressIndicator())),

        if(providerTitles.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text('أنميات Anime3rb (${providerTitles.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
        ...providerTitles.map((title)=>Card(child:ListTile(
          leading:title.poster.startsWith('http')?Image.network(title.poster,width:48,height:64,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Icon(Icons.animation)):const Icon(Icons.animation),
          title:Text(title.title),subtitle:Text(title.description.isEmpty?'فتح قائمة الحلقات':title.description),
          trailing:const Icon(Icons.chevron_left),
          onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMoviePage(item:title,tvMode:widget.tvMode))),
        ))),

        if(episodes.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text('الحلقات (${episodes.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
        ...episodes.map((episode)=>Card(child:ListTile(leading:const Icon(Icons.play_circle_fill,color:_repoAccent),title:Text(episode.title),subtitle:const Text('تشغيل الحلقة'),trailing:const Icon(Icons.chevron_left),onTap:()=>_isAnime3rbTitle?_playAnime3rbEpisode(episode):_playEpisode(episode)))),
        ...item.chapters.map((c)=>ListTile(title:Text(c.title),onTap:()=>c.streamApiUrl.isNotEmpty?_playEpisode(c):_play(c.url))),
        if(item.streamApiUrl.isNotEmpty) FilledButton.icon(
          onPressed:loading?null:_loadStreams,
          icon:loading?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.play_arrow),
          label:Text(loading?'جاري جلب روابط التشغيل':'جلب روابط التشغيل من الإضافة'),
        ),
        if(error!=null) Text(error!,style:const TextStyle(color:Colors.orangeAccent)),
        ...streams.map((s) {
          final url=_resolvedStreamUrl(s),yt=(s['ytId']??'').toString();
          final label=(s['name']??s['title']??s['description']??'سيرفر تشغيل').toString();
          final syncable=_syncable(url,ytId:yt);
          return Card(child:Padding(padding:const EdgeInsets.symmetric(horizontal:8,vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            ListTile(title:Text(label),subtitle:Text(!syncable?'رابط سيرفر غير صالح':UniversalMediaLink.classify(url)==MediaLinkKind.direct?'رابط فيديو مباشر — مزامنة كاملة':'محوّل صفحة موقع — يتزامن إذا كشف مشغّل HTML5'),leading:const Icon(Icons.dns,color:_repoAccent)),
            Row(children:[
              Expanded(child:FilledButton.icon(onPressed:()=>_play(url),icon:const Icon(Icons.play_arrow),label:const Text('تشغيل'))),
              if(syncable&&!widget.tvMode)const SizedBox(width:8),
              if(syncable&&!widget.tvMode)Expanded(child:OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:url,initialName:item.title,cinemaMode:true,forceDirect:UniversalMediaLink.classify(url)==MediaLinkKind.direct))),icon:const Icon(Icons.groups),label:const Text('غرفة متزامنة'))),
            ]),
          ])));
        }),
        if(_httpUrl(direct))FilledButton.icon(onPressed:()=>_play(direct),icon:const Icon(Icons.play_arrow),label:const Text('مشاهدة داخل التطبيق')),
        if(_httpUrl(direct)&&_syncable(direct)&&!widget.tvMode)OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:direct,initialName:item.title,cinemaMode:true,forceDirect:UniversalMediaLink.classify(direct)==MediaLinkKind.direct))),icon:const Icon(Icons.groups),label:const Text('مشاهدة متزامنة')),
        if(direct.isEmpty && item.streamApiUrl.isEmpty)const Text('المستودع لم يوفّر رابط فيديو مباشر لهذا العنوان. افتح تفاصيل العمل أو اختر مزوّداً من روابط التشغيل.')
      ])
    ));
  }
}
class RepositoryMangaPage extends StatelessWidget {
  const RepositoryMangaPage({super.key,required this.item});final RepoItem item;
  Future<void> _loadChapters(BuildContext context) async {
    try {
      final pageUri=Uri.tryParse(item.pageUrl);
      final mangaDexMatch=pageUri!=null&&pageUri.host.toLowerCase()=='mangadex.org'
          ? RegExp(r'/title/([0-9a-fA-F-]{36})').firstMatch(pageUri.path)
          : null;
      final List<RepoChapter> chapters;
      if(mangaDexMatch!=null) {
        chapters=await RepositoryStore.fetchMangaDexChapters(mangaDexMatch.group(1)!);
      } else {
        final source=RepositorySource(id:'detail',name:item.title,url:item.pageUrl,kind:RepositoryKind.manga);
        final found=await RepositoryStore.fetch(source);
        chapters=found.firstWhere((x)=>x.chapters.isNotEmpty,orElse:()=>found.first).chapters;
      }
      if(!context.mounted) return;
      if(chapters.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('الموقع لم يعرض روابط فصول قابلة للاستخراج.')));
        return;
      }
      Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMangaPage(item:RepoItem(
        title:item.title,kind:RepositoryKind.manga,poster:item.poster,description:item.description,
        pageUrl:item.pageUrl,chapters:chapters))));
    } catch(e) {
      if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر استخراج الفصول: '+e.toString())));
    }
  }
  @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:Text(item.title)),body:ListView(padding:const EdgeInsets.all(16),children:[
    if(item.poster.startsWith('http'))Image.network(item.poster,height:180,fit:BoxFit.contain),
    Text(item.title,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
    Text(item.description),
    if(item.chapters.isEmpty && _httpUrl(item.pageUrl))
      FilledButton.icon(onPressed:()=>_loadChapters(context),icon:const Icon(Icons.download),label:const Text('استخراج الفصول من صفحة المانجا')),
    if(item.chapters.isEmpty && !_httpUrl(item.pageUrl)) const Text('هذا العنصر لا يحتوي رابط تفاصيل أو فصول.'),
    ...item.chapters.map((ch)=>ListTile(title:Text(ch.title),leading:const Icon(Icons.menu_book),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>MangaReaderPage(manga:item.title,chapter:ch)))))
  ])));
}
class MangaReaderPage extends StatefulWidget {
  const MangaReaderPage({super.key,required this.manga,required this.chapter});final String manga;final RepoChapter chapter;
  @override State<MangaReaderPage> createState()=>_MangaReaderPageState();
}
class _MangaReaderPageState extends State<MangaReaderPage> {
  int page=0;String? room;List<String> pages=[];bool pagesLoading=false;
  @override void initState(){super.initState();pages=widget.chapter.pages;if(pages.isEmpty&&_httpUrl(widget.chapter.url))_loadPages();}
  Future<void> _loadPages() async {
    setState(()=>pagesLoading=true);
    try {
      final chapterUri=Uri.tryParse(widget.chapter.url);
      final mangaDexMatch=chapterUri!=null&&chapterUri.host.toLowerCase()=='api.mangadex.org'
          ? RegExp(r'/at-home/server/([0-9a-fA-F-]{36})').firstMatch(chapterUri.path)
          : null;
      final result=mangaDexMatch!=null
          ? await RepositoryStore.fetchMangaDexChapterPages(mangaDexMatch.group(1)!)
          : await RepositoryStore.fetchChapterPages(widget.chapter.url);
      if(mounted)setState(()=>pages=result);
    }
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر تحميل صور الفصل: '+e.toString())));}
    finally {if(mounted)setState(()=>pagesLoading=false);}
  }
  Future<void> _create() async {
    final currentPages=pages;if(currentPages.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('الفصل لا يحتوي روابط صور مباشرة للمزامنة.')));return;}
    final uid=FirebaseAuth.instance.currentUser?.uid;if(uid==null)return;
    try{final code=(100000+DateTime.now().microsecondsSinceEpoch%900000).toString();final ref=await FirebaseFirestore.instance.collection('mangaReadRooms').add({'hostUid':uid,'roomCode':code,'mangaTitle':widget.manga,'chapterTitle':widget.chapter.title,'pageIndex':page,'pageCount':currentPages.length,'members':[uid],'active':true,'createdAt':FieldValue.serverTimestamp(),'updatedAt':FieldValue.serverTimestamp()});if(!mounted)return;setState(()=>room=ref.id);await Clipboard.setData(ClipboardData(text:code));ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('غرفة القراءة '+code+' جاهزة وتم نسخ الرمز.')));}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر إنشاء الغرفة: '+e.toString())));}
  }
  Future<void> _join() async {
    final code=TextEditingController();final ok=await showDialog<bool>(context:context,builder:(c)=>Directionality(textDirection:TextDirection.rtl,child:AlertDialog(title:const Text('الانضمام لغرفة'),content:TextField(controller:code,maxLength:6,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'رمز الغرفة')),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('انضمام'))])));
    if(ok!=true||code.text.trim().length!=6)return;
    try{final q=await FirebaseFirestore.instance.collection('mangaReadRooms').where('roomCode',isEqualTo:code.text.trim()).where('active',isEqualTo:true).limit(1).get();if(q.docs.isEmpty)throw Exception('لم يتم العثور على الغرفة');final d=q.docs.first,data=d.data();if(data['mangaTitle']!=widget.manga||data['chapterTitle']!=widget.chapter.title)throw Exception('الغرفة لفصل مختلف');await d.reference.update({'members':FieldValue.arrayUnion([FirebaseAuth.instance.currentUser!.uid])});if(mounted)setState((){room=d.id;page=(data['pageIndex'] as num?)?.toInt()??0;});}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر الانضمام: '+e.toString())));}
  }
  Future<void> _setPage(int n) async {final p=n.clamp(0,pages.length-1).toInt();setState(()=>page=p);if(room!=null)await FirebaseFirestore.instance.collection('mangaReadRooms').doc(room).update({'pageIndex':p,'updatedAt':FieldValue.serverTimestamp()});}
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.chapter.title),
          actions: [
            if (room == null)
              IconButton(onPressed: _create, icon: const Icon(Icons.group_add)),
            if (room == null)
              IconButton(onPressed: _join, icon: const Icon(Icons.login)),
          ],
        ),
        body: pages.isEmpty
            ? Center(
                child: pagesLoading
                    ? const CircularProgressIndicator()
                    : const Text(
                        'لا توجد صفحات صور قابلة للقراءة في هذا الفصل.',
                        textAlign: TextAlign.center,
                      ),
              )
            : Column(
                children: [
                  if (room != null)
                    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream: FirebaseFirestore.instance
                          .collection('mangaReadRooms')
                          .doc(room)
                          .snapshots(),
                      builder: (context, snapshot) {
                        final data = snapshot.data?.data();
                        if (data == null) return const SizedBox.shrink();
                        final remotePage =
                            (data['pageIndex'] as num?)?.toInt() ?? 0;
                        if (remotePage != page &&
                            remotePage >= 0 &&
                            remotePage < pages.length) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) setState(() => page = remotePage);
                          });
                        }
                        final members = data['members'] as List?;
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          color: Colors.deepPurple.withValues(alpha: .3),
                          child: Text(
                            'مزامنة مباشرة • ${members?.length ?? 1} قارئ',
                            textAlign: TextAlign.center,
                          ),
                        );
                      },
                    ),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      color: Colors.black,
                      child: PageView.builder(
                        itemCount: pages.length,
                        onPageChanged: _setPage,
                        itemBuilder: (context, index) {
                          return InteractiveViewer(
                            minScale: 1,
                            maxScale: 4,
                            child: SizedBox.expand(
                              child: Image.network(
                                pages[index],
                                width: double.infinity,
                                height: double.infinity,
                                fit: BoxFit.contain,
                                cacheWidth: 1200,
                                loadingBuilder: (context, child, progress) {
                                  if (progress == null) return child;
                                  return const Center(
                                    child: CircularProgressIndicator(),
                                  );
                                },
                                errorBuilder: (context, error, stackTrace) {
                                  return const Center(
                                    child: Text('تعذر تحميل الصفحة'),
                                  );
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: page > 0 ? () => _setPage(page - 1) : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                        Expanded(
                          child: Text(
                            'الصفحة ${page + 1} من ${pages.length}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        IconButton(
                          onPressed: page < pages.length - 1
                              ? () => _setPage(page + 1)
                              : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
).hasMatch(mangaId)) {
      throw Exception('معرّف MangaDex غير صالح.');
    }
    final uri=Uri.https('api.mangadex.org','/chapter', {
      'manga':mangaId,
      'limit':'100',
      'offset':'0',
      'order[chapter]':'asc',
      'includes[]':'scanlation_group',
    });
    final response=await http.get(uri.replace(queryParameters: {
      ...uri.queryParameters,
      'translatedLanguage[]':'ar,en,es',
    }),headers:const {
      'Accept':'application/json',
      'User-Agent':'LoveVerseReader/1.0 (Android)',
    }).timeout(const Duration(seconds:25));
    if(response.statusCode<200||response.statusCode>=300) {
      throw Exception('MangaDex chapters HTTP ${response.statusCode}');
    }
    final decoded=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
    final rows=decoded is Map&&decoded['data'] is List
        ? (decoded['data'] as List).whereType<Map>().toList()
        : <Map>[];
    final chapters=<RepoChapter>[];
    for(final row in rows) {
      final id=(row['id']??'').toString();
      if(id.isEmpty)continue;
      final attrs=row['attributes'] is Map
          ? Map<String,dynamic>.from(row['attributes'] as Map)
          : <String,dynamic>{};
      final number=(attrs['chapter']??'').toString().trim();
      final title=(attrs['title']??'').toString().trim();
      final language=(attrs['translatedLanguage']??'').toString();
      final label='الفصل ${number.isEmpty?'؟':number}'
          '${title.isEmpty?'':' • $title'}'
          '${language.isEmpty?'':' • $language'}';
      chapters.add(RepoChapter(label,
        'https://api.mangadex.org/at-home/server/$id'));
    }
    if(chapters.isEmpty)throw Exception('لا توجد فصول مترجمة متاحة لهذا العنوان.');
    return chapters;
  }

  static Future<List<String>> fetchMangaDexChapterPages(String chapterId) async {
    if(!RegExp(r'^[0-9a-fA-F-]{36}
    if(!_httpUrl(url)) return const [];
    final response=await http.get(Uri.parse(url),headers: {
      'Accept':'text/html,application/xhtml+xml,application/json,image/avif,image/webp,image/apng,*/*',
      'User-Agent':'Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 Chrome/131.0 Mobile Safari/537.36',
      'Referer': Uri.parse(url).origin + '/'
    }).timeout(const Duration(seconds:25));
    if(response.statusCode<200||response.statusCode>=300) throw Exception('HTTP '+response.statusCode.toString());
    final body=utf8.decode(response.bodyBytes,allowMalformed:true);
    final pages=_htmlImages(body,url);
    if(pages.isEmpty) throw Exception('لم أجد صور صفحات داخل رابط الفصل.');
    return pages;
  }

  static List<String> _htmlVideoLinks(String body, String base) {
    final out=<String>{};
    final tagPattern=RegExp(r'<(?:video|source)\b[^>]*>',caseSensitive:false);
    final metaPattern=RegExp(r'<meta\b[^>]*(?:property|name)\s*=\s*["\x27](?:og:video(?::url)?|twitter:player:stream)["\x27][^>]*>',caseSensitive:false);
    final attrs=RegExp(r'''(?:src|href|data-src|data-video|data-url|content)\s*=\s*["']([^"']+)["']''',caseSensitive:false);
    for(final pattern in [tagPattern,metaPattern]) {
      for(final match in pattern.allMatches(body)) {
        final value=attrs.firstMatch(match.group(0)??'')?.group(1);
        if(value==null) continue;
        final url=_absolute(base,value);
        if(_httpUrl(url)) out.add(url);
      }
    }
    final embedded=RegExp(r'''https?:\/\/[^\s"'<>\\]+?\.(?:m3u8|mpd|mp4|m4v|webm)(?:\?[^\s"'<>\\]*)?''',caseSensitive:false);
    for(final match in embedded.allMatches(body)) {
      final value=match.group(0)!.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
      final url=_absolute(base,value);
      if(_httpUrl(url)) out.add(url);
    }
    return out.toList();
  }

  static List<String> _htmlPlayerFrames(String body, String base) {
    final out=<String>{};
    final tags=RegExp(r'<iframe\b[^>]*>',caseSensitive:false);
    final attrs=RegExp(r'''(?:src|data-src|data-lazy-src)\s*=\s*["']([^"']+)["']''',caseSensitive:false);
    for(final match in tags.allMatches(body)) {
      final value=attrs.firstMatch(match.group(0)??'')?.group(1);
      if(value==null) continue;
      final url=_absolute(base,value);
      if(_httpUrl(url)) out.add(url);
    }
    return out.toList();
  }

  static List<RepoItem> _parseHtml(String body, RepositorySource source,{int skip=0}) {
    final titleMatch=RegExp(r'<title[^>]*>(.*?)</title>',caseSensitive:false,dotAll:true).firstMatch(body);
    final pageTitle=titleMatch==null?'مانجا':_text(titleMatch.group(1)!);
    final images=_htmlImages(body,source.url);
    if(source.kind==RepositoryKind.movies) {
      final videos=_htmlVideoLinks(body,source.url);
      if(videos.isNotEmpty) {
        return videos.map((url)=>RepoItem(title:pageTitle,kind:source.kind,pageUrl:source.url,
          streamUrl:url,category:_inferRepoCategory(pageTitle),mediaType:'direct-video')).toList();
      }
      final frames=_htmlPlayerFrames(body,source.url);
      if(frames.isNotEmpty) {
        return frames.map((url)=>RepoItem(title:pageTitle,kind:source.kind,pageUrl:url,
          streamUrl:url,category:_inferRepoCategory(pageTitle),mediaType:'embedded-player')).toList();
      }
    }
    final chapters=<RepoChapter>[];
    final anchor=RegExp(r'<a\b([^>]*)>(.*?)</a>',caseSensitive:false,dotAll:true);
    final href=RegExp(r'''href\s*=\s*["']([^"']+)["']''',caseSensitive:false);
    final chapterWord=RegExp(r'(chapter|chap|الفصل|فصل|الحلقة|volume|vol\.?|\d{1,4})',caseSensitive:false);
    final seen=<String>{};
    for(final m in anchor.allMatches(body)) {
      final h=href.firstMatch(m.group(1)??'');
      if(h==null) continue;
      final url=_absolute(source.url,h.group(1)!);
      final label=_text(m.group(2)??'');
      if(!_httpUrl(url) || url==source.url || label.isEmpty || !chapterWord.hasMatch(label) || !seen.add(url)) continue;
      chapters.add(RepoChapter(label,url));
    }
    final chapterPage=RegExp(r'(chapter|chap|الفصل|فصل|/ch[-/]|/chapter[-/])',caseSensitive:false).hasMatch(source.url+' '+pageTitle);
    if(images.length>=3 && (chapterPage || (chapters.isEmpty && !body.toLowerCase().contains('<a ')))) {
      return [RepoItem(title:pageTitle,kind:source.kind,pageUrl:source.url,
        chapters:[RepoChapter('الفصل الحالي',source.url,pages:images)])];
    }
    if(chapters.isNotEmpty) {
      return [RepoItem(title:pageTitle,kind:source.kind,pageUrl:source.url,chapters:chapters)];
    }
    // A listing page: expose linked manga cards with their cover and detail URL.
    final out=<RepoItem>[];
    for(final m in anchor.allMatches(body)) {
      final h=href.firstMatch(m.group(1)??'');
      if(h==null) continue;
      final url=_absolute(source.url,h.group(1)!);
      if(!_httpUrl(url) || url==source.url) continue;
      final block=m.group(0)!;
      final im=_htmlImages(block,source.url);
      final label=_text(m.group(2)??'');
      if(label.isEmpty && im.isEmpty) continue;
      out.add(RepoItem(title:label.isEmpty?'مانجا':label,kind:source.kind,
        poster:im.isEmpty?'':im.first,pageUrl:url));
    }
    if(out.isNotEmpty) return out.skip(skip).take(40).toList();
    throw Exception('تعذر فهم صفحة المستودع. جرّب رابط API أو رابط صفحة الفهرس/الفصل مباشرة.');
  }

  static List<RepoItem> _parseOpdsXml(String body, RepositorySource source,{int skip=0}) {
    final doc=xml.XmlDocument.parse(body);
    final out=<RepoItem>[];
    for(final entry in doc.findAllElements('entry')) {
      String value(String name) { final nodes=entry.findElements(name); return nodes.isEmpty?'':nodes.first.innerText; }
      String link(String rel) {
        for(final e in entry.findElements('link')) {
          if(e.getAttribute('rel')==rel || (rel=='image' && (e.getAttribute('rel')??'').contains('image'))) {
            final href=e.getAttribute('href')??'';
            final absolute=_absolute(source.url,href);
            if(absolute.isNotEmpty) return absolute;
          }
        }
        return '';
      }
      final title=value('title');
      final cover=link('http://opds-spec.org/image');
      final acquisition=link('http://opds-spec.org/acquisition');
      if(title.isNotEmpty) out.add(RepoItem(title:title,kind:source.kind,poster:cover,
        pageUrl:acquisition,streamUrl:acquisition));
    }
    if(out.isEmpty) throw Exception('ملف XML ليس فهرس OPDS يحتوي عناوين.');
    return out.skip(skip).take(40).toList();
  }

  static Future<List<RepoItem>> _fetchStremioCatalogs(String manifestBody, RepositorySource source,{int skip=0,String searchQuery=''}) async {
    final manifest=jsonDecode(manifestBody);
    final addon=StremioAddonManifest.parse(manifest);
    if(addon==null || !addon.supportsResource('catalog')) {
      throw Exception('ملف الإضافة لا يعلن مورد catalog صالحاً وفق صيغة Stremio.');
    }
    final manifestUri=Uri.parse(source.url);
    final base=manifestUri.path.toLowerCase().endsWith('manifest.json')
        ? manifestUri.resolve('.')
        : manifestUri.resolve('manifest.json').resolve('.');
    final catalogs=addon.catalogs;
    if(catalogs.isEmpty) throw Exception('الإضافة لا تحتوي كتالوجات.');
    final requests=catalogs.map((catalog) async {
      final type=(catalog['type']??'').toString();
      final id=(catalog['id']??'').toString();
      final catalogName=(catalog['name']??id).toString();
      // Add-ons may expose provider-defined types such as anime, tv, channel,
      // or hentai. Preserve the native type, but constrain both path segments
      // so a malformed manifest cannot inject URL path components.
      if(!StremioAddonManifest.isSafeResourceSegment(type) ||
          !StremioAddonManifest.isSafeResourceSegment(id)) return <RepoItem>[];
      final extra=(catalog['extra'] is List?(catalog['extra'] as List).whereType<Map>().map((e)=>(e['name']??'').toString()).toSet():<String>{});
      final pathParts=<String>[];
      if(searchQuery.trim().isNotEmpty&&extra.contains('search')) pathParts.add('search=${Uri.encodeComponent(searchQuery.trim())}');
      if(skip>0&&extra.contains('skip')) pathParts.add('skip=$skip');
      final suffix=pathParts.isEmpty?'':'/'+pathParts.join('/');
      final safeType=Uri.encodeComponent(type);
      final safeId=Uri.encodeComponent(id);
      final endpoint=base.resolve('catalog/$safeType/$safeId$suffix.json');
      try {
        final response=await http.get(endpoint,headers:const {
          'Accept':'application/json',
          'User-Agent':'LoveVerse-Stremio/1.0'
        }).timeout(const Duration(seconds:25));
        if(response.statusCode<200||response.statusCode>=300) return <RepoItem>[];
        final payload=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
        if(payload is! Map || payload['metas'] is! List) return <RepoItem>[];
        return (payload['metas'] as List).whereType<Map>().map((raw) {
          final m=Map<String,dynamic>.from(raw);
          final metaId=(m['id']??'').toString();
          final rawTitle=(m['name']??m['title']??'بدون عنوان').toString();
          dynamic parent=m['seriesTitle']??m['seriesName']??m['showTitle']??m['showName']??m['parentTitle']??m['parentName']??m['series'];
          if(parent is Map) parent=parent['title']??parent['name']??'';
          final groupTitle=(parent??'').toString().trim();
          final groupId=(m['seriesId']??m['series_id']??m['showId']??m['show_id']??m['parentId']??m['parent_id']??'').toString().trim();
          final groupKey=groupId.isNotEmpty?groupId:(groupTitle.isNotEmpty?groupTitle.toLowerCase():'');
          final season=(m['season']??'').toString().trim();
          final episode=(m['episode']??m['episodeNumber']??m['episode_number']??'').toString().trim();
          final episodeType=(m['type']??'').toString().toLowerCase()=='episode';
          final isEpisode=groupKey.isNotEmpty&&(season.isNotEmpty||episode.isNotEmpty||episodeType);
          final title=isEpisode&&groupTitle.isNotEmpty?groupTitle:rawTitle;
          if(!StremioAddonManifest.isSafeResourceSegment(metaId)) return null;
          final safeMetaId=Uri.encodeComponent(metaId);
          final metaUrl=base.resolve('meta/$safeType/$safeMetaId.json').toString();
          final streamUrl=base.resolve('stream/$safeType/$safeMetaId.json').toString();
          final genres=(m['genres'] is List?(m['genres'] as List).join(' '):(m['genres']??'').toString());
          final language=(m['language']??m['lang']??'').toString();
          final country=(m['country'] is List?(m['country'] as List).join(' '):(m['country']??'').toString());
          final episodeLabel=rawTitle!='بدون عنوان'?rawTitle:'${season.isEmpty?'':'الموسم $season • '}الحلقة ${episode.isEmpty?'؟':episode}';
          return RepoItem(
            title:title,
            kind:RepositoryKind.movies,
            mediaType:type,
            language:'$language $country',
            tags:genres+' '+catalogName,
            category:_inferRepoCategory(catalogName+' '+type+' '+(m['genres']??'').toString()+' '+(m['year']??'').toString()),
            poster:(m['seriesPoster']??m['showPoster']??m['poster']??m['posterShape']??'').toString(),
            description:(m['seriesDescription']??m['description']??m['year']??'').toString(),
            pageUrl:metaUrl,
            streamApiUrl:streamUrl,
            seriesGroupId:isEpisode?groupKey:'',
            episodeLabel:isEpisode?episodeLabel:'',
          );
        }).whereType<RepoItem>().toList();
      } catch (_) { return <RepoItem>[]; }
    }).toList();
    final groups=await Future.wait(requests);
    final out=groups.expand((x)=>x).toList();
    if(out.isEmpty) throw Exception('تم التعرف على إضافة Stremio، لكن لم تُرجع كتالوجاتها عناوين. قد تحتاج الإضافة إعداد مزوّداتها أولاً.');
    return out;
  }

  static Future<List<RepoItem>> fetch(RepositorySource source,{int skip=0,String searchQuery=''}) async {
    if(!_httpUrl(source.url)) throw Exception('رابط غير صالح');
    var fetchUri=Uri.parse(source.url);
    final isMangaDex=source.kind==RepositoryKind.manga &&
        fetchUri.host.toLowerCase()=='api.mangadex.org' &&
        fetchUri.path.toLowerCase()=='/manga';
    if(isMangaDex) {
      final params=<String,String>{
        'limit':'40',
        'offset':skip.toString(),
        'includes[]':'cover_art',
        'order[followedCount]':'desc',
      };
      if(searchQuery.trim().isNotEmpty) params['title']=searchQuery.trim();
      fetchUri=fetchUri.replace(queryParameters:params);
    }
    final isInternetArchive=fetchUri.host.toLowerCase()=='archive.org' &&
        fetchUri.path.toLowerCase().contains('advancedsearch.php');
    if(isInternetArchive) {
      final term=searchQuery.trim();
      final safeTerm=term.replaceAll('\\',' ').replaceAll('"',' ').replaceAll(RegExp(r'[^\p{L}\p{N} ._-]',unicode:true),' ').trim();
      final q=term.isEmpty ? 'mediatype:movies' :
          'mediatype:movies AND (title:(' + safeTerm + ') OR description:(' + safeTerm + '))';
      fetchUri=fetchUri.replace(queryParameters:{
        'q':q,'fl[]':'identifier,title,description,year,creator,subject',
        'rows':'40','page':(skip~/40+1).toString(),'output':'json',
        'sort[]':'downloads desc',
      });
    }
    if(source.kind==RepositoryKind.manga && fetchUri.path.toLowerCase().endsWith('/index.pb')) {
      fetchUri=fetchUri.replace(path:fetchUri.path.replaceAll('/index.pb','/index.json'));
    }
    final r=await http.get(fetchUri,headers:const {
      'Accept':'application/json, application/opds+json, application/atom+xml, application/xml, text/html, text/plain, */*',
      'User-Agent':'LoveVerseReader/1.0'
    }).timeout(const Duration(seconds:25));
    if(r.statusCode<200||r.statusCode>=300) throw Exception('HTTP '+r.statusCode.toString());
    final body=utf8.decode(r.bodyBytes,allowMalformed:true).trim();
    if(body.isEmpty) throw Exception('المستودع فارغ');
    if(isMangaDex) {
      final decoded=jsonDecode(body);
      final raw=decoded is Map && decoded['data'] is List
          ? (decoded['data'] as List).whereType<Map>().toList()
          : <Map>[];
      if(raw.isEmpty) throw Exception('MangaDex لم يُرجع نتائج لهذا البحث.');
      final out=<RepoItem>[];
      for(final entry in raw) {
        final attributes=entry['attributes'] is Map
            ? Map<String,dynamic>.from(entry['attributes'] as Map)
            : <String,dynamic>{};
        final id=(entry['id']??'').toString();
        if(id.isEmpty) continue;
        final titles=attributes['title'] is Map
            ? Map<String,dynamic>.from(attributes['title'] as Map)
            : <String,dynamic>{};
        final title=(titles['en']??titles['ja-ro']??titles.values.firstOrNull??'مانجا').toString();
        final descriptions=attributes['description'] is Map
            ? Map<String,dynamic>.from(attributes['description'] as Map)
            : <String,dynamic>{};
        final description=(descriptions['en']??descriptions['ar']??descriptions.values.firstOrNull??'').toString();
        var cover='';
        final relationships=entry['relationships'] is List
            ? (entry['relationships'] as List).whereType<Map>()
            : const <Map>[];
        for(final relation in relationships) {
          if(relation['type']!='cover_art') continue;
          final coverId=(relation['id']??'').toString();
          final coverAttributes=relation['attributes'] is Map
              ? Map<String,dynamic>.from(relation['attributes'] as Map)
              : <String,dynamic>{};
          final file=(coverAttributes['fileName']??'').toString();
          if(coverId.isNotEmpty&&file.isNotEmpty) {
            cover='https://uploads.mangadex.org/covers/$id/$file.256.jpg';
            break;
          }
        }
        final tags=attributes['tags'] is List
            ? (attributes['tags'] as List).whereType<Map>().map((tag) {
                final a=tag['attributes'] is Map ? tag['attributes'] as Map : const {};
                final names=a['name'] is Map ? a['name'] as Map : const {};
                return (names['en']??names['ar']??'').toString();
              }).where((x)=>x.isNotEmpty).join(' • ')
            : '';
        out.add(RepoItem(
          title:title,
          kind:RepositoryKind.manga,
          poster:cover,
          description:description,
          pageUrl:'https://mangadex.org/title/$id',
          category:tags.isEmpty?'مانجا':tags,
          mediaType:'manga',
          language:(attributes['originalLanguage']??'').toString(),
          tags:tags,
        ));
      }
      if(out.isEmpty) throw Exception('لم أجد عناوين مانجا قابلة للعرض في نتيجة MangaDex.');
      return out;
    }
    if(isInternetArchive) {
      final decoded=jsonDecode(body);
      final docs=decoded is Map && decoded['response'] is Map &&
          decoded['response']['docs'] is List
          ? (decoded['response']['docs'] as List).whereType<Map>().toList()
          : <Map>[];
      if(docs.isEmpty) throw Exception('Internet Archive لم يُرجع نتائج لهذا البحث.');
      final resolved=await Future.wait(docs.take(24).map((raw) async {
        final id=(raw['identifier']??'').toString().trim();
        if(id.isEmpty || !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(id)) return null;
        try {
          final metaUri=Uri.https('archive.org','/metadata/$id');
          final metaResponse=await http.get(metaUri,headers:const {'Accept':'application/json'})
              .timeout(const Duration(seconds:18));
          if(metaResponse.statusCode<200||metaResponse.statusCode>=300) return null;
          final meta=jsonDecode(utf8.decode(metaResponse.bodyBytes,allowMalformed:true));
          final files=meta is Map && meta['files'] is List
              ? (meta['files'] as List).whereType<Map>().toList()
              : <Map>[];
          final candidates=files.where((file) {
            final name=(file['name']??'').toString().toLowerCase();
            final format=(file['format']??'').toString().toLowerCase();
            return (name.endsWith('.mp4')||name.endsWith('.m4v')||
                name.endsWith('.webm')||name.endsWith('.ogv')) &&
                !name.contains('_thumb') && !name.contains('sample') &&
                file['private']?.toString()!='true' &&
                (format.contains('mpeg4')||format.contains('webm')||
                 format.contains('ogg')||name.endsWith('.mp4')||
                 name.endsWith('.webm')||name.endsWith('.ogv'));
          }).toList();
          if(candidates.isEmpty) return null;
          candidates.sort((a,b) {
            final asize=int.tryParse((a['size']??'0').toString())??0;
            final bsize=int.tryParse((b['size']??'0').toString())??0;
            return bsize.compareTo(asize);
          });
          final fileName=(candidates.first['name']??'').toString();
          if(fileName.isEmpty) return null;
          final encoded=fileName.split('/').map(Uri.encodeComponent).join('/');
          final stream='https://archive.org/download/$id/$encoded';
          final title=(raw['title']??id).toString();
          final subjects=raw['subject'] is List?(raw['subject'] as List).join(' '):(raw['subject']??'').toString();
          return RepoItem(
            title:title,kind:RepositoryKind.movies,
            poster:'https://archive.org/services/img/$id',
            description:(raw['year']??'').toString() + ' • Internet Archive • ' + _text((raw['description']??'').toString()),
            pageUrl:'https://archive.org/details/$id',streamUrl:stream,
            category:_inferRepoCategory('$title $subjects'),
            mediaType:'movie',language:'متعدد اللغات',tags:subjects,
          );
        } catch (_) { return null; }
      }));
      final out=resolved.whereType<RepoItem>().toList();
      if(out.isEmpty) throw Exception('وجدنا نتائج في Internet Archive لكن لم نعثر على ملفات فيديو قابلة للتشغيل بينها.');
      return out;
    }
    if(body.startsWith('#EXTM3U')) {
      if(source.kind==RepositoryKind.manga) throw Exception('قوائم M3U للفيديو وليست مستودعات مانجا.');
      final out=<RepoItem>[]; var title='فيديو'; var category='أفلام';
      for(final line in const LineSplitter().convert(body)) {
        final v=line.trim();
        if(v.startsWith('#EXTINF:')) {
          final n=v.lastIndexOf(','); if(n>=0) title=v.substring(n+1).trim();
          final group=RegExp(r'''group-title="([^"]+)"''',caseSensitive:false).firstMatch(v)?.group(1);
          category=group?.trim().isNotEmpty==true?group!.trim():_inferRepoCategory(title);
        }
        else if(_httpUrl(v)&&!v.startsWith('#')) { out.add(RepoItem(title:title,kind:source.kind,streamUrl:v,category:category)); title='فيديو'; category='أفلام'; }
      }
      return out.skip(skip).take(40).toList();
    }
    dynamic data;
    try { data=jsonDecode(body); } catch (_) {}
    if(source.kind==RepositoryKind.manga && data is Map && data['plugins'] is List) {
      final out=<RepoItem>[];
      for(final rawPlugin in (data['plugins'] as List).whereType<Map>()) {
        final p=Map<String,dynamic>.from(rawPlugin);
        final entry=(p['entry']??'').toString();
        if(entry.isEmpty) continue;
        final scriptUri=fetchUri.resolve(entry);
        String home='';
        try {
          final script=await http.get(scriptUri,headers:const {'Accept':'text/javascript,*/*','User-Agent':'LoveVerseReader/1.0'}).timeout(const Duration(seconds:18));
          if(script.statusCode>=200&&script.statusCode<300) {
            final match=RegExp(r'''(?:const|let|var)\s+BASE\s*=\s*["'](https?://[^"']+)["']''').firstMatch(utf8.decode(script.bodyBytes,allowMalformed:true));
            home=match?.group(1)??'';
          }
        } catch (_) {}
        if(!_httpUrl(home)) continue;
        out.add(RepoItem(title:(p['name']??p['id']??'مانجا').toString(),
          kind:RepositoryKind.manga,poster:(p['icon']??'').toString(),
          description:(p['lang']??'all').toString()+' • مزوّد Harbor',
          pageUrl:home,category:(p['lang']??'عربي').toString()));
      }
      if(out.isNotEmpty) return out;
      throw Exception('تم التعرف على Harbor لكن تعذر استخراج مواقع المزوّدات من ملفات الإضافات.');
    }
    if(source.kind==RepositoryKind.manga && data is Map && data['extensionList'] is Map) {
      final extRoot=data['extensionList'] as Map;
      final extensions=extRoot['extensions'];
      if(extensions is List) {
        final out=<RepoItem>[];
        for(final rawExt in extensions.whereType<Map>()) {
          final ext=Map<String,dynamic>.from(rawExt);
          final resources=ext['resources'] is Map?Map<String,dynamic>.from(ext['resources'] as Map):<String,dynamic>{};
          final sources=ext['sources'];
          if(sources is! List) continue;
          for(final rawSource in sources.whereType<Map>()) {
            final sourceData=Map<String,dynamic>.from(rawSource);
            final home=(sourceData['baseUrl']??sourceData['homeUrl']??'').toString();
            if(!_httpUrl(home)) continue;
            out.add(RepoItem(title:(sourceData['name']??ext['name']??'مانجا').toString(),
              kind:RepositoryKind.manga,poster:(resources['iconUrl']??'').toString(),
              description:(sourceData['language']??'all').toString()+' • '+(ext['versionName']??'').toString(),
              pageUrl:home,category:(sourceData['language']??'all').toString()));
          }
        }
        if(out.isNotEmpty) return out;
      }
    }
    if(CompatibleProviderCatalog.isManifest(data)) {
      final providers=CompatibleProviderCatalog.providers(data);
      final out=<RepoItem>[];
      for(final provider in providers) {
        final endpoint=CompatibleProviderCatalog.catalogUri(fetchUri,provider);
        if(endpoint==null) continue;
        try {
          final response=await http.get(endpoint,headers:const {
            'Accept':'application/json',
            'User-Agent':'LoveVerse-CompatibleProvider/1.0'
          }).timeout(const Duration(seconds:20));
          if(response.statusCode<200||response.statusCode>=300) continue;
          final payload=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
          for(final raw in CompatibleProviderCatalog.parseItems(payload)) {
            final mapped=Map<String,dynamic>.from(raw);
            final item=RepoItem.fromMap(mapped,source.kind);
            out.add(RepoItem(
              title:item.title,kind:item.kind,poster:item.poster,
              description:item.description,pageUrl:item.pageUrl,
              streamUrl:item.streamUrl,streamApiUrl:item.streamApiUrl,
              chapters:item.chapters,category:item.category,
              mediaType:item.mediaType,language:item.language,tags:item.tags,
            ));
          }
        } catch (_) {}
      }
      if(out.isEmpty) throw Exception('تم التعرف على صيغة مزوّدات LoveVerse لكن لم تُرجع أي عناوين قابلة للقراءة.');
      return out.skip(skip).take(40).toList();
    }
    if(data is Map && data['resources'] is List && data['catalogs'] is List) {
      return _fetchStremioCatalogs(body,source,skip:skip,searchQuery:searchQuery);
    }
    // CloudStream repository manifests expose metadata in repo.json and
    // plugins.json. This catalog layer never treats .cs3 files as runnable.
    final cloudStreamManifest = CloudStreamRepositoryManifest.parse(data, fetchUri);
    if(cloudStreamManifest != null) {
      final out=<RepoItem>[];
      for(final listUri in cloudStreamManifest.pluginLists) {
        try {
          final response=await http.get(listUri,headers:const {
            'Accept':'application/json',
            'User-Agent':'LoveVerse-ExtensionCatalog/1.0'
          }).timeout(const Duration(seconds:20));
          if(response.statusCode<200||response.statusCode>=300) continue;
          final pluginData=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
          for(final plugin in CloudStreamPluginInfo.parseList(pluginData,listUri)) {
            if(!plugin.isEnabled) continue;
            out.add(RepoItem(
              title:plugin.name,
              kind:source.kind,
              poster:plugin.iconUrl,
              description:'إضافة CloudStream • ${plugin.language} • v${plugin.version} • تحتاج محرك توافق للمصادر',
              pageUrl:plugin.url,
              category:'إضافات CloudStream',
              mediaType:'cloudstream-extension',
              language:plugin.language,
              tags:'${plugin.description} ${plugin.tvTypes.join(' ')} ${plugin.fileHash}',
            ));
          }
        } catch (_) {}
      }
      if(out.isEmpty) throw Exception('تم التعرف على مستودع CloudStream لكن لم نجد إضافات مفعّلة قابلة للقراءة.');
      return out.skip(skip).take(200).toList();
    }
    if(data is Map || data is List) {
      dynamic list=data;
      if(data is Map) {
        // Common generic JSON and OPDS 2.0 collection shapes.
        for(final k in ['items','manga','comics','books','publications','entries','chapters','volumes','results','data','catalog','content']) {
          if(data[k] is List) { list=data[k]; break; }
          if(data[k] is Map) {
            final nested=data[k] as Map;
            for(final nk in ['items','manga','chapters','results','data','publications']) {
              if(nested[nk] is List) { list=nested[nk]; break; }
            }
            if(list is List) break;
          }
        }
      }
      if(list is List) {
        final out=<RepoItem>[];
        for(final e in (list is List ? list.take(2000) : const [])) {
          if(e is Map) {
            final m=Map<String,dynamic>.from(e);
            out.add(RepoItem.fromMap(normalizeOpds2Publication(m,Uri.parse(source.url)),source.kind));
          }
        }
        if(out.isNotEmpty) return out.skip(skip).take(40).toList();
      }
    }
    if(body.startsWith('<') && (body.contains('<feed') || body.contains('<entry'))) {
      try { return _parseOpdsXml(body,source,skip:skip); } catch (_) {}
    }
    if(body.startsWith('<') || RegExp(r'<(html|body|div|a|img)\b',caseSensitive:false).hasMatch(body)) {
      return _parseHtml(body,source,skip:skip);
    }
    throw Exception('الصيغة غير مدعومة حالياً. الصيغ المدعومة: JSON الشائع، OPDS/Atom XML، صفحات HTML القابلة للاستخراج. ملفات الإضافات الثنائية أو المشفّرة تحتاج محوّلاً خاصاً.');
  }
}

class RepositoryHubPage extends StatelessWidget {
  const RepositoryHubPage({super.key,this.tvMode=false});
  final bool tvMode;
  @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:const Text('المستودعات')),body:ListView(padding:const EdgeInsets.all(16),children:[
    _RepoCategory(tvMode:tvMode,kind:RepositoryKind.movies,title:'مستودعات الأفلام والمسلسلات',subtitle:'أفلام • مسلسلات • أنمي • قوائم M3U',icon:Icons.movie_filter,colors:const [Color(0xFF4A2E75),Color(0xFF171A36)]),
    if(!tvMode) const SizedBox(height:14),
    if(!tvMode) _RepoCategory(tvMode:tvMode,kind:RepositoryKind.manga,title:'مستودعات المانجا',subtitle:'مانجا • مانهوا • فصول • قارئ صفحات',icon:Icons.menu_book,colors:const [Color(0xFF174E58),Color(0xFF171A36)]),
    const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('يدعم JSON وOPDS وHTML، وفهارس Harbor، وKeiyoushi عبر نسخة JSON من الفهرس الثنائي. تُعرض مواقع المزوّدات داخل التطبيق مع استخراج صفحات HTML المتاحة؛ الإضافات الثنائية التي تتطلب تشغيل APK/JAR أو محرك JavaScript خاص لا تُنفّذ كإضافات أصلية.',style:TextStyle(color:Colors.white70))))
  ])));
}
class _RepoCategory extends StatelessWidget {
  const _RepoCategory({required this.kind,required this.title,required this.subtitle,required this.icon,required this.colors,this.tvMode=false});
  final RepositoryKind kind; final bool tvMode;final String title,subtitle;final IconData icon;final List<Color> colors;
  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RepositoryCategoryPage(kind: kind,tvMode:tvMode))),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(gradient: LinearGradient(colors: colors)),
          child: Row(children: [
            CircleAvatar(child: Icon(icon)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ])),
            const Icon(Icons.chevron_left),
          ]),
        ),
      ),
    );
  }
}
class RepositoryCategoryPage extends StatefulWidget {
  const RepositoryCategoryPage({super.key,required this.kind,this.tvMode=false});final RepositoryKind kind; final bool tvMode;
  @override State<RepositoryCategoryPage> createState()=>_RepositoryCategoryPageState();
}
class _RepositoryCategoryPageState extends State<RepositoryCategoryPage> {
  List<RepositorySource> sources=[];
  final Map<String,List<RepoItem>> items={};
  final Map<String,String> errors={};
  final Map<String,int> _nextSkip={};
  final Map<String,int> _visibleCounts={};
  final Set<String> _hiddenItems=<String>{};
  final ScrollController _scroll=ScrollController();
  final TextEditingController _search=TextEditingController();
  String _query='';
  String _sourceQuery='';
  final Map<String,DateTime> _lastChecked=<String,DateTime>{};
  final Set<String> _favorites=<String>{};
  final Set<String> _watchlist=<String>{};
  final Map<String,int> _ratings=<String,int>{};
  final List<String> _searchHistory=<String>[];
  String _sortMode='source';
  bool _favoritesOnly=false;
  Timer? _searchDebounce;
  final Set<String> _refreshingSources=<String>{};
  String _category='الكل';
  StreamSubscription<QuerySnapshot<Map<String,dynamic>>>? _sourceSub;
  bool loading=true,_loadingMore=false;
  String get title=>widget.kind==RepositoryKind.movies?'مستودعات الأفلام والمسلسلات':'مستودعات المانجا';

  @override void initState(){super.initState();_scroll.addListener(_onScroll);_loadHidden();_loadPersonalLibrary();_load();}
  Future<void> _loadPersonalLibrary() async {
    final p=await SharedPreferences.getInstance();
    if(!mounted)return;
    setState((){
      _favorites.addAll(p.getStringList('loveverse_repo_favorites_v1')??const <String>[]);
      _watchlist.addAll(p.getStringList('loveverse_repo_watchlist_v1')??const <String>[]);
      _searchHistory.addAll(p.getStringList('loveverse_repo_search_history_v1')??const <String>[]);
      final raw=p.getString('loveverse_repo_ratings_v1');
      if(raw!=null){try{final m=jsonDecode(raw);if(m is Map){for(final e in m.entries){final n=e.value;if(n is num)_ratings[e.key]=n.toInt();}}}catch(_){}}
    });
  }
  Future<void> _persistPersonalLibrary() async {
    final p=await SharedPreferences.getInstance();
    await p.setStringList('loveverse_repo_favorites_v1',_favorites.toList());
    await p.setStringList('loveverse_repo_watchlist_v1',_watchlist.toList());
    await p.setStringList('loveverse_repo_search_history_v1',_searchHistory.take(30).toList());
    await p.setString('loveverse_repo_ratings_v1',jsonEncode(_ratings));
  }
  Future<void> _togglePersonal(Set<String> target,String key,String storage) async {
    setState(()=>target.contains(key)?target.remove(key):target.add(key));
    await _persistPersonalLibrary();
  }
  Future<void> _searchRemoteCatalogs() async {
    final term=_query.trim();
    if(term.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('اكتب اسم فيلم أو مسلسل أولاً.')));return;}
    var searched=0,failed=0;
    for(final source in sources){
      if(!mounted)return;
      try{
        final result=await RepositoryStore.fetch(source,searchQuery:term);
        if(result.isNotEmpty){setState(()=>items[source.id]=_groupSeriesEpisodes(result));searched++;}
      }catch(_){failed++;}
    }
    if(!mounted)return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('اكتمل البحث داخل الكتالوجات: $searched مستودع أعاد نتائج${failed>0?' • تعذر فحص $failed':''}.')));
  }

  Future<void> _addPresetRepositories() async {
    if(widget.kind!=RepositoryKind.movies)return;
    await _refreshSources(RepositoryStore.builtInSources(widget.kind));
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content:Text('تم فحص كتالوجات المكتبة المفتوحة. فهارس CloudStream تعرض بيانات الإضافات فقط؛ تشغيل ملفات cs3 يحتاج محركاً متوافقاً.')));
  }

  Future<void> _recordSearch(String value) async {
    final v=value.trim();if(v.length<2)return;
    _searchHistory.remove(v);_searchHistory.insert(0,v);
    await _persistPersonalLibrary();
  }
  Future<void> _showPersonalLibrary() async {
    final fav=_favorites.toList(),later=_watchlist.toList(),history=_searchHistory.toList();
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(sheet)=>Directionality(
      textDirection:TextDirection.rtl,child:SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('مكتبتي الشخصية',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
          const SizedBox(height:8),
          Text('المفضلة: ${fav.length} • شاهد لاحقاً: ${later.length} • عمليات البحث: ${history.length}'),
          const Divider(),
          const Text('آخر عمليات البحث',style:TextStyle(fontWeight:FontWeight.bold)),
          if(history.isEmpty)const Text('لا يوجد سجل بحث بعد'),
          ...history.take(8).map((q)=>ListTile(dense:true,leading:const Icon(Icons.history),title:Text(q),onTap:(){Navigator.pop(sheet);_search.text=q;setState(()=>_query=q);})),
          Align(alignment:Alignment.centerLeft,child:TextButton(onPressed:()async{_searchHistory.clear();await _persistPersonalLibrary();if(sheet.mounted)Navigator.pop(sheet);if(mounted)setState((){});},child:const Text('مسح سجل البحث'))),
        ],
      )))));
  }
  Future<void> _loadHidden() async { final p=await SharedPreferences.getInstance(); if(mounted)setState(()=>_hiddenItems.addAll(p.getStringList('loveverse_hidden_repo_items_v1')??const <String>[])); }
  String _itemKey(RepoItem e)=>'${e.title}|${e.pageUrl}|${e.streamUrl}|${e.streamApiUrl}';
  Future<void> _hideItem(RepoItem e) async { _hiddenItems.add(_itemKey(e)); final p=await SharedPreferences.getInstance(); await p.setStringList('loveverse_hidden_repo_items_v1',_hiddenItems.toList()); if(mounted)setState((){}); }
  @override void dispose(){_sourceSub?.cancel();_scroll.dispose();_searchDebounce?.cancel();_search.dispose();super.dispose();}
  void _onScroll(){
    if(!_loadingMore&&_scroll.hasClients&&
      _scroll.position.maxScrollExtent-_scroll.position.pixels<520){_loadMore();}
  }

  Future<void> _loadMore() async {
    if(_loadingMore)return;
    _loadingMore=true;
    if(mounted)setState((){});
    try{
      for(final source in sources){
        final all=items[source.id]??const <RepoItem>[];
        final shown=_visibleCounts[source.id]??20;
        if(shown<all.length)_visibleCounts[source.id]=(shown+20).clamp(0,all.length);
      }
      if(mounted)setState((){});
      final pending=sources.where((s)=>_nextSkip.containsKey(s.id)).toList();
      for(final source in pending){
        final skip=_nextSkip[source.id]??20;
        final more=await RepositoryStore.fetch(source,skip:skip);
        if(!mounted)return;
        if(more.isEmpty){_nextSkip.remove(source.id);continue;}
        final old=items[source.id]??const <RepoItem>[];
        final seen=old.map((e)=>'${e.title}|${e.poster}|${e.streamApiUrl}').toSet();
        final unique=more.where((e)=>seen.add('${e.title}|${e.poster}|${e.streamApiUrl}')).toList();
        if(unique.isEmpty){_nextSkip.remove(source.id);}
        else{
          setState(()=>items[source.id]=_groupSeriesEpisodes([...old,...unique]));
          _visibleCounts[source.id]=(_visibleCounts[source.id]??20)+unique.length;
          _nextSkip[source.id]=skip+20;
        }
      }
    }catch(_){}
    finally{_loadingMore=false;if(mounted)setState((){});}
  }

  Future<void> _load() async {
    try{
      final builtIns=RepositoryStore.builtInSources(widget.kind);
      // Starter catalogs work without account creation or Firestore.
      if(FirebaseAuth.instance.currentUser==null){
        if(mounted)setState(()=>sources=builtIns);
        if(mounted)setState(()=>loading=false);
        _refreshSources(builtIns);
        return;
      }
      await RepositoryStore.migrateLegacyIfNeeded();
      await _sourceSub?.cancel();
      _sourceSub=RepositoryStore.watch(widget.kind).listen((snapshot){
        final shared=snapshot.docs.map((d)=>RepositorySource.fromMap(d.data())).toList();
        final next=<RepositorySource>[
          ...builtIns,
          ...shared.where((source)=>!builtIns.any((builtin)=>builtin.url==source.url)),
        ]..sort((a,b)=>a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final previousIds=sources.map((s)=>s.id).toSet();
        if(mounted)setState(()=>sources=next);
        if(loading&&mounted)setState(()=>loading=false);
        final pending=next.where((source)=>!previousIds.contains(source.id)||!items.containsKey(source.id)).toList();
        _refreshSources(pending);
        final current=next.map((s)=>s.id).toSet();
        items.removeWhere((id,_)=>!current.contains(id));
        errors.removeWhere((id,_)=>!current.contains(id));
      },onError:(Object error){
        if(mounted)setState(()=>errors['shared']='تعذر تحميل المستودعات المشتركة: $error');
      });
    }catch(error){
      if(mounted)setState((){loading=false;errors['shared']='تعذر الاتصال بالمستودعات المشتركة: $error';});
    }
  }

  Future<void> _add() async {
    final name=TextEditingController(),url=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(c)=>Directionality(
      textDirection:TextDirection.rtl,child:AlertDialog(
        title:const Text('إضافة مستودع مشترك'),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          TextField(controller:name,decoration:const InputDecoration(labelText:'اسم المستودع')),
          TextField(controller:url,decoration:const InputDecoration(labelText:'رابط JSON أو M3U أو Harbor أو فهرس مانجا'),keyboardType:TextInputType.url),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),
          FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('إضافة للجميع')),
        ],
      )));
    if(ok!=true)return;
    if(name.text.trim().isEmpty||!_httpUrl(url.text)){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('أدخل اسماً ورابط HTTP صحيحاً')));
      return;
    }
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null)return;
    final source=RepositorySource(
      id:'${uid}_${DateTime.now().microsecondsSinceEpoch}',
      name:name.text.trim(),url:url.text.trim(),kind:widget.kind,ownerUid:uid);
    try{
      await RepositoryStore.add(source);
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('انضاف المستودع للمكتبة المشتركة، وراح يظهر لباقي الأعضاء.')));
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('تعذرت إضافة المستودع: $error')));
    }
  }

  Future<void> _refreshSources(List<RepositorySource> pending) async {
    for(final source in pending){if(!mounted)return;await _refresh(source);}
  }

  Future<void> _refresh(RepositorySource source) async {
    if(!_refreshingSources.add(source.id))return;
    try{
      final result=await RepositoryStore.fetch(source);
      _lastChecked[source.id]=DateTime.now();
      if(mounted)setState((){
        items[source.id]=_groupSeriesEpisodes(result);
        _visibleCounts[source.id]=result.length<20?result.length:20;
        errors.remove(source.id);
        if(result.any((x)=>x.streamApiUrl.isNotEmpty))_nextSkip[source.id]=20;
        else if(result.length>=40)_nextSkip[source.id]=40;
        else _nextSkip.remove(source.id);
      });
    }catch(error){
      _lastChecked[source.id]=DateTime.now();
      if(mounted)setState(()=>errors[source.id]=error.toString());
    }finally{_refreshingSources.remove(source.id);}
  }

  Future<void> _showSourceDetails(RepositorySource source) async {
    final list=items[source.id]??const <RepoItem>[];
    final error=errors[source.id];
    final last=_lastChecked[source.id];
    final movies=list.where((e)=>e.mediaType=='movie').length;
    final series=list.where((e)=>e.mediaType=='series').length;
    final anime=list.where((e)=>_repoCategoryMatches(e,'أنمي')).length;
    await showModalBottomSheet<void>(
      context:context,
      isScrollControlled:true,
      builder:(sheet)=>Directionality(
        textDirection:TextDirection.rtl,
        child:SafeArea(child:Padding(
          padding:const EdgeInsets.all(20),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[
              const CircleAvatar(child:Icon(Icons.dns_outlined)),
              const SizedBox(width:12),
              Expanded(child:Text(source.name,style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold))),
              IconButton(onPressed:()=>Navigator.pop(sheet),icon:const Icon(Icons.close)),
            ]),
            const SizedBox(height:12),
            Text(source.url,style:const TextStyle(fontSize:12,color:Colors.white60)),
            const SizedBox(height:14),
            Wrap(spacing:8,runSpacing:8,children:[
              Chip(avatar:const Icon(Icons.video_library_outlined,size:17),label:Text('${list.length} عنصر')),
              Chip(avatar:const Icon(Icons.movie_outlined,size:17),label:Text('$movies فيلم')),
              Chip(avatar:const Icon(Icons.tv_outlined,size:17),label:Text('$series مسلسل')),
              Chip(avatar:const Icon(Icons.animation_outlined,size:17),label:Text('$anime أنمي')),
            ]),
            ListTile(
              contentPadding:EdgeInsets.zero,
              leading:Icon(error==null?Icons.check_circle_outline:Icons.error_outline,color:error==null?Colors.greenAccent:Colors.orangeAccent),
              title:Text(error==null?'آخر فحص ناجح':'آخر فحص واجه مشكلة'),
              subtitle:Text(last==null?'لم يُسجل فحص بعد':last.toLocal().toString()),
            ),
            if(error!=null)Text(error,style:const TextStyle(color:Colors.orangeAccent)),
            Row(children:[
              Expanded(child:OutlinedButton.icon(onPressed:()async{await Clipboard.setData(ClipboardData(text:source.url));if(sheet.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم نسخ رابط المستودع')));},icon:const Icon(Icons.copy),label:const Text('نسخ الرابط'))),
              const SizedBox(width:8),
              Expanded(child:FilledButton.icon(onPressed:(){Navigator.pop(sheet);_refresh(source);},icon:const Icon(Icons.refresh),label:const Text('فحص الآن'))),
            ]),
          ]),
        )),
      ),
    );
  }

  Future<void> _delete(RepositorySource source) async {
    try{
      await RepositoryStore.delete(source);
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('الحذف متاح لصاحب المستودع أو الإدارة فقط: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final allItems=items.values.expand((x)=>x).toList();
    final query=_normalizeRepoSearch(_query);
    final sourceQuery=_normalizeRepoSearch(_sourceQuery);
    final filteredSources=sources.where((s)=>_normalizeRepoSearch(s.name+' '+s.url).contains(sourceQuery)).toList();
    final totalItems=allItems.length;
    final healthySources=sources.where((s)=>!errors.containsKey(s.id)&&items.containsKey(s.id)).length;
    final categories=widget.kind==RepositoryKind.movies?_movieSections:<String>['الكل',...allItems.map((e)=>e.category).where((e)=>e.isNotEmpty).toSet()];
    return Directionality(
      textDirection:TextDirection.rtl,
      child:Scaffold(
        appBar:AppBar(title:Text(title),actions:[
          IconButton(onPressed:_add,icon:const Icon(Icons.add_link)),
          if(widget.kind==RepositoryKind.movies)IconButton(tooltip:'فحص مصادر المكتبة المفتوحة',onPressed:_addPresetRepositories,icon:const Icon(Icons.library_add)),
          IconButton(tooltip:'مكتبتي الشخصية',onPressed:_showPersonalLibrary,icon:const Icon(Icons.bookmarks_outlined)),
          IconButton(onPressed:()=>sources.forEach(_refresh),icon:const Icon(Icons.refresh)),
        ]),
        floatingActionButton:FloatingActionButton.extended(
          onPressed:_add,icon:const Icon(Icons.add),label:const Text('إضافة مستودع للجميع')),
        body:loading
          ? const Center(child:CircularProgressIndicator())
          : sources.isEmpty
            ? Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(
                mainAxisSize:MainAxisSize.min,children:[
                  const Icon(Icons.dns_outlined,size:54,color:_repoAccent),
                  const SizedBox(height:12),
                  const Text('ماكو مستودعات مشتركة بعد. أضف رابطاً حتى يظهر عند كل الأعضاء.'),
                  const SizedBox(height:12),
                  FilledButton.icon(onPressed:_add,icon:const Icon(Icons.add_link),label:const Text('إضافة مستودع')),
                ])))
            : ListView(
                controller:_scroll,padding:const EdgeInsets.all(12),
                children:[
                  Card(color:const Color(0xFF211C38),child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
                    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      const Text('مركز المستودعات',style:TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
                      Text('${sources.length} مستودع • $totalItems عنصر محمّل',style:const TextStyle(color:Colors.white60,fontSize:12)),
                    ])),
                    Column(children:[Text('$healthySources',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold,color:Colors.greenAccent)),const Text('جاهز',style:TextStyle(fontSize:11,color:Colors.white60))]),
                  ]))),
                  TextField(onChanged:(value)=>setState(()=>_sourceQuery=value.trim()),decoration:const InputDecoration(prefixIcon:Icon(Icons.dns_outlined),hintText:'ابحث باسم المستودع أو رابطه')),
                  const SizedBox(height:8),
                  TextField(controller:_search,onChanged:(value){_searchDebounce?.cancel();_searchDebounce=Timer(const Duration(milliseconds:250),(){if(mounted){setState(()=>_query=value.trim().toLowerCase());_recordSearch(value);}});},decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'ابحث عن فيلم أو مسلسل أو أنمي',suffixIcon:IconButton(tooltip:'بحث داخل كتالوجات الإضافات',onPressed:_searchRemoteCatalogs,icon:const Icon(Icons.travel_explore)))),
                  if(widget.kind==RepositoryKind.movies)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Wrap(spacing:6,runSpacing:5,children:categories.map((c)=>ChoiceChip(label:Text(c),selected:_category==c,onSelected:(_)=>setState(()=>_category=c))).toList())),
                  Wrap(spacing:8,runSpacing:6,children:[
                    FilterChip(label:const Text('المفضلة فقط'),selected:_favoritesOnly,onSelected:(v)=>setState(()=>_favoritesOnly=v),avatar:const Icon(Icons.favorite,size:16)),
                    ChoiceChip(label:const Text('ترتيب المستودعات'),selected:_sortMode=='source',onSelected:(_)=>setState(()=>_sortMode='source')),
                    ChoiceChip(label:const Text('الأعلى تقييماً'),selected:_sortMode=='rating',onSelected:(_)=>setState(()=>_sortMode='rating')),
                    ChoiceChip(label:const Text('أبجدياً'),selected:_sortMode=='alpha',onSelected:(_)=>setState(()=>_sortMode='alpha')),
                  ]),
                  if(errors.containsKey('shared'))Padding(
                    padding:const EdgeInsets.all(8),child:Text(errors['shared']!,style:const TextStyle(color:Colors.orangeAccent))),
                  ...filteredSources.map((source){
                    final list=items[source.id]??const <RepoItem>[];
                    final visible=(_visibleCounts[source.id]??20).clamp(0,list.length);
                    final queryItems=list.where((e)=>!_hiddenItems.contains(_itemKey(e))&&_repoMatches(e,query)&&_repoCategoryMatches(e,_category)&&(!_favoritesOnly||_favorites.contains(_itemKey(e)))).toList();
                    if(_sortMode=='rating')queryItems.sort((a,b)=>(_ratings[_itemKey(b)]??0).compareTo(_ratings[_itemKey(a)]??0));
                    if(_sortMode=='alpha')queryItems.sort((a,b)=>a.title.toLowerCase().compareTo(b.title.toLowerCase()));
                    final displayItems=queryItems.take(visible).toList(growable:false);
                    final mangaItems=list.where((e)=>_repoMatches(e,query)).take(visible).toList(growable:false);
                    final error=errors[source.id];
                    return Card(
                      child:ExpansionTile(
                        initiallyExpanded:true,
                        leading:CircleAvatar(backgroundColor:error==null?const Color(0xFF284B43):const Color(0xFF553B35),child:Icon(error==null?Icons.dns:Icons.warning_amber_rounded,color:error==null?Colors.greenAccent:Colors.orangeAccent)),
                        title:Text(source.name,style:const TextStyle(fontWeight:FontWeight.bold)),
                        subtitle:Text(error??'${list.length} عنصر • ${_refreshingSources.contains(source.id)?'جاري الفحص':'اضغط لاستعراض المحتوى'}',maxLines:1,overflow:TextOverflow.ellipsis),
                        children:[
                          Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
                            Expanded(child:Text(source.url,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white54))),
                            IconButton(tooltip:'تفاصيل المستودع',onPressed:()=>_showSourceDetails(source),icon:const Icon(Icons.info_outline)),
                            IconButton(tooltip:'فحص المستودع',onPressed:()=>_refresh(source),icon:_refreshingSources.contains(source.id)?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.refresh)),
                            if(source.ownerUid==FirebaseAuth.instance.currentUser?.uid||
                              FirebaseAuth.instance.currentUser?.email?.toLowerCase()=='husinalzerjaoe@gmail.com')
                              IconButton(onPressed:()=>_delete(source),icon:const Icon(Icons.delete_outline)),
                          ])),
                          if(error!=null)Padding(padding:const EdgeInsets.all(10),child:Text(error,style:const TextStyle(color:Colors.orangeAccent))),
                          if(list.isEmpty&&error==null)const Padding(
                            padding:EdgeInsets.all(18),child:Center(child:CircularProgressIndicator())),
                          if(widget.kind==RepositoryKind.movies)
                            GridView.builder(
                              shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
                              padding:const EdgeInsets.fromLTRB(10,4,10,14),
                              itemCount:displayItems.length,
                              gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount:2,childAspectRatio:.57,crossAxisSpacing:12,mainAxisSpacing:14),
                              itemBuilder:(context,index){
                                final item=displayItems[index];
                                final key=_itemKey(item);
                                return Card(clipBehavior:Clip.antiAlias,color:const Color(0xFF211C38),child:InkWell(
                                  onTap:()async{
                                    await showModalBottomSheet<void>(context:context,showDragHandle:true,builder:(sheet)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:Wrap(children:[
                                      ListTile(title:Text(item.title,style:const TextStyle(fontWeight:FontWeight.bold))),
                                      ListTile(leading:Icon(_favorites.contains(key)?Icons.favorite:Icons.favorite_border),title:Text(_favorites.contains(key)?'إزالة من المفضلة':'إضافة للمفضلة'),onTap:(){Navigator.pop(sheet);_togglePersonal(_favorites,key,'favorites');}),
                                      ListTile(leading:Icon(_watchlist.contains(key)?Icons.bookmark:Icons.bookmark_add_outlined),title:Text(_watchlist.contains(key)?'إزالة من شاهد لاحقاً':'إضافة إلى شاهد لاحقاً'),onTap:(){Navigator.pop(sheet);_togglePersonal(_watchlist,key,'watchlist');}),
                                      ListTile(leading:const Icon(Icons.star_rate),title:const Text('قيّم هذا العمل'),subtitle:Row(children:List.generate(5,(i)=>IconButton(onPressed:(){setState(()=>_ratings[key]=i+1);_persistPersonalLibrary();Navigator.pop(sheet);},icon:Icon(Icons.star,color:i<(_ratings[key]??0)?Colors.amber:Colors.white38))))),
                                      ListTile(leading:const Icon(Icons.info_outline),title:const Text('التفاصيل والتشغيل'),onTap:(){Navigator.pop(sheet);Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMoviePage(item:item,tvMode:widget.tvMode)));}),
                                    ]))));
                                  },
                                  child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                                    Expanded(child:Stack(fit:StackFit.expand,children:[
                                      item.poster.startsWith('http')
                                        ? Image.network(item.poster,cacheWidth:480,fit:BoxFit.cover,
                                            errorBuilder:(_,__,___)=>const ColoredBox(color:Color(0xFF302747),child:Icon(Icons.movie,size:46,color:_repoAccent)))
                                        : const ColoredBox(color:Color(0xFF302747),child:Icon(Icons.movie,size:46,color:_repoAccent)),
                                      Positioned(top:6,left:6,child:Material(color:Colors.black87,shape:const CircleBorder(),child:IconButton(
                                        visualDensity:VisualDensity.compact,iconSize:19,
                                        onPressed:()=>_togglePersonal(_favorites,key,'favorites'),
                                        icon:Icon(_favorites.contains(key)?Icons.favorite:Icons.favorite_border,color:_favorites.contains(key)?Colors.pinkAccent:Colors.white),
                                      ))),
                                      Positioned(top:6,right:6,child:Material(color:Colors.black87,shape:const CircleBorder(),child:IconButton(
                                        visualDensity:VisualDensity.compact,iconSize:19,
                                        onPressed:()=>_togglePersonal(_watchlist,key,'watchlist'),
                                        icon:Icon(_watchlist.contains(key)?Icons.bookmark:Icons.bookmark_add_outlined,color:_watchlist.contains(key)?Colors.amber:Colors.white),
                                      ))),
                                      Positioned(bottom:8,left:8,child:Container(
                                        padding:const EdgeInsets.all(7),decoration:BoxDecoration(color:Colors.black87,borderRadius:BorderRadius.circular(30)),
                                        child:const Icon(Icons.play_arrow,color:Colors.white,size:20))),
                                    ])),
                                    Padding(padding:const EdgeInsets.fromLTRB(9,8,9,10),child:Column(
                                      crossAxisAlignment:CrossAxisAlignment.start,children:[
                                        Row(children:[Expanded(child:Text(item.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:14))),PopupMenuButton<String>(tooltip:'إدارة العنوان',onSelected:(v){if(v=='hide')_hideItem(item);},itemBuilder:(_)=>const [PopupMenuItem(value:'hide',child:Text('إخفاء هذا العنوان من مكتبتي'))])]),
                                        if((_ratings[key]??0)>0)Padding(padding:const EdgeInsets.only(top:3),child:Text('تقييمك: ${'★'*(_ratings[key]??0)}',style:const TextStyle(color:Colors.amber,fontSize:11))),
                                        if(item.description.isNotEmpty)Padding(padding:const EdgeInsets.only(top:4),
                                          child:Text(item.description,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white60))),
                                      ])),
                                  ])));
                              },
                            )
                          else
                            ...mangaItems.map((item)=>ListTile(
                              leading:item.poster.startsWith('http')
                                ?Image.network(item.poster,width:55,height:72,cacheWidth:180,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Icon(Icons.menu_book))
                                :const Icon(Icons.menu_book),
                              title:Text(item.title),subtitle:Text(item.description,maxLines:2,overflow:TextOverflow.ellipsis),
                              onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMangaPage(item:item))),
                            )),
                          if(_loadingMore)const Padding(padding:EdgeInsets.all(12),child:Center(
                            child:SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2)))),
                        ],
                      ),
                    );
                  }),
                ],
              ),
      ),
    );
  }
}
class RepositoryMoviePage extends StatefulWidget {
  const RepositoryMoviePage({super.key,required this.item,this.tvMode=false});
  final RepoItem item; final bool tvMode;
  @override State<RepositoryMoviePage> createState()=>_RepositoryMoviePageState();
}
class _RepositoryMoviePageState extends State<RepositoryMoviePage> {
  bool loading=false,episodesLoading=false;
  List<Map<String,dynamic>> streams=[];
  List<RepoChapter> episodes=[];
  List<RepoItem> providerTitles=[];
  String? error;
  bool get _isAnime3rbExtension => widget.item.mediaType=='cloudstream-extension' && Anime3rbAdapter.matchesPlugin(widget.item.title);
  bool get _isAnime3rbTitle => widget.item.mediaType=='anime3rb-title';
  @override void initState(){super.initState();if(_isAnime3rbExtension)_loadAnime3rbHome();else if(_isAnime3rbTitle)_loadAnime3rbEpisodes();else if(widget.item.chapters.isEmpty&&widget.item.streamApiUrl.isNotEmpty&&widget.item.pageUrl.isNotEmpty)_loadEpisodes();}

  Future<void> _loadAnime3rbHome() async {
    setState(()=>episodesLoading=true);
    try {
      final uri=Uri.parse(Anime3rbAdapter.site);
      final response=await http.get(uri,headers:const {
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent
      }).timeout(const Duration(seconds:25));
      if(response.statusCode<200||response.statusCode>=400) throw Exception('HTTP ${response.statusCode}');
      final found=Anime3rbAdapter.parseHome(utf8.decode(response.bodyBytes,allowMalformed:true),uri);
      if(found.isEmpty) throw Exception('الموقع لم يُرجع بطاقات أنمي قابلة للقراءة.');
      if(mounted)setState(()=>providerTitles=found.map((x)=>RepoItem(
        title:x.title,kind:RepositoryKind.movies,poster:x.poster,
        description:x.latestEpisode,pageUrl:x.url,mediaType:'anime3rb-title',
        category:'أنمي',language:'ar')).toList());
    } catch(e) { if(mounted)setState(()=>error='تعذر تحميل أنميات Anime3rb: $e'); }
    finally { if(mounted)setState(()=>episodesLoading=false); }
  }

  Future<void> _loadAnime3rbEpisodes() async {
    if(!_httpUrl(widget.item.pageUrl)) return;
    setState(()=>episodesLoading=true);
    try {
      final uri=Uri.parse(widget.item.pageUrl);
      final response=await http.get(uri,headers:const {
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent
      }).timeout(const Duration(seconds:25));
      if(response.statusCode<200||response.statusCode>=400) throw Exception('HTTP ${response.statusCode}');
      final found=Anime3rbAdapter.parseEpisodes(utf8.decode(response.bodyBytes,allowMalformed:true),uri);
      if(found.isEmpty) throw Exception('لم نعثر على حلقات قابلة للقراءة في صفحة هذا الأنمي.');
      if(mounted)setState(()=>episodes=found.map((x)=>RepoChapter(x.title,x.url)).toList());
    } catch(e) { if(mounted)setState(()=>error='تعذر تحميل الحلقات: $e'); }
    finally { if(mounted)setState(()=>episodesLoading=false); }
  }

  Future<void> _playAnime3rbEpisode(RepoChapter episode) async {
    if(!_httpUrl(episode.url)) return;
    setState(()=>loading=true);
    try {
      final episodeUri=Uri.parse(episode.url);
      final page=await http.get(episodeUri,headers:const {
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent
      }).timeout(const Duration(seconds:25));
      if(page.statusCode<200||page.statusCode>=400) throw Exception('HTTP ${page.statusCode}');
      final playerUrl=Anime3rbAdapter.parsePlayerUrl(
        utf8.decode(page.bodyBytes,allowMalformed:true),episodeUri);
      if(playerUrl==null) throw Exception('صفحة الحلقة لم تعرض مشغّل فيديو معروفاً.');
      final playerUri=Uri.parse(playerUrl);
      final playerResponse=await http.get(playerUri,headers:{
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent,
        'Referer':Anime3rbAdapter.site,
      }).timeout(const Duration(seconds:25));
      if(playerResponse.statusCode<200||playerResponse.statusCode>=400) throw Exception('HTTP ${playerResponse.statusCode}');
      final streams=Anime3rbAdapter.parsePlayerSources(
        utf8.decode(playerResponse.bodyBytes,allowMalformed:true),playerUri);
      if(streams.isEmpty) throw Exception('لم يعرض الموقع روابط مجانية قابلة للتشغيل لهذه الحلقة.');
      if(!mounted)return;
      final selected=await showModalBottomSheet<Anime3rbStream>(
        context:context,showDragHandle:true,
        builder:(sheet)=>Directionality(textDirection:TextDirection.rtl,
          child:SafeArea(child:ListView(shrinkWrap:true,children:[
            ListTile(title:Text(episode.title),subtitle:const Text('مصادر المشاهدة المتاحة')),
            ...streams.map((stream)=>ListTile(
              leading:const Icon(Icons.play_circle_outline),
              title:Text(stream.label),
              subtitle:Text(stream.quality>0?'جودة ${stream.quality}p':'مصدر متاح'),
              onTap:()=>Navigator.pop(sheet,stream),
            )),
          ]))));
      if(selected!=null&&mounted) {
        Navigator.push(context,MaterialPageRoute(builder:(_)=>
          UniversalMediaPlayerPage(
            initialUrl:selected.url,
            title:'${widget.item.title} • ${episode.title}',
            initialReferer:Anime3rbAdapter.playerReferer,
            initialUserAgent:Anime3rbAdapter.userAgent,
            allowAlternateEngine:true,
          )));
      }
    } catch(e) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('تعذر استخراج رابط الحلقة: $e')));
    } finally { if(mounted)setState(()=>loading=false); }
  }

  Future<void> _loadEpisodes() async {
    if(episodesLoading||widget.item.pageUrl.isEmpty)return;
    setState(()=>episodesLoading=true);
    try{
      final r=await http.get(Uri.parse(widget.item.pageUrl),headers:const {'Accept':'application/json','User-Agent':'LoveVerse-Stremio/1.0'}).timeout(const Duration(seconds:18));
      if(r.statusCode<200||r.statusCode>=300)throw Exception('HTTP ${r.statusCode}');
      final data=jsonDecode(utf8.decode(r.bodyBytes,allowMalformed:true));
      final meta=data is Map?(data['meta'] is Map?data['meta']:data):null;
      final raw=meta is Map?(meta['videos']??meta['episodes']):null;
      if(raw is List){
        final base=Uri.parse(widget.item.streamApiUrl);
        final found=<RepoChapter>[];
        for(final e in raw.whereType<Map>()){
          final id=(e['id']??'').toString();if(id.isEmpty)continue;
          final label=(e['title']??e['name']??'').toString();
          final season=(e['season']??'').toString(),number=(e['episode']??'').toString();
          final title=label.isNotEmpty?label:'${season.isEmpty?'':'الموسم $season • '}الحلقة $number';
          // Replace only the final stream ID path segment. Passing an already
          // percent-encoded ID through Uri.replace(path: ...) double-encodes
          // colons (for example %3A becomes %253A), so Stremio providers
          // cannot match episode IDs and return an empty streams list.
          final segments=base.pathSegments.toList();
          if(segments.isEmpty) continue;
          segments[segments.length-1]='$id.json';
          final endpoint=base.replace(pathSegments:segments).toString();
          found.add(RepoChapter(title,endpoint,streamApiUrl:endpoint));
        }
        if(mounted)setState(()=>episodes=found);
      }
    }catch(e){if(mounted)setState(()=>error='تعذر تحميل قائمة الحلقات: $e');}
    finally{if(mounted)setState(()=>episodesLoading=false);}
  }
  Future<void> _playEpisode(RepoChapter episode) async {
    final endpoint=episode.streamApiUrl.isNotEmpty?episode.streamApiUrl:episode.url;
    if(!_httpUrl(endpoint))return;
    try{
      setState(()=>loading=true);
      final r=await http.get(Uri.parse(endpoint),headers:const {'Accept':'application/json','User-Agent':'LoveVerse-Stremio/1.0'}).timeout(const Duration(seconds:20));
      if(r.statusCode<200||r.statusCode>=300)throw Exception('HTTP ${r.statusCode}');
      final data=jsonDecode(utf8.decode(r.bodyBytes,allowMalformed:true));
      final raw=data is Map?data['streams']:null;
      final found=raw is List?raw.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).where((e)=>_httpUrl(_resolvedStreamUrl(e))).toList():<Map<String,dynamic>>[];
      if(found.isEmpty)throw Exception('لم يعثر المستودع على رابط تشغيل لهذه الحلقة.');
      if(!mounted)return;
      final chosen=await showModalBottomSheet<Map<String,dynamic>>(context:context,showDragHandle:true,builder:(c)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:ListView(shrinkWrap:true,children:[ListTile(title:Text(episode.title),subtitle:const Text('اختَر سيرفر الحلقة')),...found.map((v){return ListTile(leading:const Icon(Icons.play_circle_outline),title:Text((v['name']??v['title']??v['description']??'سيرفر تشغيل').toString()),onTap:()=>Navigator.pop(c,v));})]))));
      if(chosen!=null&&mounted){
        final chosenUrl=_resolvedStreamUrl(chosen);
        final canSync=_syncable(chosenUrl);
        final mode=await showModalBottomSheet<String>(
          context:context,showDragHandle:true,
          builder:(c)=>Directionality(textDirection:TextDirection.rtl,
            child:SafeArea(child:Wrap(children:[
              ListTile(title:Text(episode.title),subtitle:const Text('اختَر طريقة المشاهدة')),
              ListTile(leading:const Icon(Icons.play_arrow),title:const Text('مشاهدة عادية'),subtitle:const Text('تشغيل الحلقة على جهازك فقط'),onTap:()=>Navigator.pop(c,'normal')),
              if(canSync&&!widget.tvMode)ListTile(leading:const Icon(Icons.groups),title:const Text('إنشاء غرفة متزامنة'),subtitle:const Text('شاهد الحلقة مع الآخرين بنفس الوقت'),onTap:()=>Navigator.pop(c,'sync')),
            ]))));
        if(!mounted||mode==null)return;
        if(mode=='sync'){
          Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(
            initialUrl:chosenUrl,initialName:'${widget.item.title} • ${episode.title}',
            cinemaMode:true,
            forceDirect:UniversalMediaLink.classify(chosenUrl)==MediaLinkKind.direct)));
        }else{
          _play(chosenUrl,headers:StremioStreamHeaders.fromStream(chosen));
        }
      }
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر تشغيل الحلقة: $e')));}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> _play(String url,{String referer='',String userAgent='',Map<String,String> headers=const {}}) async {
    if(!_httpUrl(url))return;
    final mode=await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(c)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:Wrap(children:[
      const ListTile(title:Text('اختَر طريقة التشغيل')),
      ListTile(leading:const Icon(Icons.play_circle_outline),title:const Text('المشغّل الاعتيادي'),subtitle:const Text('تشغيل الفيديو داخل التطبيق'),onTap:()=>Navigator.pop(c,'normal')),
      ListTile(leading:const Icon(Icons.web),title:const Text('صفحة السيرفر'),subtitle:const Text('فتح صفحة الموقع داخل التطبيق'),onTap:()=>Navigator.pop(c,'server')),
      ListTile(leading:const Icon(Icons.open_in_browser),title:const Text('متصفح خارجي'),onTap:()=>Navigator.pop(c,'external')),
    ]))));
    if(!mounted||mode==null)return;
    if(mode=='external'){await launchUrl(Uri.parse(url),mode:LaunchMode.externalApplication);return;}
    Navigator.push(context,MaterialPageRoute(builder:(_)=>UniversalMediaPlayerPage(initialUrl:url,title:widget.item.title,forceWeb:mode=='server',initialReferer:referer,initialUserAgent:userAgent,initialHeaders:headers,allowAlternateEngine:true)));
  }
  bool _syncable(String url,{String ytId=''})=>ytId.trim().isNotEmpty||(_httpUrl(url)&&UniversalMediaLink.classify(url)!=MediaLinkKind.invalid);
  String _resolvedStreamUrl(Map<String,dynamic> s){final yt=(s['ytId']??'').toString().trim();if(yt.isNotEmpty)return 'https://www.youtube.com/watch?v=$yt';final primary=(s['url']??'').toString().trim(),external=(s['externalUrl']??'').toString().trim();if(_httpUrl(primary))return primary;if(_httpUrl(external))return external;return primary.isNotEmpty?primary:external;}
  Future<void> _loadStreams() async {
    if(widget.item.streamApiUrl.isEmpty) return;
    setState(()=>loading=true);
    try {
      final r=await http.get(Uri.parse(widget.item.streamApiUrl),headers:const {'Accept':'application/json','User-Agent':'LoveVerse-Stremio/1.0'}).timeout(const Duration(seconds:25));
      if(r.statusCode<200||r.statusCode>=300) throw Exception('HTTP ${r.statusCode}');
      final data=jsonDecode(utf8.decode(r.bodyBytes,allowMalformed:true));
      final raw=data is Map ? data['streams'] : null;
      if(raw is! List) throw Exception('الإضافة لم تُرجع قائمة روابط تشغيل.');
      final found=raw.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).where((e)=>
        _httpUrl(_resolvedStreamUrl(e))
      ).toList();
      if(found.isEmpty) throw Exception('لم تُرجع الإضافة روابط تشغيل مباشرة متوافقة.');
      if(mounted)setState(()=>streams=found);
    } catch(e) { if(mounted)setState(()=>error=e.toString()); }
    finally { if(mounted)setState(()=>loading=false); }
  }
  @override Widget build(BuildContext context) {
    final item=widget.item;
    final direct=item.streamUrl;
    return Directionality(textDirection:TextDirection.rtl,child:Scaffold(
      appBar:AppBar(title:Text(item.title)),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        if(item.poster.startsWith('http'))Image.network(item.poster,height:210,fit:BoxFit.cover),
        Text(item.title,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
        Text(item.description),
        if(item.mediaType=='cloudstream-extension'&&!_isAnime3rbExtension)Card(color:const Color(0xFF4A3822),child:Padding(padding:const EdgeInsets.all(12),child:Text('تم اكتشاف بيانات هذه الإضافة من مستودع CloudStream. هذا المزوّد لا يملك موائم استخراج مخصصاً بعد؛ لن نعرضه كسيرفر تشغيل وهمي.',style:const TextStyle(color:Colors.orangeAccent)))),
        if(_isAnime3rbExtension)const Card(child:Padding(padding:EdgeInsets.all(12),child:Text('موائم Anime3rb: قراءة قائمة الأنميات والحلقات واستخراج المصادر المجانية المتاحة.'))),
        if(episodesLoading)const Padding(padding:EdgeInsets.all(16),child:Center(child:CircularProgressIndicator())),

        if(providerTitles.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text('أنميات Anime3rb (${providerTitles.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
        ...providerTitles.map((title)=>Card(child:ListTile(
          leading:title.poster.startsWith('http')?Image.network(title.poster,width:48,height:64,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Icon(Icons.animation)):const Icon(Icons.animation),
          title:Text(title.title),subtitle:Text(title.description.isEmpty?'فتح قائمة الحلقات':title.description),
          trailing:const Icon(Icons.chevron_left),
          onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMoviePage(item:title,tvMode:widget.tvMode))),
        ))),

        if(episodes.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text('الحلقات (${episodes.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
        ...episodes.map((episode)=>Card(child:ListTile(leading:const Icon(Icons.play_circle_fill,color:_repoAccent),title:Text(episode.title),subtitle:const Text('تشغيل الحلقة'),trailing:const Icon(Icons.chevron_left),onTap:()=>_isAnime3rbTitle?_playAnime3rbEpisode(episode):_playEpisode(episode)))),
        ...item.chapters.map((c)=>ListTile(title:Text(c.title),onTap:()=>c.streamApiUrl.isNotEmpty?_playEpisode(c):_play(c.url))),
        if(item.streamApiUrl.isNotEmpty) FilledButton.icon(
          onPressed:loading?null:_loadStreams,
          icon:loading?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.play_arrow),
          label:Text(loading?'جاري جلب روابط التشغيل':'جلب روابط التشغيل من الإضافة'),
        ),
        if(error!=null) Text(error!,style:const TextStyle(color:Colors.orangeAccent)),
        ...streams.map((s) {
          final url=_resolvedStreamUrl(s),yt=(s['ytId']??'').toString();
          final label=(s['name']??s['title']??s['description']??'سيرفر تشغيل').toString();
          final syncable=_syncable(url,ytId:yt);
          return Card(child:Padding(padding:const EdgeInsets.symmetric(horizontal:8,vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            ListTile(title:Text(label),subtitle:Text(!syncable?'رابط سيرفر غير صالح':UniversalMediaLink.classify(url)==MediaLinkKind.direct?'رابط فيديو مباشر — مزامنة كاملة':'محوّل صفحة موقع — يتزامن إذا كشف مشغّل HTML5'),leading:const Icon(Icons.dns,color:_repoAccent)),
            Row(children:[
              Expanded(child:FilledButton.icon(onPressed:()=>_play(url),icon:const Icon(Icons.play_arrow),label:const Text('تشغيل'))),
              if(syncable&&!widget.tvMode)const SizedBox(width:8),
              if(syncable&&!widget.tvMode)Expanded(child:OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:url,initialName:item.title,cinemaMode:true,forceDirect:UniversalMediaLink.classify(url)==MediaLinkKind.direct))),icon:const Icon(Icons.groups),label:const Text('غرفة متزامنة'))),
            ]),
          ])));
        }),
        if(_httpUrl(direct))FilledButton.icon(onPressed:()=>_play(direct),icon:const Icon(Icons.play_arrow),label:const Text('مشاهدة داخل التطبيق')),
        if(_httpUrl(direct)&&_syncable(direct)&&!widget.tvMode)OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:direct,initialName:item.title,cinemaMode:true,forceDirect:UniversalMediaLink.classify(direct)==MediaLinkKind.direct))),icon:const Icon(Icons.groups),label:const Text('مشاهدة متزامنة')),
        if(direct.isEmpty && item.streamApiUrl.isEmpty)const Text('المستودع لم يوفّر رابط فيديو مباشر لهذا العنوان. افتح تفاصيل العمل أو اختر مزوّداً من روابط التشغيل.')
      ])
    ));
  }
}
class RepositoryMangaPage extends StatelessWidget {
  const RepositoryMangaPage({super.key,required this.item});final RepoItem item;
  Future<void> _loadChapters(BuildContext context) async {
    try {
      final pageUri = Uri.tryParse(item.pageUrl);
      final mangaMatch = pageUri != null && pageUri.host.toLowerCase() == 'mangadex.org'
          ? RegExp(r'/title/([0-9a-fA-F-]{36})').firstMatch(pageUri.path)
          : null;
      List<RepoChapter> chapters;
      if (mangaMatch != null) {
        chapters = await RepositoryStore.fetchMangaDexChapters(mangaMatch.group(1)!);
      } else {
        final source = RepositorySource(id:'detail', name:item.title, url:item.pageUrl, kind:RepositoryKind.manga);
        final found = await RepositoryStore.fetch(source);
        chapters = found.firstWhere((x)=>x.chapters.isNotEmpty, orElse:()=>found.first).chapters;
      }
      if (!context.mounted) return;
      if (chapters.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('الموقع لم يعرض روابط فصول قابلة للاستخراج.')));
        return;
      }
      Navigator.push(context, MaterialPageRoute(builder:(_)=>RepositoryMangaPage(item:RepoItem(
        title:item.title, kind:RepositoryKind.manga, poster:item.poster, description:item.description,
        pageUrl:item.pageUrl, chapters:chapters))));
    } catch(e) {
      if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر استخراج الفصول: '+e.toString())));
    }
  }
  @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:Text(item.title)),body:ListView(padding:const EdgeInsets.all(16),children:[
    if(item.poster.startsWith('http'))Image.network(item.poster,height:180,fit:BoxFit.contain),
    Text(item.title,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
    Text(item.description),
    if(item.chapters.isEmpty && _httpUrl(item.pageUrl))
      FilledButton.icon(onPressed:()=>_loadChapters(context),icon:const Icon(Icons.download),label:const Text('استخراج الفصول من صفحة المانجا')),
    if(item.chapters.isEmpty && !_httpUrl(item.pageUrl)) const Text('هذا العنصر لا يحتوي رابط تفاصيل أو فصول.'),
    ...item.chapters.map((ch)=>ListTile(title:Text(ch.title),leading:const Icon(Icons.menu_book),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>MangaReaderPage(manga:item.title,chapter:ch)))))
  ])));
}
class MangaReaderPage extends StatefulWidget {
  const MangaReaderPage({super.key,required this.manga,required this.chapter});final String manga;final RepoChapter chapter;
  @override State<MangaReaderPage> createState()=>_MangaReaderPageState();
}
class _MangaReaderPageState extends State<MangaReaderPage> {
  int page=0;String? room;List<String> pages=[];bool pagesLoading=false;
  @override void initState(){super.initState();pages=widget.chapter.pages;if(pages.isEmpty&&_httpUrl(widget.chapter.url))_loadPages();}
  Future<void> _loadPages() async {
    setState(()=>pagesLoading=true);
    try {
      final chapterUri = Uri.tryParse(widget.chapter.url);
      final mangaDexMatch = chapterUri != null && chapterUri.host.toLowerCase() == 'api.mangadex.org'
          ? RegExp(r'/at-home/server/([0-9a-fA-F-]{36})').firstMatch(chapterUri.path)
          : null;
      final result = mangaDexMatch != null
          ? await RepositoryStore.fetchMangaDexChapterPages(mangaDexMatch.group(1)!)
          : await RepositoryStore.fetchChapterPages(widget.chapter.url);
      if (mounted) setState(()=>pages=result);
    } catch(e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر تحميل صور الفصل: '+e.toString())));
    } finally {
      if(mounted) setState(()=>pagesLoading=false);
    }
  }
  Future<void> _create() async {
    final currentPages=pages;if(currentPages.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('الفصل لا يحتوي روابط صور مباشرة للمزامنة.')));return;}
    final uid=FirebaseAuth.instance.currentUser?.uid;if(uid==null)return;
    try{final code=(100000+DateTime.now().microsecondsSinceEpoch%900000).toString();final ref=await FirebaseFirestore.instance.collection('mangaReadRooms').add({'hostUid':uid,'roomCode':code,'mangaTitle':widget.manga,'chapterTitle':widget.chapter.title,'pageIndex':page,'pageCount':currentPages.length,'members':[uid],'active':true,'createdAt':FieldValue.serverTimestamp(),'updatedAt':FieldValue.serverTimestamp()});if(!mounted)return;setState(()=>room=ref.id);await Clipboard.setData(ClipboardData(text:code));ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('غرفة القراءة '+code+' جاهزة وتم نسخ الرمز.')));}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر إنشاء الغرفة: '+e.toString())));}
  }
  Future<void> _join() async {
    final code=TextEditingController();final ok=await showDialog<bool>(context:context,builder:(c)=>Directionality(textDirection:TextDirection.rtl,child:AlertDialog(title:const Text('الانضمام لغرفة'),content:TextField(controller:code,maxLength:6,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'رمز الغرفة')),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('انضمام'))])));
    if(ok!=true||code.text.trim().length!=6)return;
    try{final q=await FirebaseFirestore.instance.collection('mangaReadRooms').where('roomCode',isEqualTo:code.text.trim()).where('active',isEqualTo:true).limit(1).get();if(q.docs.isEmpty)throw Exception('لم يتم العثور على الغرفة');final d=q.docs.first,data=d.data();if(data['mangaTitle']!=widget.manga||data['chapterTitle']!=widget.chapter.title)throw Exception('الغرفة لفصل مختلف');await d.reference.update({'members':FieldValue.arrayUnion([FirebaseAuth.instance.currentUser!.uid])});if(mounted)setState((){room=d.id;page=(data['pageIndex'] as num?)?.toInt()??0;});}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر الانضمام: '+e.toString())));}
  }
  Future<void> _setPage(int n) async {final p=n.clamp(0,pages.length-1).toInt();setState(()=>page=p);if(room!=null)await FirebaseFirestore.instance.collection('mangaReadRooms').doc(room).update({'pageIndex':p,'updatedAt':FieldValue.serverTimestamp()});}
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.chapter.title),
          actions: [
            if (room == null)
              IconButton(onPressed: _create, icon: const Icon(Icons.group_add)),
            if (room == null)
              IconButton(onPressed: _join, icon: const Icon(Icons.login)),
          ],
        ),
        body: pages.isEmpty
            ? Center(
                child: pagesLoading
                    ? const CircularProgressIndicator()
                    : const Text(
                        'لا توجد صفحات صور قابلة للقراءة في هذا الفصل.',
                        textAlign: TextAlign.center,
                      ),
              )
            : Column(
                children: [
                  if (room != null)
                    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream: FirebaseFirestore.instance
                          .collection('mangaReadRooms')
                          .doc(room)
                          .snapshots(),
                      builder: (context, snapshot) {
                        final data = snapshot.data?.data();
                        if (data == null) return const SizedBox.shrink();
                        final remotePage =
                            (data['pageIndex'] as num?)?.toInt() ?? 0;
                        if (remotePage != page &&
                            remotePage >= 0 &&
                            remotePage < pages.length) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) setState(() => page = remotePage);
                          });
                        }
                        final members = data['members'] as List?;
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          color: Colors.deepPurple.withValues(alpha: .3),
                          child: Text(
                            'مزامنة مباشرة • ${members?.length ?? 1} قارئ',
                            textAlign: TextAlign.center,
                          ),
                        );
                      },
                    ),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      color: Colors.black,
                      child: PageView.builder(
                        itemCount: pages.length,
                        onPageChanged: _setPage,
                        itemBuilder: (context, index) {
                          return InteractiveViewer(
                            minScale: 1,
                            maxScale: 4,
                            child: SizedBox.expand(
                              child: Image.network(
                                pages[index],
                                width: double.infinity,
                                height: double.infinity,
                                fit: BoxFit.contain,
                                cacheWidth: 1200,
                                loadingBuilder: (context, child, progress) {
                                  if (progress == null) return child;
                                  return const Center(
                                    child: CircularProgressIndicator(),
                                  );
                                },
                                errorBuilder: (context, error, stackTrace) {
                                  return const Center(
                                    child: Text('تعذر تحميل الصفحة'),
                                  );
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: page > 0 ? () => _setPage(page - 1) : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                        Expanded(
                          child: Text(
                            'الصفحة ${page + 1} من ${pages.length}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        IconButton(
                          onPressed: page < pages.length - 1
                              ? () => _setPage(page + 1)
                              : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
).hasMatch(chapterId)) {
      throw Exception('معرّف الفصل غير صالح.');
    }
    final uri=Uri.https('api.mangadex.org','/at-home/server/$chapterId');
    final response=await http.get(uri,headers:const {
      'Accept':'application/json',
      'User-Agent':'LoveVerseReader/1.0 (Android)',
    }).timeout(const Duration(seconds:25));
    if(response.statusCode<200||response.statusCode>=300) {
      throw Exception('MangaDex chapter server HTTP ${response.statusCode}');
    }
    final decoded=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
    if(decoded is! Map||decoded['baseUrl']==null||decoded['chapter'] is! Map) {
      throw Exception('استجابة خادم صفحات MangaDex غير مكتملة.');
    }
    final chapter=decoded['chapter'] as Map;
    final hash=(chapter['hash']??'').toString();
    final files=chapter['data'] is List
        ? (chapter['data'] as List).whereType<String>().toList()
        : <String>[];
    if(hash.isEmpty||files.isEmpty)throw Exception('الفصل لا يحتوي صوراً متاحة.');
    final base=(decoded['baseUrl']??'').toString();
    return files.map((file)=>'$base/data/$hash/${Uri.encodeComponent(file)}').toList();
  }

  static Future<List<String>> fetchChapterPages(String url) async {
    if(!_httpUrl(url)) return const [];
    final response=await http.get(Uri.parse(url),headers: {
      'Accept':'text/html,application/xhtml+xml,application/json,image/avif,image/webp,image/apng,*/*',
      'User-Agent':'Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 Chrome/131.0 Mobile Safari/537.36',
      'Referer': Uri.parse(url).origin + '/'
    }).timeout(const Duration(seconds:25));
    if(response.statusCode<200||response.statusCode>=300) throw Exception('HTTP '+response.statusCode.toString());
    final body=utf8.decode(response.bodyBytes,allowMalformed:true);
    final pages=_htmlImages(body,url);
    if(pages.isEmpty) throw Exception('لم أجد صور صفحات داخل رابط الفصل.');
    return pages;
  }

  static List<String> _htmlVideoLinks(String body, String base) {
    final out=<String>{};
    final tagPattern=RegExp(r'<(?:video|source)\b[^>]*>',caseSensitive:false);
    final metaPattern=RegExp(r'<meta\b[^>]*(?:property|name)\s*=\s*["\x27](?:og:video(?::url)?|twitter:player:stream)["\x27][^>]*>',caseSensitive:false);
    final attrs=RegExp(r'''(?:src|href|data-src|data-video|data-url|content)\s*=\s*["']([^"']+)["']''',caseSensitive:false);
    for(final pattern in [tagPattern,metaPattern]) {
      for(final match in pattern.allMatches(body)) {
        final value=attrs.firstMatch(match.group(0)??'')?.group(1);
        if(value==null) continue;
        final url=_absolute(base,value);
        if(_httpUrl(url)) out.add(url);
      }
    }
    final embedded=RegExp(r'''https?:\/\/[^\s"'<>\\]+?\.(?:m3u8|mpd|mp4|m4v|webm)(?:\?[^\s"'<>\\]*)?''',caseSensitive:false);
    for(final match in embedded.allMatches(body)) {
      final value=match.group(0)!.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
      final url=_absolute(base,value);
      if(_httpUrl(url)) out.add(url);
    }
    return out.toList();
  }

  static List<String> _htmlPlayerFrames(String body, String base) {
    final out=<String>{};
    final tags=RegExp(r'<iframe\b[^>]*>',caseSensitive:false);
    final attrs=RegExp(r'''(?:src|data-src|data-lazy-src)\s*=\s*["']([^"']+)["']''',caseSensitive:false);
    for(final match in tags.allMatches(body)) {
      final value=attrs.firstMatch(match.group(0)??'')?.group(1);
      if(value==null) continue;
      final url=_absolute(base,value);
      if(_httpUrl(url)) out.add(url);
    }
    return out.toList();
  }

  static List<RepoItem> _parseHtml(String body, RepositorySource source,{int skip=0}) {
    final titleMatch=RegExp(r'<title[^>]*>(.*?)</title>',caseSensitive:false,dotAll:true).firstMatch(body);
    final pageTitle=titleMatch==null?'مانجا':_text(titleMatch.group(1)!);
    final images=_htmlImages(body,source.url);
    if(source.kind==RepositoryKind.movies) {
      final videos=_htmlVideoLinks(body,source.url);
      if(videos.isNotEmpty) {
        return videos.map((url)=>RepoItem(title:pageTitle,kind:source.kind,pageUrl:source.url,
          streamUrl:url,category:_inferRepoCategory(pageTitle),mediaType:'direct-video')).toList();
      }
      final frames=_htmlPlayerFrames(body,source.url);
      if(frames.isNotEmpty) {
        return frames.map((url)=>RepoItem(title:pageTitle,kind:source.kind,pageUrl:url,
          streamUrl:url,category:_inferRepoCategory(pageTitle),mediaType:'embedded-player')).toList();
      }
    }
    final chapters=<RepoChapter>[];
    final anchor=RegExp(r'<a\b([^>]*)>(.*?)</a>',caseSensitive:false,dotAll:true);
    final href=RegExp(r'''href\s*=\s*["']([^"']+)["']''',caseSensitive:false);
    final chapterWord=RegExp(r'(chapter|chap|الفصل|فصل|الحلقة|volume|vol\.?|\d{1,4})',caseSensitive:false);
    final seen=<String>{};
    for(final m in anchor.allMatches(body)) {
      final h=href.firstMatch(m.group(1)??'');
      if(h==null) continue;
      final url=_absolute(source.url,h.group(1)!);
      final label=_text(m.group(2)??'');
      if(!_httpUrl(url) || url==source.url || label.isEmpty || !chapterWord.hasMatch(label) || !seen.add(url)) continue;
      chapters.add(RepoChapter(label,url));
    }
    final chapterPage=RegExp(r'(chapter|chap|الفصل|فصل|/ch[-/]|/chapter[-/])',caseSensitive:false).hasMatch(source.url+' '+pageTitle);
    if(images.length>=3 && (chapterPage || (chapters.isEmpty && !body.toLowerCase().contains('<a ')))) {
      return [RepoItem(title:pageTitle,kind:source.kind,pageUrl:source.url,
        chapters:[RepoChapter('الفصل الحالي',source.url,pages:images)])];
    }
    if(chapters.isNotEmpty) {
      return [RepoItem(title:pageTitle,kind:source.kind,pageUrl:source.url,chapters:chapters)];
    }
    // A listing page: expose linked manga cards with their cover and detail URL.
    final out=<RepoItem>[];
    for(final m in anchor.allMatches(body)) {
      final h=href.firstMatch(m.group(1)??'');
      if(h==null) continue;
      final url=_absolute(source.url,h.group(1)!);
      if(!_httpUrl(url) || url==source.url) continue;
      final block=m.group(0)!;
      final im=_htmlImages(block,source.url);
      final label=_text(m.group(2)??'');
      if(label.isEmpty && im.isEmpty) continue;
      out.add(RepoItem(title:label.isEmpty?'مانجا':label,kind:source.kind,
        poster:im.isEmpty?'':im.first,pageUrl:url));
    }
    if(out.isNotEmpty) return out.skip(skip).take(40).toList();
    throw Exception('تعذر فهم صفحة المستودع. جرّب رابط API أو رابط صفحة الفهرس/الفصل مباشرة.');
  }

  static List<RepoItem> _parseOpdsXml(String body, RepositorySource source,{int skip=0}) {
    final doc=xml.XmlDocument.parse(body);
    final out=<RepoItem>[];
    for(final entry in doc.findAllElements('entry')) {
      String value(String name) { final nodes=entry.findElements(name); return nodes.isEmpty?'':nodes.first.innerText; }
      String link(String rel) {
        for(final e in entry.findElements('link')) {
          if(e.getAttribute('rel')==rel || (rel=='image' && (e.getAttribute('rel')??'').contains('image'))) {
            final href=e.getAttribute('href')??'';
            final absolute=_absolute(source.url,href);
            if(absolute.isNotEmpty) return absolute;
          }
        }
        return '';
      }
      final title=value('title');
      final cover=link('http://opds-spec.org/image');
      final acquisition=link('http://opds-spec.org/acquisition');
      if(title.isNotEmpty) out.add(RepoItem(title:title,kind:source.kind,poster:cover,
        pageUrl:acquisition,streamUrl:acquisition));
    }
    if(out.isEmpty) throw Exception('ملف XML ليس فهرس OPDS يحتوي عناوين.');
    return out.skip(skip).take(40).toList();
  }

  static Future<List<RepoItem>> _fetchStremioCatalogs(String manifestBody, RepositorySource source,{int skip=0,String searchQuery=''}) async {
    final manifest=jsonDecode(manifestBody);
    final addon=StremioAddonManifest.parse(manifest);
    if(addon==null || !addon.supportsResource('catalog')) {
      throw Exception('ملف الإضافة لا يعلن مورد catalog صالحاً وفق صيغة Stremio.');
    }
    final manifestUri=Uri.parse(source.url);
    final base=manifestUri.path.toLowerCase().endsWith('manifest.json')
        ? manifestUri.resolve('.')
        : manifestUri.resolve('manifest.json').resolve('.');
    final catalogs=addon.catalogs;
    if(catalogs.isEmpty) throw Exception('الإضافة لا تحتوي كتالوجات.');
    final requests=catalogs.map((catalog) async {
      final type=(catalog['type']??'').toString();
      final id=(catalog['id']??'').toString();
      final catalogName=(catalog['name']??id).toString();
      // Add-ons may expose provider-defined types such as anime, tv, channel,
      // or hentai. Preserve the native type, but constrain both path segments
      // so a malformed manifest cannot inject URL path components.
      if(!StremioAddonManifest.isSafeResourceSegment(type) ||
          !StremioAddonManifest.isSafeResourceSegment(id)) return <RepoItem>[];
      final extra=(catalog['extra'] is List?(catalog['extra'] as List).whereType<Map>().map((e)=>(e['name']??'').toString()).toSet():<String>{});
      final pathParts=<String>[];
      if(searchQuery.trim().isNotEmpty&&extra.contains('search')) pathParts.add('search=${Uri.encodeComponent(searchQuery.trim())}');
      if(skip>0&&extra.contains('skip')) pathParts.add('skip=$skip');
      final suffix=pathParts.isEmpty?'':'/'+pathParts.join('/');
      final safeType=Uri.encodeComponent(type);
      final safeId=Uri.encodeComponent(id);
      final endpoint=base.resolve('catalog/$safeType/$safeId$suffix.json');
      try {
        final response=await http.get(endpoint,headers:const {
          'Accept':'application/json',
          'User-Agent':'LoveVerse-Stremio/1.0'
        }).timeout(const Duration(seconds:25));
        if(response.statusCode<200||response.statusCode>=300) return <RepoItem>[];
        final payload=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
        if(payload is! Map || payload['metas'] is! List) return <RepoItem>[];
        return (payload['metas'] as List).whereType<Map>().map((raw) {
          final m=Map<String,dynamic>.from(raw);
          final metaId=(m['id']??'').toString();
          final rawTitle=(m['name']??m['title']??'بدون عنوان').toString();
          dynamic parent=m['seriesTitle']??m['seriesName']??m['showTitle']??m['showName']??m['parentTitle']??m['parentName']??m['series'];
          if(parent is Map) parent=parent['title']??parent['name']??'';
          final groupTitle=(parent??'').toString().trim();
          final groupId=(m['seriesId']??m['series_id']??m['showId']??m['show_id']??m['parentId']??m['parent_id']??'').toString().trim();
          final groupKey=groupId.isNotEmpty?groupId:(groupTitle.isNotEmpty?groupTitle.toLowerCase():'');
          final season=(m['season']??'').toString().trim();
          final episode=(m['episode']??m['episodeNumber']??m['episode_number']??'').toString().trim();
          final episodeType=(m['type']??'').toString().toLowerCase()=='episode';
          final isEpisode=groupKey.isNotEmpty&&(season.isNotEmpty||episode.isNotEmpty||episodeType);
          final title=isEpisode&&groupTitle.isNotEmpty?groupTitle:rawTitle;
          if(!StremioAddonManifest.isSafeResourceSegment(metaId)) return null;
          final safeMetaId=Uri.encodeComponent(metaId);
          final metaUrl=base.resolve('meta/$safeType/$safeMetaId.json').toString();
          final streamUrl=base.resolve('stream/$safeType/$safeMetaId.json').toString();
          final genres=(m['genres'] is List?(m['genres'] as List).join(' '):(m['genres']??'').toString());
          final language=(m['language']??m['lang']??'').toString();
          final country=(m['country'] is List?(m['country'] as List).join(' '):(m['country']??'').toString());
          final episodeLabel=rawTitle!='بدون عنوان'?rawTitle:'${season.isEmpty?'':'الموسم $season • '}الحلقة ${episode.isEmpty?'؟':episode}';
          return RepoItem(
            title:title,
            kind:RepositoryKind.movies,
            mediaType:type,
            language:'$language $country',
            tags:genres+' '+catalogName,
            category:_inferRepoCategory(catalogName+' '+type+' '+(m['genres']??'').toString()+' '+(m['year']??'').toString()),
            poster:(m['seriesPoster']??m['showPoster']??m['poster']??m['posterShape']??'').toString(),
            description:(m['seriesDescription']??m['description']??m['year']??'').toString(),
            pageUrl:metaUrl,
            streamApiUrl:streamUrl,
            seriesGroupId:isEpisode?groupKey:'',
            episodeLabel:isEpisode?episodeLabel:'',
          );
        }).whereType<RepoItem>().toList();
      } catch (_) { return <RepoItem>[]; }
    }).toList();
    final groups=await Future.wait(requests);
    final out=groups.expand((x)=>x).toList();
    if(out.isEmpty) throw Exception('تم التعرف على إضافة Stremio، لكن لم تُرجع كتالوجاتها عناوين. قد تحتاج الإضافة إعداد مزوّداتها أولاً.');
    return out;
  }

  static Future<List<RepoItem>> fetch(RepositorySource source,{int skip=0,String searchQuery=''}) async {
    if(!_httpUrl(source.url)) throw Exception('رابط غير صالح');
    var fetchUri=Uri.parse(source.url);
    final isMangaDex=source.kind==RepositoryKind.manga &&
        fetchUri.host.toLowerCase()=='api.mangadex.org' &&
        fetchUri.path.toLowerCase()=='/manga';
    if(isMangaDex) {
      final params=<String,String>{
        'limit':'40',
        'offset':skip.toString(),
        'includes[]':'cover_art',
        'order[followedCount]':'desc',
      };
      if(searchQuery.trim().isNotEmpty) params['title']=searchQuery.trim();
      fetchUri=fetchUri.replace(queryParameters:params);
    }
    final isInternetArchive=fetchUri.host.toLowerCase()=='archive.org' &&
        fetchUri.path.toLowerCase().contains('advancedsearch.php');
    if(isInternetArchive) {
      final term=searchQuery.trim();
      final safeTerm=term.replaceAll('\\',' ').replaceAll('"',' ').replaceAll(RegExp(r'[^\p{L}\p{N} ._-]',unicode:true),' ').trim();
      final q=term.isEmpty ? 'mediatype:movies' :
          'mediatype:movies AND (title:(' + safeTerm + ') OR description:(' + safeTerm + '))';
      fetchUri=fetchUri.replace(queryParameters:{
        'q':q,'fl[]':'identifier,title,description,year,creator,subject',
        'rows':'40','page':(skip~/40+1).toString(),'output':'json',
        'sort[]':'downloads desc',
      });
    }
    if(source.kind==RepositoryKind.manga && fetchUri.path.toLowerCase().endsWith('/index.pb')) {
      fetchUri=fetchUri.replace(path:fetchUri.path.replaceAll('/index.pb','/index.json'));
    }
    final r=await http.get(fetchUri,headers:const {
      'Accept':'application/json, application/opds+json, application/atom+xml, application/xml, text/html, text/plain, */*',
      'User-Agent':'LoveVerseReader/1.0'
    }).timeout(const Duration(seconds:25));
    if(r.statusCode<200||r.statusCode>=300) throw Exception('HTTP '+r.statusCode.toString());
    final body=utf8.decode(r.bodyBytes,allowMalformed:true).trim();
    if(body.isEmpty) throw Exception('المستودع فارغ');
    if(isMangaDex) {
      final decoded=jsonDecode(body);
      final raw=decoded is Map && decoded['data'] is List
          ? (decoded['data'] as List).whereType<Map>().toList()
          : <Map>[];
      if(raw.isEmpty) throw Exception('MangaDex لم يُرجع نتائج لهذا البحث.');
      final out=<RepoItem>[];
      for(final entry in raw) {
        final attributes=entry['attributes'] is Map
            ? Map<String,dynamic>.from(entry['attributes'] as Map)
            : <String,dynamic>{};
        final id=(entry['id']??'').toString();
        if(id.isEmpty) continue;
        final titles=attributes['title'] is Map
            ? Map<String,dynamic>.from(attributes['title'] as Map)
            : <String,dynamic>{};
        final title=(titles['en']??titles['ja-ro']??titles.values.firstOrNull??'مانجا').toString();
        final descriptions=attributes['description'] is Map
            ? Map<String,dynamic>.from(attributes['description'] as Map)
            : <String,dynamic>{};
        final description=(descriptions['en']??descriptions['ar']??descriptions.values.firstOrNull??'').toString();
        var cover='';
        final relationships=entry['relationships'] is List
            ? (entry['relationships'] as List).whereType<Map>()
            : const <Map>[];
        for(final relation in relationships) {
          if(relation['type']!='cover_art') continue;
          final coverId=(relation['id']??'').toString();
          final coverAttributes=relation['attributes'] is Map
              ? Map<String,dynamic>.from(relation['attributes'] as Map)
              : <String,dynamic>{};
          final file=(coverAttributes['fileName']??'').toString();
          if(coverId.isNotEmpty&&file.isNotEmpty) {
            cover='https://uploads.mangadex.org/covers/$id/$file.256.jpg';
            break;
          }
        }
        final tags=attributes['tags'] is List
            ? (attributes['tags'] as List).whereType<Map>().map((tag) {
                final a=tag['attributes'] is Map ? tag['attributes'] as Map : const {};
                final names=a['name'] is Map ? a['name'] as Map : const {};
                return (names['en']??names['ar']??'').toString();
              }).where((x)=>x.isNotEmpty).join(' • ')
            : '';
        out.add(RepoItem(
          title:title,
          kind:RepositoryKind.manga,
          poster:cover,
          description:description,
          pageUrl:'https://mangadex.org/title/$id',
          category:tags.isEmpty?'مانجا':tags,
          mediaType:'manga',
          language:(attributes['originalLanguage']??'').toString(),
          tags:tags,
        ));
      }
      if(out.isEmpty) throw Exception('لم أجد عناوين مانجا قابلة للعرض في نتيجة MangaDex.');
      return out;
    }
    if(isInternetArchive) {
      final decoded=jsonDecode(body);
      final docs=decoded is Map && decoded['response'] is Map &&
          decoded['response']['docs'] is List
          ? (decoded['response']['docs'] as List).whereType<Map>().toList()
          : <Map>[];
      if(docs.isEmpty) throw Exception('Internet Archive لم يُرجع نتائج لهذا البحث.');
      final resolved=await Future.wait(docs.take(24).map((raw) async {
        final id=(raw['identifier']??'').toString().trim();
        if(id.isEmpty || !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(id)) return null;
        try {
          final metaUri=Uri.https('archive.org','/metadata/$id');
          final metaResponse=await http.get(metaUri,headers:const {'Accept':'application/json'})
              .timeout(const Duration(seconds:18));
          if(metaResponse.statusCode<200||metaResponse.statusCode>=300) return null;
          final meta=jsonDecode(utf8.decode(metaResponse.bodyBytes,allowMalformed:true));
          final files=meta is Map && meta['files'] is List
              ? (meta['files'] as List).whereType<Map>().toList()
              : <Map>[];
          final candidates=files.where((file) {
            final name=(file['name']??'').toString().toLowerCase();
            final format=(file['format']??'').toString().toLowerCase();
            return (name.endsWith('.mp4')||name.endsWith('.m4v')||
                name.endsWith('.webm')||name.endsWith('.ogv')) &&
                !name.contains('_thumb') && !name.contains('sample') &&
                file['private']?.toString()!='true' &&
                (format.contains('mpeg4')||format.contains('webm')||
                 format.contains('ogg')||name.endsWith('.mp4')||
                 name.endsWith('.webm')||name.endsWith('.ogv'));
          }).toList();
          if(candidates.isEmpty) return null;
          candidates.sort((a,b) {
            final asize=int.tryParse((a['size']??'0').toString())??0;
            final bsize=int.tryParse((b['size']??'0').toString())??0;
            return bsize.compareTo(asize);
          });
          final fileName=(candidates.first['name']??'').toString();
          if(fileName.isEmpty) return null;
          final encoded=fileName.split('/').map(Uri.encodeComponent).join('/');
          final stream='https://archive.org/download/$id/$encoded';
          final title=(raw['title']??id).toString();
          final subjects=raw['subject'] is List?(raw['subject'] as List).join(' '):(raw['subject']??'').toString();
          return RepoItem(
            title:title,kind:RepositoryKind.movies,
            poster:'https://archive.org/services/img/$id',
            description:(raw['year']??'').toString() + ' • Internet Archive • ' + _text((raw['description']??'').toString()),
            pageUrl:'https://archive.org/details/$id',streamUrl:stream,
            category:_inferRepoCategory('$title $subjects'),
            mediaType:'movie',language:'متعدد اللغات',tags:subjects,
          );
        } catch (_) { return null; }
      }));
      final out=resolved.whereType<RepoItem>().toList();
      if(out.isEmpty) throw Exception('وجدنا نتائج في Internet Archive لكن لم نعثر على ملفات فيديو قابلة للتشغيل بينها.');
      return out;
    }
    if(body.startsWith('#EXTM3U')) {
      if(source.kind==RepositoryKind.manga) throw Exception('قوائم M3U للفيديو وليست مستودعات مانجا.');
      final out=<RepoItem>[]; var title='فيديو'; var category='أفلام';
      for(final line in const LineSplitter().convert(body)) {
        final v=line.trim();
        if(v.startsWith('#EXTINF:')) {
          final n=v.lastIndexOf(','); if(n>=0) title=v.substring(n+1).trim();
          final group=RegExp(r'''group-title="([^"]+)"''',caseSensitive:false).firstMatch(v)?.group(1);
          category=group?.trim().isNotEmpty==true?group!.trim():_inferRepoCategory(title);
        }
        else if(_httpUrl(v)&&!v.startsWith('#')) { out.add(RepoItem(title:title,kind:source.kind,streamUrl:v,category:category)); title='فيديو'; category='أفلام'; }
      }
      return out.skip(skip).take(40).toList();
    }
    dynamic data;
    try { data=jsonDecode(body); } catch (_) {}
    if(source.kind==RepositoryKind.manga && data is Map && data['plugins'] is List) {
      final out=<RepoItem>[];
      for(final rawPlugin in (data['plugins'] as List).whereType<Map>()) {
        final p=Map<String,dynamic>.from(rawPlugin);
        final entry=(p['entry']??'').toString();
        if(entry.isEmpty) continue;
        final scriptUri=fetchUri.resolve(entry);
        String home='';
        try {
          final script=await http.get(scriptUri,headers:const {'Accept':'text/javascript,*/*','User-Agent':'LoveVerseReader/1.0'}).timeout(const Duration(seconds:18));
          if(script.statusCode>=200&&script.statusCode<300) {
            final match=RegExp(r'''(?:const|let|var)\s+BASE\s*=\s*["'](https?://[^"']+)["']''').firstMatch(utf8.decode(script.bodyBytes,allowMalformed:true));
            home=match?.group(1)??'';
          }
        } catch (_) {}
        if(!_httpUrl(home)) continue;
        out.add(RepoItem(title:(p['name']??p['id']??'مانجا').toString(),
          kind:RepositoryKind.manga,poster:(p['icon']??'').toString(),
          description:(p['lang']??'all').toString()+' • مزوّد Harbor',
          pageUrl:home,category:(p['lang']??'عربي').toString()));
      }
      if(out.isNotEmpty) return out;
      throw Exception('تم التعرف على Harbor لكن تعذر استخراج مواقع المزوّدات من ملفات الإضافات.');
    }
    if(source.kind==RepositoryKind.manga && data is Map && data['extensionList'] is Map) {
      final extRoot=data['extensionList'] as Map;
      final extensions=extRoot['extensions'];
      if(extensions is List) {
        final out=<RepoItem>[];
        for(final rawExt in extensions.whereType<Map>()) {
          final ext=Map<String,dynamic>.from(rawExt);
          final resources=ext['resources'] is Map?Map<String,dynamic>.from(ext['resources'] as Map):<String,dynamic>{};
          final sources=ext['sources'];
          if(sources is! List) continue;
          for(final rawSource in sources.whereType<Map>()) {
            final sourceData=Map<String,dynamic>.from(rawSource);
            final home=(sourceData['baseUrl']??sourceData['homeUrl']??'').toString();
            if(!_httpUrl(home)) continue;
            out.add(RepoItem(title:(sourceData['name']??ext['name']??'مانجا').toString(),
              kind:RepositoryKind.manga,poster:(resources['iconUrl']??'').toString(),
              description:(sourceData['language']??'all').toString()+' • '+(ext['versionName']??'').toString(),
              pageUrl:home,category:(sourceData['language']??'all').toString()));
          }
        }
        if(out.isNotEmpty) return out;
      }
    }
    if(CompatibleProviderCatalog.isManifest(data)) {
      final providers=CompatibleProviderCatalog.providers(data);
      final out=<RepoItem>[];
      for(final provider in providers) {
        final endpoint=CompatibleProviderCatalog.catalogUri(fetchUri,provider);
        if(endpoint==null) continue;
        try {
          final response=await http.get(endpoint,headers:const {
            'Accept':'application/json',
            'User-Agent':'LoveVerse-CompatibleProvider/1.0'
          }).timeout(const Duration(seconds:20));
          if(response.statusCode<200||response.statusCode>=300) continue;
          final payload=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
          for(final raw in CompatibleProviderCatalog.parseItems(payload)) {
            final mapped=Map<String,dynamic>.from(raw);
            final item=RepoItem.fromMap(mapped,source.kind);
            out.add(RepoItem(
              title:item.title,kind:item.kind,poster:item.poster,
              description:item.description,pageUrl:item.pageUrl,
              streamUrl:item.streamUrl,streamApiUrl:item.streamApiUrl,
              chapters:item.chapters,category:item.category,
              mediaType:item.mediaType,language:item.language,tags:item.tags,
            ));
          }
        } catch (_) {}
      }
      if(out.isEmpty) throw Exception('تم التعرف على صيغة مزوّدات LoveVerse لكن لم تُرجع أي عناوين قابلة للقراءة.');
      return out.skip(skip).take(40).toList();
    }
    if(data is Map && data['resources'] is List && data['catalogs'] is List) {
      return _fetchStremioCatalogs(body,source,skip:skip,searchQuery:searchQuery);
    }
    // CloudStream repository manifests expose metadata in repo.json and
    // plugins.json. This catalog layer never treats .cs3 files as runnable.
    final cloudStreamManifest = CloudStreamRepositoryManifest.parse(data, fetchUri);
    if(cloudStreamManifest != null) {
      final out=<RepoItem>[];
      for(final listUri in cloudStreamManifest.pluginLists) {
        try {
          final response=await http.get(listUri,headers:const {
            'Accept':'application/json',
            'User-Agent':'LoveVerse-ExtensionCatalog/1.0'
          }).timeout(const Duration(seconds:20));
          if(response.statusCode<200||response.statusCode>=300) continue;
          final pluginData=jsonDecode(utf8.decode(response.bodyBytes,allowMalformed:true));
          for(final plugin in CloudStreamPluginInfo.parseList(pluginData,listUri)) {
            if(!plugin.isEnabled) continue;
            out.add(RepoItem(
              title:plugin.name,
              kind:source.kind,
              poster:plugin.iconUrl,
              description:'إضافة CloudStream • ${plugin.language} • v${plugin.version} • تحتاج محرك توافق للمصادر',
              pageUrl:plugin.url,
              category:'إضافات CloudStream',
              mediaType:'cloudstream-extension',
              language:plugin.language,
              tags:'${plugin.description} ${plugin.tvTypes.join(' ')} ${plugin.fileHash}',
            ));
          }
        } catch (_) {}
      }
      if(out.isEmpty) throw Exception('تم التعرف على مستودع CloudStream لكن لم نجد إضافات مفعّلة قابلة للقراءة.');
      return out.skip(skip).take(200).toList();
    }
    if(data is Map || data is List) {
      dynamic list=data;
      if(data is Map) {
        // Common generic JSON and OPDS 2.0 collection shapes.
        for(final k in ['items','manga','comics','books','publications','entries','chapters','volumes','results','data','catalog','content']) {
          if(data[k] is List) { list=data[k]; break; }
          if(data[k] is Map) {
            final nested=data[k] as Map;
            for(final nk in ['items','manga','chapters','results','data','publications']) {
              if(nested[nk] is List) { list=nested[nk]; break; }
            }
            if(list is List) break;
          }
        }
      }
      if(list is List) {
        final out=<RepoItem>[];
        for(final e in (list is List ? list.take(2000) : const [])) {
          if(e is Map) {
            final m=Map<String,dynamic>.from(e);
            out.add(RepoItem.fromMap(normalizeOpds2Publication(m,Uri.parse(source.url)),source.kind));
          }
        }
        if(out.isNotEmpty) return out.skip(skip).take(40).toList();
      }
    }
    if(body.startsWith('<') && (body.contains('<feed') || body.contains('<entry'))) {
      try { return _parseOpdsXml(body,source,skip:skip); } catch (_) {}
    }
    if(body.startsWith('<') || RegExp(r'<(html|body|div|a|img)\b',caseSensitive:false).hasMatch(body)) {
      return _parseHtml(body,source,skip:skip);
    }
    throw Exception('الصيغة غير مدعومة حالياً. الصيغ المدعومة: JSON الشائع، OPDS/Atom XML، صفحات HTML القابلة للاستخراج. ملفات الإضافات الثنائية أو المشفّرة تحتاج محوّلاً خاصاً.');
  }
}

class RepositoryHubPage extends StatelessWidget {
  const RepositoryHubPage({super.key,this.tvMode=false});
  final bool tvMode;
  @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:const Text('المستودعات')),body:ListView(padding:const EdgeInsets.all(16),children:[
    _RepoCategory(tvMode:tvMode,kind:RepositoryKind.movies,title:'مستودعات الأفلام والمسلسلات',subtitle:'أفلام • مسلسلات • أنمي • قوائم M3U',icon:Icons.movie_filter,colors:const [Color(0xFF4A2E75),Color(0xFF171A36)]),
    if(!tvMode) const SizedBox(height:14),
    if(!tvMode) _RepoCategory(tvMode:tvMode,kind:RepositoryKind.manga,title:'مستودعات المانجا',subtitle:'مانجا • مانهوا • فصول • قارئ صفحات',icon:Icons.menu_book,colors:const [Color(0xFF174E58),Color(0xFF171A36)]),
    const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('يدعم JSON وOPDS وHTML، وفهارس Harbor، وKeiyoushi عبر نسخة JSON من الفهرس الثنائي. تُعرض مواقع المزوّدات داخل التطبيق مع استخراج صفحات HTML المتاحة؛ الإضافات الثنائية التي تتطلب تشغيل APK/JAR أو محرك JavaScript خاص لا تُنفّذ كإضافات أصلية.',style:TextStyle(color:Colors.white70))))
  ])));
}
class _RepoCategory extends StatelessWidget {
  const _RepoCategory({required this.kind,required this.title,required this.subtitle,required this.icon,required this.colors,this.tvMode=false});
  final RepositoryKind kind; final bool tvMode;final String title,subtitle;final IconData icon;final List<Color> colors;
  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RepositoryCategoryPage(kind: kind,tvMode:tvMode))),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(gradient: LinearGradient(colors: colors)),
          child: Row(children: [
            CircleAvatar(child: Icon(icon)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ])),
            const Icon(Icons.chevron_left),
          ]),
        ),
      ),
    );
  }
}
class RepositoryCategoryPage extends StatefulWidget {
  const RepositoryCategoryPage({super.key,required this.kind,this.tvMode=false});final RepositoryKind kind; final bool tvMode;
  @override State<RepositoryCategoryPage> createState()=>_RepositoryCategoryPageState();
}
class _RepositoryCategoryPageState extends State<RepositoryCategoryPage> {
  List<RepositorySource> sources=[];
  final Map<String,List<RepoItem>> items={};
  final Map<String,String> errors={};
  final Map<String,int> _nextSkip={};
  final Map<String,int> _visibleCounts={};
  final Set<String> _hiddenItems=<String>{};
  final ScrollController _scroll=ScrollController();
  final TextEditingController _search=TextEditingController();
  String _query='';
  String _sourceQuery='';
  final Map<String,DateTime> _lastChecked=<String,DateTime>{};
  final Set<String> _favorites=<String>{};
  final Set<String> _watchlist=<String>{};
  final Map<String,int> _ratings=<String,int>{};
  final List<String> _searchHistory=<String>[];
  String _sortMode='source';
  bool _favoritesOnly=false;
  Timer? _searchDebounce;
  final Set<String> _refreshingSources=<String>{};
  String _category='الكل';
  StreamSubscription<QuerySnapshot<Map<String,dynamic>>>? _sourceSub;
  bool loading=true,_loadingMore=false;
  String get title=>widget.kind==RepositoryKind.movies?'مستودعات الأفلام والمسلسلات':'مستودعات المانجا';

  @override void initState(){super.initState();_scroll.addListener(_onScroll);_loadHidden();_loadPersonalLibrary();_load();}
  Future<void> _loadPersonalLibrary() async {
    final p=await SharedPreferences.getInstance();
    if(!mounted)return;
    setState((){
      _favorites.addAll(p.getStringList('loveverse_repo_favorites_v1')??const <String>[]);
      _watchlist.addAll(p.getStringList('loveverse_repo_watchlist_v1')??const <String>[]);
      _searchHistory.addAll(p.getStringList('loveverse_repo_search_history_v1')??const <String>[]);
      final raw=p.getString('loveverse_repo_ratings_v1');
      if(raw!=null){try{final m=jsonDecode(raw);if(m is Map){for(final e in m.entries){final n=e.value;if(n is num)_ratings[e.key]=n.toInt();}}}catch(_){}}
    });
  }
  Future<void> _persistPersonalLibrary() async {
    final p=await SharedPreferences.getInstance();
    await p.setStringList('loveverse_repo_favorites_v1',_favorites.toList());
    await p.setStringList('loveverse_repo_watchlist_v1',_watchlist.toList());
    await p.setStringList('loveverse_repo_search_history_v1',_searchHistory.take(30).toList());
    await p.setString('loveverse_repo_ratings_v1',jsonEncode(_ratings));
  }
  Future<void> _togglePersonal(Set<String> target,String key,String storage) async {
    setState(()=>target.contains(key)?target.remove(key):target.add(key));
    await _persistPersonalLibrary();
  }
  Future<void> _searchRemoteCatalogs() async {
    final term=_query.trim();
    if(term.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('اكتب اسم فيلم أو مسلسل أولاً.')));return;}
    var searched=0,failed=0;
    for(final source in sources){
      if(!mounted)return;
      try{
        final result=await RepositoryStore.fetch(source,searchQuery:term);
        if(result.isNotEmpty){setState(()=>items[source.id]=_groupSeriesEpisodes(result));searched++;}
      }catch(_){failed++;}
    }
    if(!mounted)return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('اكتمل البحث داخل الكتالوجات: $searched مستودع أعاد نتائج${failed>0?' • تعذر فحص $failed':''}.')));
  }

  Future<void> _addPresetRepositories() async {
    if(widget.kind!=RepositoryKind.movies)return;
    await _refreshSources(RepositoryStore.builtInSources(widget.kind));
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content:Text('تم فحص كتالوجات المكتبة المفتوحة. فهارس CloudStream تعرض بيانات الإضافات فقط؛ تشغيل ملفات cs3 يحتاج محركاً متوافقاً.')));
  }

  Future<void> _recordSearch(String value) async {
    final v=value.trim();if(v.length<2)return;
    _searchHistory.remove(v);_searchHistory.insert(0,v);
    await _persistPersonalLibrary();
  }
  Future<void> _showPersonalLibrary() async {
    final fav=_favorites.toList(),later=_watchlist.toList(),history=_searchHistory.toList();
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(sheet)=>Directionality(
      textDirection:TextDirection.rtl,child:SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:Column(
        mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('مكتبتي الشخصية',style:TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
          const SizedBox(height:8),
          Text('المفضلة: ${fav.length} • شاهد لاحقاً: ${later.length} • عمليات البحث: ${history.length}'),
          const Divider(),
          const Text('آخر عمليات البحث',style:TextStyle(fontWeight:FontWeight.bold)),
          if(history.isEmpty)const Text('لا يوجد سجل بحث بعد'),
          ...history.take(8).map((q)=>ListTile(dense:true,leading:const Icon(Icons.history),title:Text(q),onTap:(){Navigator.pop(sheet);_search.text=q;setState(()=>_query=q);})),
          Align(alignment:Alignment.centerLeft,child:TextButton(onPressed:()async{_searchHistory.clear();await _persistPersonalLibrary();if(sheet.mounted)Navigator.pop(sheet);if(mounted)setState((){});},child:const Text('مسح سجل البحث'))),
        ],
      )))));
  }
  Future<void> _loadHidden() async { final p=await SharedPreferences.getInstance(); if(mounted)setState(()=>_hiddenItems.addAll(p.getStringList('loveverse_hidden_repo_items_v1')??const <String>[])); }
  String _itemKey(RepoItem e)=>'${e.title}|${e.pageUrl}|${e.streamUrl}|${e.streamApiUrl}';
  Future<void> _hideItem(RepoItem e) async { _hiddenItems.add(_itemKey(e)); final p=await SharedPreferences.getInstance(); await p.setStringList('loveverse_hidden_repo_items_v1',_hiddenItems.toList()); if(mounted)setState((){}); }
  @override void dispose(){_sourceSub?.cancel();_scroll.dispose();_searchDebounce?.cancel();_search.dispose();super.dispose();}
  void _onScroll(){
    if(!_loadingMore&&_scroll.hasClients&&
      _scroll.position.maxScrollExtent-_scroll.position.pixels<520){_loadMore();}
  }

  Future<void> _loadMore() async {
    if(_loadingMore)return;
    _loadingMore=true;
    if(mounted)setState((){});
    try{
      for(final source in sources){
        final all=items[source.id]??const <RepoItem>[];
        final shown=_visibleCounts[source.id]??20;
        if(shown<all.length)_visibleCounts[source.id]=(shown+20).clamp(0,all.length);
      }
      if(mounted)setState((){});
      final pending=sources.where((s)=>_nextSkip.containsKey(s.id)).toList();
      for(final source in pending){
        final skip=_nextSkip[source.id]??20;
        final more=await RepositoryStore.fetch(source,skip:skip);
        if(!mounted)return;
        if(more.isEmpty){_nextSkip.remove(source.id);continue;}
        final old=items[source.id]??const <RepoItem>[];
        final seen=old.map((e)=>'${e.title}|${e.poster}|${e.streamApiUrl}').toSet();
        final unique=more.where((e)=>seen.add('${e.title}|${e.poster}|${e.streamApiUrl}')).toList();
        if(unique.isEmpty){_nextSkip.remove(source.id);}
        else{
          setState(()=>items[source.id]=_groupSeriesEpisodes([...old,...unique]));
          _visibleCounts[source.id]=(_visibleCounts[source.id]??20)+unique.length;
          _nextSkip[source.id]=skip+20;
        }
      }
    }catch(_){}
    finally{_loadingMore=false;if(mounted)setState((){});}
  }

  Future<void> _load() async {
    try{
      final builtIns=RepositoryStore.builtInSources(widget.kind);
      // Starter catalogs work without account creation or Firestore.
      if(FirebaseAuth.instance.currentUser==null){
        if(mounted)setState(()=>sources=builtIns);
        if(mounted)setState(()=>loading=false);
        _refreshSources(builtIns);
        return;
      }
      await RepositoryStore.migrateLegacyIfNeeded();
      await _sourceSub?.cancel();
      _sourceSub=RepositoryStore.watch(widget.kind).listen((snapshot){
        final shared=snapshot.docs.map((d)=>RepositorySource.fromMap(d.data())).toList();
        final next=<RepositorySource>[
          ...builtIns,
          ...shared.where((source)=>!builtIns.any((builtin)=>builtin.url==source.url)),
        ]..sort((a,b)=>a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final previousIds=sources.map((s)=>s.id).toSet();
        if(mounted)setState(()=>sources=next);
        if(loading&&mounted)setState(()=>loading=false);
        final pending=next.where((source)=>!previousIds.contains(source.id)||!items.containsKey(source.id)).toList();
        _refreshSources(pending);
        final current=next.map((s)=>s.id).toSet();
        items.removeWhere((id,_)=>!current.contains(id));
        errors.removeWhere((id,_)=>!current.contains(id));
      },onError:(Object error){
        if(mounted)setState(()=>errors['shared']='تعذر تحميل المستودعات المشتركة: $error');
      });
    }catch(error){
      if(mounted)setState((){loading=false;errors['shared']='تعذر الاتصال بالمستودعات المشتركة: $error';});
    }
  }

  Future<void> _add() async {
    final name=TextEditingController(),url=TextEditingController();
    final ok=await showDialog<bool>(context:context,builder:(c)=>Directionality(
      textDirection:TextDirection.rtl,child:AlertDialog(
        title:const Text('إضافة مستودع مشترك'),
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          TextField(controller:name,decoration:const InputDecoration(labelText:'اسم المستودع')),
          TextField(controller:url,decoration:const InputDecoration(labelText:'رابط JSON أو M3U أو Harbor أو فهرس مانجا'),keyboardType:TextInputType.url),
        ]),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),
          FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('إضافة للجميع')),
        ],
      )));
    if(ok!=true)return;
    if(name.text.trim().isEmpty||!_httpUrl(url.text)){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('أدخل اسماً ورابط HTTP صحيحاً')));
      return;
    }
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null)return;
    final source=RepositorySource(
      id:'${uid}_${DateTime.now().microsecondsSinceEpoch}',
      name:name.text.trim(),url:url.text.trim(),kind:widget.kind,ownerUid:uid);
    try{
      await RepositoryStore.add(source);
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content:Text('انضاف المستودع للمكتبة المشتركة، وراح يظهر لباقي الأعضاء.')));
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('تعذرت إضافة المستودع: $error')));
    }
  }

  Future<void> _refreshSources(List<RepositorySource> pending) async {
    for(final source in pending){if(!mounted)return;await _refresh(source);}
  }

  Future<void> _refresh(RepositorySource source) async {
    if(!_refreshingSources.add(source.id))return;
    try{
      final result=await RepositoryStore.fetch(source);
      _lastChecked[source.id]=DateTime.now();
      if(mounted)setState((){
        items[source.id]=_groupSeriesEpisodes(result);
        _visibleCounts[source.id]=result.length<20?result.length:20;
        errors.remove(source.id);
        if(result.any((x)=>x.streamApiUrl.isNotEmpty))_nextSkip[source.id]=20;
        else if(result.length>=40)_nextSkip[source.id]=40;
        else _nextSkip.remove(source.id);
      });
    }catch(error){
      _lastChecked[source.id]=DateTime.now();
      if(mounted)setState(()=>errors[source.id]=error.toString());
    }finally{_refreshingSources.remove(source.id);}
  }

  Future<void> _showSourceDetails(RepositorySource source) async {
    final list=items[source.id]??const <RepoItem>[];
    final error=errors[source.id];
    final last=_lastChecked[source.id];
    final movies=list.where((e)=>e.mediaType=='movie').length;
    final series=list.where((e)=>e.mediaType=='series').length;
    final anime=list.where((e)=>_repoCategoryMatches(e,'أنمي')).length;
    await showModalBottomSheet<void>(
      context:context,
      isScrollControlled:true,
      builder:(sheet)=>Directionality(
        textDirection:TextDirection.rtl,
        child:SafeArea(child:Padding(
          padding:const EdgeInsets.all(20),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[
              const CircleAvatar(child:Icon(Icons.dns_outlined)),
              const SizedBox(width:12),
              Expanded(child:Text(source.name,style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold))),
              IconButton(onPressed:()=>Navigator.pop(sheet),icon:const Icon(Icons.close)),
            ]),
            const SizedBox(height:12),
            Text(source.url,style:const TextStyle(fontSize:12,color:Colors.white60)),
            const SizedBox(height:14),
            Wrap(spacing:8,runSpacing:8,children:[
              Chip(avatar:const Icon(Icons.video_library_outlined,size:17),label:Text('${list.length} عنصر')),
              Chip(avatar:const Icon(Icons.movie_outlined,size:17),label:Text('$movies فيلم')),
              Chip(avatar:const Icon(Icons.tv_outlined,size:17),label:Text('$series مسلسل')),
              Chip(avatar:const Icon(Icons.animation_outlined,size:17),label:Text('$anime أنمي')),
            ]),
            ListTile(
              contentPadding:EdgeInsets.zero,
              leading:Icon(error==null?Icons.check_circle_outline:Icons.error_outline,color:error==null?Colors.greenAccent:Colors.orangeAccent),
              title:Text(error==null?'آخر فحص ناجح':'آخر فحص واجه مشكلة'),
              subtitle:Text(last==null?'لم يُسجل فحص بعد':last.toLocal().toString()),
            ),
            if(error!=null)Text(error,style:const TextStyle(color:Colors.orangeAccent)),
            Row(children:[
              Expanded(child:OutlinedButton.icon(onPressed:()async{await Clipboard.setData(ClipboardData(text:source.url));if(sheet.mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم نسخ رابط المستودع')));},icon:const Icon(Icons.copy),label:const Text('نسخ الرابط'))),
              const SizedBox(width:8),
              Expanded(child:FilledButton.icon(onPressed:(){Navigator.pop(sheet);_refresh(source);},icon:const Icon(Icons.refresh),label:const Text('فحص الآن'))),
            ]),
          ]),
        )),
      ),
    );
  }

  Future<void> _delete(RepositorySource source) async {
    try{
      await RepositoryStore.delete(source);
    }catch(error){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('الحذف متاح لصاحب المستودع أو الإدارة فقط: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final allItems=items.values.expand((x)=>x).toList();
    final query=_normalizeRepoSearch(_query);
    final sourceQuery=_normalizeRepoSearch(_sourceQuery);
    final filteredSources=sources.where((s)=>_normalizeRepoSearch(s.name+' '+s.url).contains(sourceQuery)).toList();
    final totalItems=allItems.length;
    final healthySources=sources.where((s)=>!errors.containsKey(s.id)&&items.containsKey(s.id)).length;
    final categories=widget.kind==RepositoryKind.movies?_movieSections:<String>['الكل',...allItems.map((e)=>e.category).where((e)=>e.isNotEmpty).toSet()];
    return Directionality(
      textDirection:TextDirection.rtl,
      child:Scaffold(
        appBar:AppBar(title:Text(title),actions:[
          IconButton(onPressed:_add,icon:const Icon(Icons.add_link)),
          if(widget.kind==RepositoryKind.movies)IconButton(tooltip:'فحص مصادر المكتبة المفتوحة',onPressed:_addPresetRepositories,icon:const Icon(Icons.library_add)),
          IconButton(tooltip:'مكتبتي الشخصية',onPressed:_showPersonalLibrary,icon:const Icon(Icons.bookmarks_outlined)),
          IconButton(onPressed:()=>sources.forEach(_refresh),icon:const Icon(Icons.refresh)),
        ]),
        floatingActionButton:FloatingActionButton.extended(
          onPressed:_add,icon:const Icon(Icons.add),label:const Text('إضافة مستودع للجميع')),
        body:loading
          ? const Center(child:CircularProgressIndicator())
          : sources.isEmpty
            ? Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(
                mainAxisSize:MainAxisSize.min,children:[
                  const Icon(Icons.dns_outlined,size:54,color:_repoAccent),
                  const SizedBox(height:12),
                  const Text('ماكو مستودعات مشتركة بعد. أضف رابطاً حتى يظهر عند كل الأعضاء.'),
                  const SizedBox(height:12),
                  FilledButton.icon(onPressed:_add,icon:const Icon(Icons.add_link),label:const Text('إضافة مستودع')),
                ])))
            : ListView(
                controller:_scroll,padding:const EdgeInsets.all(12),
                children:[
                  Card(color:const Color(0xFF211C38),child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
                    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      const Text('مركز المستودعات',style:TextStyle(fontWeight:FontWeight.bold,fontSize:17)),
                      Text('${sources.length} مستودع • $totalItems عنصر محمّل',style:const TextStyle(color:Colors.white60,fontSize:12)),
                    ])),
                    Column(children:[Text('$healthySources',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold,color:Colors.greenAccent)),const Text('جاهز',style:TextStyle(fontSize:11,color:Colors.white60))]),
                  ]))),
                  TextField(onChanged:(value)=>setState(()=>_sourceQuery=value.trim()),decoration:const InputDecoration(prefixIcon:Icon(Icons.dns_outlined),hintText:'ابحث باسم المستودع أو رابطه')),
                  const SizedBox(height:8),
                  TextField(controller:_search,onChanged:(value){_searchDebounce?.cancel();_searchDebounce=Timer(const Duration(milliseconds:250),(){if(mounted){setState(()=>_query=value.trim().toLowerCase());_recordSearch(value);}});},decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'ابحث عن فيلم أو مسلسل أو أنمي',suffixIcon:IconButton(tooltip:'بحث داخل كتالوجات الإضافات',onPressed:_searchRemoteCatalogs,icon:const Icon(Icons.travel_explore)))),
                  if(widget.kind==RepositoryKind.movies)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Wrap(spacing:6,runSpacing:5,children:categories.map((c)=>ChoiceChip(label:Text(c),selected:_category==c,onSelected:(_)=>setState(()=>_category=c))).toList())),
                  Wrap(spacing:8,runSpacing:6,children:[
                    FilterChip(label:const Text('المفضلة فقط'),selected:_favoritesOnly,onSelected:(v)=>setState(()=>_favoritesOnly=v),avatar:const Icon(Icons.favorite,size:16)),
                    ChoiceChip(label:const Text('ترتيب المستودعات'),selected:_sortMode=='source',onSelected:(_)=>setState(()=>_sortMode='source')),
                    ChoiceChip(label:const Text('الأعلى تقييماً'),selected:_sortMode=='rating',onSelected:(_)=>setState(()=>_sortMode='rating')),
                    ChoiceChip(label:const Text('أبجدياً'),selected:_sortMode=='alpha',onSelected:(_)=>setState(()=>_sortMode='alpha')),
                  ]),
                  if(errors.containsKey('shared'))Padding(
                    padding:const EdgeInsets.all(8),child:Text(errors['shared']!,style:const TextStyle(color:Colors.orangeAccent))),
                  ...filteredSources.map((source){
                    final list=items[source.id]??const <RepoItem>[];
                    final visible=(_visibleCounts[source.id]??20).clamp(0,list.length);
                    final queryItems=list.where((e)=>!_hiddenItems.contains(_itemKey(e))&&_repoMatches(e,query)&&_repoCategoryMatches(e,_category)&&(!_favoritesOnly||_favorites.contains(_itemKey(e)))).toList();
                    if(_sortMode=='rating')queryItems.sort((a,b)=>(_ratings[_itemKey(b)]??0).compareTo(_ratings[_itemKey(a)]??0));
                    if(_sortMode=='alpha')queryItems.sort((a,b)=>a.title.toLowerCase().compareTo(b.title.toLowerCase()));
                    final displayItems=queryItems.take(visible).toList(growable:false);
                    final mangaItems=list.where((e)=>_repoMatches(e,query)).take(visible).toList(growable:false);
                    final error=errors[source.id];
                    return Card(
                      child:ExpansionTile(
                        initiallyExpanded:true,
                        leading:CircleAvatar(backgroundColor:error==null?const Color(0xFF284B43):const Color(0xFF553B35),child:Icon(error==null?Icons.dns:Icons.warning_amber_rounded,color:error==null?Colors.greenAccent:Colors.orangeAccent)),
                        title:Text(source.name,style:const TextStyle(fontWeight:FontWeight.bold)),
                        subtitle:Text(error??'${list.length} عنصر • ${_refreshingSources.contains(source.id)?'جاري الفحص':'اضغط لاستعراض المحتوى'}',maxLines:1,overflow:TextOverflow.ellipsis),
                        children:[
                          Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
                            Expanded(child:Text(source.url,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white54))),
                            IconButton(tooltip:'تفاصيل المستودع',onPressed:()=>_showSourceDetails(source),icon:const Icon(Icons.info_outline)),
                            IconButton(tooltip:'فحص المستودع',onPressed:()=>_refresh(source),icon:_refreshingSources.contains(source.id)?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.refresh)),
                            if(source.ownerUid==FirebaseAuth.instance.currentUser?.uid||
                              FirebaseAuth.instance.currentUser?.email?.toLowerCase()=='husinalzerjaoe@gmail.com')
                              IconButton(onPressed:()=>_delete(source),icon:const Icon(Icons.delete_outline)),
                          ])),
                          if(error!=null)Padding(padding:const EdgeInsets.all(10),child:Text(error,style:const TextStyle(color:Colors.orangeAccent))),
                          if(list.isEmpty&&error==null)const Padding(
                            padding:EdgeInsets.all(18),child:Center(child:CircularProgressIndicator())),
                          if(widget.kind==RepositoryKind.movies)
                            GridView.builder(
                              shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
                              padding:const EdgeInsets.fromLTRB(10,4,10,14),
                              itemCount:displayItems.length,
                              gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount:2,childAspectRatio:.57,crossAxisSpacing:12,mainAxisSpacing:14),
                              itemBuilder:(context,index){
                                final item=displayItems[index];
                                final key=_itemKey(item);
                                return Card(clipBehavior:Clip.antiAlias,color:const Color(0xFF211C38),child:InkWell(
                                  onTap:()async{
                                    await showModalBottomSheet<void>(context:context,showDragHandle:true,builder:(sheet)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:Wrap(children:[
                                      ListTile(title:Text(item.title,style:const TextStyle(fontWeight:FontWeight.bold))),
                                      ListTile(leading:Icon(_favorites.contains(key)?Icons.favorite:Icons.favorite_border),title:Text(_favorites.contains(key)?'إزالة من المفضلة':'إضافة للمفضلة'),onTap:(){Navigator.pop(sheet);_togglePersonal(_favorites,key,'favorites');}),
                                      ListTile(leading:Icon(_watchlist.contains(key)?Icons.bookmark:Icons.bookmark_add_outlined),title:Text(_watchlist.contains(key)?'إزالة من شاهد لاحقاً':'إضافة إلى شاهد لاحقاً'),onTap:(){Navigator.pop(sheet);_togglePersonal(_watchlist,key,'watchlist');}),
                                      ListTile(leading:const Icon(Icons.star_rate),title:const Text('قيّم هذا العمل'),subtitle:Row(children:List.generate(5,(i)=>IconButton(onPressed:(){setState(()=>_ratings[key]=i+1);_persistPersonalLibrary();Navigator.pop(sheet);},icon:Icon(Icons.star,color:i<(_ratings[key]??0)?Colors.amber:Colors.white38))))),
                                      ListTile(leading:const Icon(Icons.info_outline),title:const Text('التفاصيل والتشغيل'),onTap:(){Navigator.pop(sheet);Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMoviePage(item:item,tvMode:widget.tvMode)));}),
                                    ]))));
                                  },
                                  child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                                    Expanded(child:Stack(fit:StackFit.expand,children:[
                                      item.poster.startsWith('http')
                                        ? Image.network(item.poster,cacheWidth:480,fit:BoxFit.cover,
                                            errorBuilder:(_,__,___)=>const ColoredBox(color:Color(0xFF302747),child:Icon(Icons.movie,size:46,color:_repoAccent)))
                                        : const ColoredBox(color:Color(0xFF302747),child:Icon(Icons.movie,size:46,color:_repoAccent)),
                                      Positioned(top:6,left:6,child:Material(color:Colors.black87,shape:const CircleBorder(),child:IconButton(
                                        visualDensity:VisualDensity.compact,iconSize:19,
                                        onPressed:()=>_togglePersonal(_favorites,key,'favorites'),
                                        icon:Icon(_favorites.contains(key)?Icons.favorite:Icons.favorite_border,color:_favorites.contains(key)?Colors.pinkAccent:Colors.white),
                                      ))),
                                      Positioned(top:6,right:6,child:Material(color:Colors.black87,shape:const CircleBorder(),child:IconButton(
                                        visualDensity:VisualDensity.compact,iconSize:19,
                                        onPressed:()=>_togglePersonal(_watchlist,key,'watchlist'),
                                        icon:Icon(_watchlist.contains(key)?Icons.bookmark:Icons.bookmark_add_outlined,color:_watchlist.contains(key)?Colors.amber:Colors.white),
                                      ))),
                                      Positioned(bottom:8,left:8,child:Container(
                                        padding:const EdgeInsets.all(7),decoration:BoxDecoration(color:Colors.black87,borderRadius:BorderRadius.circular(30)),
                                        child:const Icon(Icons.play_arrow,color:Colors.white,size:20))),
                                    ])),
                                    Padding(padding:const EdgeInsets.fromLTRB(9,8,9,10),child:Column(
                                      crossAxisAlignment:CrossAxisAlignment.start,children:[
                                        Row(children:[Expanded(child:Text(item.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:14))),PopupMenuButton<String>(tooltip:'إدارة العنوان',onSelected:(v){if(v=='hide')_hideItem(item);},itemBuilder:(_)=>const [PopupMenuItem(value:'hide',child:Text('إخفاء هذا العنوان من مكتبتي'))])]),
                                        if((_ratings[key]??0)>0)Padding(padding:const EdgeInsets.only(top:3),child:Text('تقييمك: ${'★'*(_ratings[key]??0)}',style:const TextStyle(color:Colors.amber,fontSize:11))),
                                        if(item.description.isNotEmpty)Padding(padding:const EdgeInsets.only(top:4),
                                          child:Text(item.description,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white60))),
                                      ])),
                                  ])));
                              },
                            )
                          else
                            ...mangaItems.map((item)=>ListTile(
                              leading:item.poster.startsWith('http')
                                ?Image.network(item.poster,width:55,height:72,cacheWidth:180,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Icon(Icons.menu_book))
                                :const Icon(Icons.menu_book),
                              title:Text(item.title),subtitle:Text(item.description,maxLines:2,overflow:TextOverflow.ellipsis),
                              onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMangaPage(item:item))),
                            )),
                          if(_loadingMore)const Padding(padding:EdgeInsets.all(12),child:Center(
                            child:SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2)))),
                        ],
                      ),
                    );
                  }),
                ],
              ),
      ),
    );
  }
}
class RepositoryMoviePage extends StatefulWidget {
  const RepositoryMoviePage({super.key,required this.item,this.tvMode=false});
  final RepoItem item; final bool tvMode;
  @override State<RepositoryMoviePage> createState()=>_RepositoryMoviePageState();
}
class _RepositoryMoviePageState extends State<RepositoryMoviePage> {
  bool loading=false,episodesLoading=false;
  List<Map<String,dynamic>> streams=[];
  List<RepoChapter> episodes=[];
  List<RepoItem> providerTitles=[];
  String? error;
  bool get _isAnime3rbExtension => widget.item.mediaType=='cloudstream-extension' && Anime3rbAdapter.matchesPlugin(widget.item.title);
  bool get _isAnime3rbTitle => widget.item.mediaType=='anime3rb-title';
  @override void initState(){super.initState();if(_isAnime3rbExtension)_loadAnime3rbHome();else if(_isAnime3rbTitle)_loadAnime3rbEpisodes();else if(widget.item.chapters.isEmpty&&widget.item.streamApiUrl.isNotEmpty&&widget.item.pageUrl.isNotEmpty)_loadEpisodes();}

  Future<void> _loadAnime3rbHome() async {
    setState(()=>episodesLoading=true);
    try {
      final uri=Uri.parse(Anime3rbAdapter.site);
      final response=await http.get(uri,headers:const {
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent
      }).timeout(const Duration(seconds:25));
      if(response.statusCode<200||response.statusCode>=400) throw Exception('HTTP ${response.statusCode}');
      final found=Anime3rbAdapter.parseHome(utf8.decode(response.bodyBytes,allowMalformed:true),uri);
      if(found.isEmpty) throw Exception('الموقع لم يُرجع بطاقات أنمي قابلة للقراءة.');
      if(mounted)setState(()=>providerTitles=found.map((x)=>RepoItem(
        title:x.title,kind:RepositoryKind.movies,poster:x.poster,
        description:x.latestEpisode,pageUrl:x.url,mediaType:'anime3rb-title',
        category:'أنمي',language:'ar')).toList());
    } catch(e) { if(mounted)setState(()=>error='تعذر تحميل أنميات Anime3rb: $e'); }
    finally { if(mounted)setState(()=>episodesLoading=false); }
  }

  Future<void> _loadAnime3rbEpisodes() async {
    if(!_httpUrl(widget.item.pageUrl)) return;
    setState(()=>episodesLoading=true);
    try {
      final uri=Uri.parse(widget.item.pageUrl);
      final response=await http.get(uri,headers:const {
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent
      }).timeout(const Duration(seconds:25));
      if(response.statusCode<200||response.statusCode>=400) throw Exception('HTTP ${response.statusCode}');
      final found=Anime3rbAdapter.parseEpisodes(utf8.decode(response.bodyBytes,allowMalformed:true),uri);
      if(found.isEmpty) throw Exception('لم نعثر على حلقات قابلة للقراءة في صفحة هذا الأنمي.');
      if(mounted)setState(()=>episodes=found.map((x)=>RepoChapter(x.title,x.url)).toList());
    } catch(e) { if(mounted)setState(()=>error='تعذر تحميل الحلقات: $e'); }
    finally { if(mounted)setState(()=>episodesLoading=false); }
  }

  Future<void> _playAnime3rbEpisode(RepoChapter episode) async {
    if(!_httpUrl(episode.url)) return;
    setState(()=>loading=true);
    try {
      final episodeUri=Uri.parse(episode.url);
      final page=await http.get(episodeUri,headers:const {
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent
      }).timeout(const Duration(seconds:25));
      if(page.statusCode<200||page.statusCode>=400) throw Exception('HTTP ${page.statusCode}');
      final playerUrl=Anime3rbAdapter.parsePlayerUrl(
        utf8.decode(page.bodyBytes,allowMalformed:true),episodeUri);
      if(playerUrl==null) throw Exception('صفحة الحلقة لم تعرض مشغّل فيديو معروفاً.');
      final playerUri=Uri.parse(playerUrl);
      final playerResponse=await http.get(playerUri,headers:{
        'Accept':'text/html,application/xhtml+xml',
        'User-Agent':Anime3rbAdapter.userAgent,
        'Referer':Anime3rbAdapter.site,
      }).timeout(const Duration(seconds:25));
      if(playerResponse.statusCode<200||playerResponse.statusCode>=400) throw Exception('HTTP ${playerResponse.statusCode}');
      final streams=Anime3rbAdapter.parsePlayerSources(
        utf8.decode(playerResponse.bodyBytes,allowMalformed:true),playerUri);
      if(streams.isEmpty) throw Exception('لم يعرض الموقع روابط مجانية قابلة للتشغيل لهذه الحلقة.');
      if(!mounted)return;
      final selected=await showModalBottomSheet<Anime3rbStream>(
        context:context,showDragHandle:true,
        builder:(sheet)=>Directionality(textDirection:TextDirection.rtl,
          child:SafeArea(child:ListView(shrinkWrap:true,children:[
            ListTile(title:Text(episode.title),subtitle:const Text('مصادر المشاهدة المتاحة')),
            ...streams.map((stream)=>ListTile(
              leading:const Icon(Icons.play_circle_outline),
              title:Text(stream.label),
              subtitle:Text(stream.quality>0?'جودة ${stream.quality}p':'مصدر متاح'),
              onTap:()=>Navigator.pop(sheet,stream),
            )),
          ]))));
      if(selected!=null&&mounted) {
        Navigator.push(context,MaterialPageRoute(builder:(_)=>
          UniversalMediaPlayerPage(
            initialUrl:selected.url,
            title:'${widget.item.title} • ${episode.title}',
            initialReferer:Anime3rbAdapter.playerReferer,
            initialUserAgent:Anime3rbAdapter.userAgent,
            allowAlternateEngine:true,
          )));
      }
    } catch(e) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content:Text('تعذر استخراج رابط الحلقة: $e')));
    } finally { if(mounted)setState(()=>loading=false); }
  }

  Future<void> _loadEpisodes() async {
    if(episodesLoading||widget.item.pageUrl.isEmpty)return;
    setState(()=>episodesLoading=true);
    try{
      final r=await http.get(Uri.parse(widget.item.pageUrl),headers:const {'Accept':'application/json','User-Agent':'LoveVerse-Stremio/1.0'}).timeout(const Duration(seconds:18));
      if(r.statusCode<200||r.statusCode>=300)throw Exception('HTTP ${r.statusCode}');
      final data=jsonDecode(utf8.decode(r.bodyBytes,allowMalformed:true));
      final meta=data is Map?(data['meta'] is Map?data['meta']:data):null;
      final raw=meta is Map?(meta['videos']??meta['episodes']):null;
      if(raw is List){
        final base=Uri.parse(widget.item.streamApiUrl);
        final found=<RepoChapter>[];
        for(final e in raw.whereType<Map>()){
          final id=(e['id']??'').toString();if(id.isEmpty)continue;
          final label=(e['title']??e['name']??'').toString();
          final season=(e['season']??'').toString(),number=(e['episode']??'').toString();
          final title=label.isNotEmpty?label:'${season.isEmpty?'':'الموسم $season • '}الحلقة $number';
          // Replace only the final stream ID path segment. Passing an already
          // percent-encoded ID through Uri.replace(path: ...) double-encodes
          // colons (for example %3A becomes %253A), so Stremio providers
          // cannot match episode IDs and return an empty streams list.
          final segments=base.pathSegments.toList();
          if(segments.isEmpty) continue;
          segments[segments.length-1]='$id.json';
          final endpoint=base.replace(pathSegments:segments).toString();
          found.add(RepoChapter(title,endpoint,streamApiUrl:endpoint));
        }
        if(mounted)setState(()=>episodes=found);
      }
    }catch(e){if(mounted)setState(()=>error='تعذر تحميل قائمة الحلقات: $e');}
    finally{if(mounted)setState(()=>episodesLoading=false);}
  }
  Future<void> _playEpisode(RepoChapter episode) async {
    final endpoint=episode.streamApiUrl.isNotEmpty?episode.streamApiUrl:episode.url;
    if(!_httpUrl(endpoint))return;
    try{
      setState(()=>loading=true);
      final r=await http.get(Uri.parse(endpoint),headers:const {'Accept':'application/json','User-Agent':'LoveVerse-Stremio/1.0'}).timeout(const Duration(seconds:20));
      if(r.statusCode<200||r.statusCode>=300)throw Exception('HTTP ${r.statusCode}');
      final data=jsonDecode(utf8.decode(r.bodyBytes,allowMalformed:true));
      final raw=data is Map?data['streams']:null;
      final found=raw is List?raw.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).where((e)=>_httpUrl(_resolvedStreamUrl(e))).toList():<Map<String,dynamic>>[];
      if(found.isEmpty)throw Exception('لم يعثر المستودع على رابط تشغيل لهذه الحلقة.');
      if(!mounted)return;
      final chosen=await showModalBottomSheet<Map<String,dynamic>>(context:context,showDragHandle:true,builder:(c)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:ListView(shrinkWrap:true,children:[ListTile(title:Text(episode.title),subtitle:const Text('اختَر سيرفر الحلقة')),...found.map((v){return ListTile(leading:const Icon(Icons.play_circle_outline),title:Text((v['name']??v['title']??v['description']??'سيرفر تشغيل').toString()),onTap:()=>Navigator.pop(c,v));})]))));
      if(chosen!=null&&mounted){
        final chosenUrl=_resolvedStreamUrl(chosen);
        final canSync=_syncable(chosenUrl);
        final mode=await showModalBottomSheet<String>(
          context:context,showDragHandle:true,
          builder:(c)=>Directionality(textDirection:TextDirection.rtl,
            child:SafeArea(child:Wrap(children:[
              ListTile(title:Text(episode.title),subtitle:const Text('اختَر طريقة المشاهدة')),
              ListTile(leading:const Icon(Icons.play_arrow),title:const Text('مشاهدة عادية'),subtitle:const Text('تشغيل الحلقة على جهازك فقط'),onTap:()=>Navigator.pop(c,'normal')),
              if(canSync&&!widget.tvMode)ListTile(leading:const Icon(Icons.groups),title:const Text('إنشاء غرفة متزامنة'),subtitle:const Text('شاهد الحلقة مع الآخرين بنفس الوقت'),onTap:()=>Navigator.pop(c,'sync')),
            ]))));
        if(!mounted||mode==null)return;
        if(mode=='sync'){
          Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(
            initialUrl:chosenUrl,initialName:'${widget.item.title} • ${episode.title}',
            cinemaMode:true,
            forceDirect:UniversalMediaLink.classify(chosenUrl)==MediaLinkKind.direct)));
        }else{
          _play(chosenUrl,headers:StremioStreamHeaders.fromStream(chosen));
        }
      }
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر تشغيل الحلقة: $e')));}
    finally{if(mounted)setState(()=>loading=false);}
  }
  Future<void> _play(String url,{String referer='',String userAgent='',Map<String,String> headers=const {}}) async {
    if(!_httpUrl(url))return;
    final mode=await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(c)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:Wrap(children:[
      const ListTile(title:Text('اختَر طريقة التشغيل')),
      ListTile(leading:const Icon(Icons.play_circle_outline),title:const Text('المشغّل الاعتيادي'),subtitle:const Text('تشغيل الفيديو داخل التطبيق'),onTap:()=>Navigator.pop(c,'normal')),
      ListTile(leading:const Icon(Icons.web),title:const Text('صفحة السيرفر'),subtitle:const Text('فتح صفحة الموقع داخل التطبيق'),onTap:()=>Navigator.pop(c,'server')),
      ListTile(leading:const Icon(Icons.open_in_browser),title:const Text('متصفح خارجي'),onTap:()=>Navigator.pop(c,'external')),
    ]))));
    if(!mounted||mode==null)return;
    if(mode=='external'){await launchUrl(Uri.parse(url),mode:LaunchMode.externalApplication);return;}
    Navigator.push(context,MaterialPageRoute(builder:(_)=>UniversalMediaPlayerPage(initialUrl:url,title:widget.item.title,forceWeb:mode=='server',initialReferer:referer,initialUserAgent:userAgent,initialHeaders:headers,allowAlternateEngine:true)));
  }
  bool _syncable(String url,{String ytId=''})=>ytId.trim().isNotEmpty||(_httpUrl(url)&&UniversalMediaLink.classify(url)!=MediaLinkKind.invalid);
  String _resolvedStreamUrl(Map<String,dynamic> s){final yt=(s['ytId']??'').toString().trim();if(yt.isNotEmpty)return 'https://www.youtube.com/watch?v=$yt';final primary=(s['url']??'').toString().trim(),external=(s['externalUrl']??'').toString().trim();if(_httpUrl(primary))return primary;if(_httpUrl(external))return external;return primary.isNotEmpty?primary:external;}
  Future<void> _loadStreams() async {
    if(widget.item.streamApiUrl.isEmpty) return;
    setState(()=>loading=true);
    try {
      final r=await http.get(Uri.parse(widget.item.streamApiUrl),headers:const {'Accept':'application/json','User-Agent':'LoveVerse-Stremio/1.0'}).timeout(const Duration(seconds:25));
      if(r.statusCode<200||r.statusCode>=300) throw Exception('HTTP ${r.statusCode}');
      final data=jsonDecode(utf8.decode(r.bodyBytes,allowMalformed:true));
      final raw=data is Map ? data['streams'] : null;
      if(raw is! List) throw Exception('الإضافة لم تُرجع قائمة روابط تشغيل.');
      final found=raw.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).where((e)=>
        _httpUrl(_resolvedStreamUrl(e))
      ).toList();
      if(found.isEmpty) throw Exception('لم تُرجع الإضافة روابط تشغيل مباشرة متوافقة.');
      if(mounted)setState(()=>streams=found);
    } catch(e) { if(mounted)setState(()=>error=e.toString()); }
    finally { if(mounted)setState(()=>loading=false); }
  }
  @override Widget build(BuildContext context) {
    final item=widget.item;
    final direct=item.streamUrl;
    return Directionality(textDirection:TextDirection.rtl,child:Scaffold(
      appBar:AppBar(title:Text(item.title)),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        if(item.poster.startsWith('http'))Image.network(item.poster,height:210,fit:BoxFit.cover),
        Text(item.title,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
        Text(item.description),
        if(item.mediaType=='cloudstream-extension'&&!_isAnime3rbExtension)Card(color:const Color(0xFF4A3822),child:Padding(padding:const EdgeInsets.all(12),child:Text('تم اكتشاف بيانات هذه الإضافة من مستودع CloudStream. هذا المزوّد لا يملك موائم استخراج مخصصاً بعد؛ لن نعرضه كسيرفر تشغيل وهمي.',style:const TextStyle(color:Colors.orangeAccent)))),
        if(_isAnime3rbExtension)const Card(child:Padding(padding:EdgeInsets.all(12),child:Text('موائم Anime3rb: قراءة قائمة الأنميات والحلقات واستخراج المصادر المجانية المتاحة.'))),
        if(episodesLoading)const Padding(padding:EdgeInsets.all(16),child:Center(child:CircularProgressIndicator())),

        if(providerTitles.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text('أنميات Anime3rb (${providerTitles.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
        ...providerTitles.map((title)=>Card(child:ListTile(
          leading:title.poster.startsWith('http')?Image.network(title.poster,width:48,height:64,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const Icon(Icons.animation)):const Icon(Icons.animation),
          title:Text(title.title),subtitle:Text(title.description.isEmpty?'فتح قائمة الحلقات':title.description),
          trailing:const Icon(Icons.chevron_left),
          onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMoviePage(item:title,tvMode:widget.tvMode))),
        ))),

        if(episodes.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Text('الحلقات (${episodes.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
        ...episodes.map((episode)=>Card(child:ListTile(leading:const Icon(Icons.play_circle_fill,color:_repoAccent),title:Text(episode.title),subtitle:const Text('تشغيل الحلقة'),trailing:const Icon(Icons.chevron_left),onTap:()=>_isAnime3rbTitle?_playAnime3rbEpisode(episode):_playEpisode(episode)))),
        ...item.chapters.map((c)=>ListTile(title:Text(c.title),onTap:()=>c.streamApiUrl.isNotEmpty?_playEpisode(c):_play(c.url))),
        if(item.streamApiUrl.isNotEmpty) FilledButton.icon(
          onPressed:loading?null:_loadStreams,
          icon:loading?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.play_arrow),
          label:Text(loading?'جاري جلب روابط التشغيل':'جلب روابط التشغيل من الإضافة'),
        ),
        if(error!=null) Text(error!,style:const TextStyle(color:Colors.orangeAccent)),
        ...streams.map((s) {
          final url=_resolvedStreamUrl(s),yt=(s['ytId']??'').toString();
          final label=(s['name']??s['title']??s['description']??'سيرفر تشغيل').toString();
          final syncable=_syncable(url,ytId:yt);
          return Card(child:Padding(padding:const EdgeInsets.symmetric(horizontal:8,vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            ListTile(title:Text(label),subtitle:Text(!syncable?'رابط سيرفر غير صالح':UniversalMediaLink.classify(url)==MediaLinkKind.direct?'رابط فيديو مباشر — مزامنة كاملة':'محوّل صفحة موقع — يتزامن إذا كشف مشغّل HTML5'),leading:const Icon(Icons.dns,color:_repoAccent)),
            Row(children:[
              Expanded(child:FilledButton.icon(onPressed:()=>_play(url),icon:const Icon(Icons.play_arrow),label:const Text('تشغيل'))),
              if(syncable&&!widget.tvMode)const SizedBox(width:8),
              if(syncable&&!widget.tvMode)Expanded(child:OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:url,initialName:item.title,cinemaMode:true,forceDirect:UniversalMediaLink.classify(url)==MediaLinkKind.direct))),icon:const Icon(Icons.groups),label:const Text('غرفة متزامنة'))),
            ]),
          ])));
        }),
        if(_httpUrl(direct))FilledButton.icon(onPressed:()=>_play(direct),icon:const Icon(Icons.play_arrow),label:const Text('مشاهدة داخل التطبيق')),
        if(_httpUrl(direct)&&_syncable(direct)&&!widget.tvMode)OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:direct,initialName:item.title,cinemaMode:true,forceDirect:UniversalMediaLink.classify(direct)==MediaLinkKind.direct))),icon:const Icon(Icons.groups),label:const Text('مشاهدة متزامنة')),
        if(direct.isEmpty && item.streamApiUrl.isEmpty)const Text('المستودع لم يوفّر رابط فيديو مباشر لهذا العنوان. افتح تفاصيل العمل أو اختر مزوّداً من روابط التشغيل.')
      ])
    ));
  }
}
class RepositoryMangaPage extends StatelessWidget {
  const RepositoryMangaPage({super.key,required this.item});final RepoItem item;
  Future<void> _loadChapters(BuildContext context) async {
    try {
      final source=RepositorySource(id:'detail',name:item.title,url:item.pageUrl,kind:RepositoryKind.manga);
      final found=await RepositoryStore.fetch(source);
      final detail=found.firstWhere((x)=>x.chapters.isNotEmpty,orElse:()=>found.first);
      if(!context.mounted) return;
      if(detail.chapters.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('الموقع لم يعرض روابط فصول قابلة للاستخراج.')));
        return;
      }
      Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMangaPage(item:RepoItem(
        title:item.title,kind:RepositoryKind.manga,poster:item.poster,description:item.description,
        pageUrl:item.pageUrl,chapters:detail.chapters))));
    } catch(e) {
      if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر استخراج الفصول: '+e.toString())));
    }
  }
  @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:Text(item.title)),body:ListView(padding:const EdgeInsets.all(16),children:[
    if(item.poster.startsWith('http'))Image.network(item.poster,height:180,fit:BoxFit.contain),
    Text(item.title,style:const TextStyle(fontSize:22,fontWeight:FontWeight.bold)),
    Text(item.description),
    if(item.chapters.isEmpty && _httpUrl(item.pageUrl))
      FilledButton.icon(onPressed:()=>_loadChapters(context),icon:const Icon(Icons.download),label:const Text('استخراج الفصول من صفحة المانجا')),
    if(item.chapters.isEmpty && !_httpUrl(item.pageUrl)) const Text('هذا العنصر لا يحتوي رابط تفاصيل أو فصول.'),
    ...item.chapters.map((ch)=>ListTile(title:Text(ch.title),leading:const Icon(Icons.menu_book),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>MangaReaderPage(manga:item.title,chapter:ch)))))
  ])));
}
class MangaReaderPage extends StatefulWidget {
  const MangaReaderPage({super.key,required this.manga,required this.chapter});final String manga;final RepoChapter chapter;
  @override State<MangaReaderPage> createState()=>_MangaReaderPageState();
}
class _MangaReaderPageState extends State<MangaReaderPage> {
  int page=0;String? room;List<String> pages=[];bool pagesLoading=false;
  @override void initState(){super.initState();pages=widget.chapter.pages;if(pages.isEmpty&&_httpUrl(widget.chapter.url))_loadPages();}
  Future<void> _loadPages() async {
    setState(()=>pagesLoading=true);
    try { final result=await RepositoryStore.fetchChapterPages(widget.chapter.url);if(mounted)setState(()=>pages=result); }
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر تحميل صور الفصل: '+e.toString())));}
    finally {if(mounted)setState(()=>pagesLoading=false);}
  }
  Future<void> _create() async {
    final currentPages=pages;if(currentPages.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('الفصل لا يحتوي روابط صور مباشرة للمزامنة.')));return;}
    final uid=FirebaseAuth.instance.currentUser?.uid;if(uid==null)return;
    try{final code=(100000+DateTime.now().microsecondsSinceEpoch%900000).toString();final ref=await FirebaseFirestore.instance.collection('mangaReadRooms').add({'hostUid':uid,'roomCode':code,'mangaTitle':widget.manga,'chapterTitle':widget.chapter.title,'pageIndex':page,'pageCount':currentPages.length,'members':[uid],'active':true,'createdAt':FieldValue.serverTimestamp(),'updatedAt':FieldValue.serverTimestamp()});if(!mounted)return;setState(()=>room=ref.id);await Clipboard.setData(ClipboardData(text:code));ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('غرفة القراءة '+code+' جاهزة وتم نسخ الرمز.')));}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر إنشاء الغرفة: '+e.toString())));}
  }
  Future<void> _join() async {
    final code=TextEditingController();final ok=await showDialog<bool>(context:context,builder:(c)=>Directionality(textDirection:TextDirection.rtl,child:AlertDialog(title:const Text('الانضمام لغرفة'),content:TextField(controller:code,maxLength:6,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'رمز الغرفة')),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('انضمام'))])));
    if(ok!=true||code.text.trim().length!=6)return;
    try{final q=await FirebaseFirestore.instance.collection('mangaReadRooms').where('roomCode',isEqualTo:code.text.trim()).where('active',isEqualTo:true).limit(1).get();if(q.docs.isEmpty)throw Exception('لم يتم العثور على الغرفة');final d=q.docs.first,data=d.data();if(data['mangaTitle']!=widget.manga||data['chapterTitle']!=widget.chapter.title)throw Exception('الغرفة لفصل مختلف');await d.reference.update({'members':FieldValue.arrayUnion([FirebaseAuth.instance.currentUser!.uid])});if(mounted)setState((){room=d.id;page=(data['pageIndex'] as num?)?.toInt()??0;});}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تعذر الانضمام: '+e.toString())));}
  }
  Future<void> _setPage(int n) async {final p=n.clamp(0,pages.length-1).toInt();setState(()=>page=p);if(room!=null)await FirebaseFirestore.instance.collection('mangaReadRooms').doc(room).update({'pageIndex':p,'updatedAt':FieldValue.serverTimestamp()});}
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.chapter.title),
          actions: [
            if (room == null)
              IconButton(onPressed: _create, icon: const Icon(Icons.group_add)),
            if (room == null)
              IconButton(onPressed: _join, icon: const Icon(Icons.login)),
          ],
        ),
        body: pages.isEmpty
            ? Center(
                child: pagesLoading
                    ? const CircularProgressIndicator()
                    : const Text(
                        'لا توجد صفحات صور قابلة للقراءة في هذا الفصل.',
                        textAlign: TextAlign.center,
                      ),
              )
            : Column(
                children: [
                  if (room != null)
                    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream: FirebaseFirestore.instance
                          .collection('mangaReadRooms')
                          .doc(room)
                          .snapshots(),
                      builder: (context, snapshot) {
                        final data = snapshot.data?.data();
                        if (data == null) return const SizedBox.shrink();
                        final remotePage =
                            (data['pageIndex'] as num?)?.toInt() ?? 0;
                        if (remotePage != page &&
                            remotePage >= 0 &&
                            remotePage < pages.length) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) setState(() => page = remotePage);
                          });
                        }
                        final members = data['members'] as List?;
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          color: Colors.deepPurple.withValues(alpha: .3),
                          child: Text(
                            'مزامنة مباشرة • ${members?.length ?? 1} قارئ',
                            textAlign: TextAlign.center,
                          ),
                        );
                      },
                    ),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      color: Colors.black,
                      child: PageView.builder(
                        itemCount: pages.length,
                        onPageChanged: _setPage,
                        itemBuilder: (context, index) {
                          return InteractiveViewer(
                            minScale: 1,
                            maxScale: 4,
                            child: SizedBox.expand(
                              child: Image.network(
                                pages[index],
                                width: double.infinity,
                                height: double.infinity,
                                fit: BoxFit.contain,
                                cacheWidth: 1200,
                                loadingBuilder: (context, child, progress) {
                                  if (progress == null) return child;
                                  return const Center(
                                    child: CircularProgressIndicator(),
                                  );
                                },
                                errorBuilder: (context, error, stackTrace) {
                                  return const Center(
                                    child: Text('تعذر تحميل الصفحة'),
                                  );
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: page > 0 ? () => _setPage(page - 1) : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                        Expanded(
                          child: Text(
                            'الصفحة ${page + 1} من ${pages.length}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        IconButton(
                          onPressed: page < pages.length - 1
                              ? () => _setPage(page + 1)
                              : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
