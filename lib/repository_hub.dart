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
import 'universal_media_player.dart';
import 'watch_party.dart';

enum RepositoryKind { movies, manga }
const _repoAccent = Color(0xFFB68CFF);
bool _httpUrl(String s) { final u=Uri.tryParse(s.trim()); return u!=null && (u.scheme=='http'||u.scheme=='https') && u.host.isNotEmpty; }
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
  const RepoChapter(this.title,this.url,{this.pages=const []});
  final String title,url; final List<String> pages;
}
class RepoItem {
  const RepoItem({required this.title,required this.kind,this.poster='',this.description='',this.pageUrl='',this.streamUrl='',this.streamApiUrl='',this.chapters=const [],this.category='غير مصنف'});
  final String title,poster,description,pageUrl,streamUrl,streamApiUrl,category; final RepositoryKind kind; final List<RepoChapter> chapters;
  factory RepoItem.fromMap(Map<String,dynamic> m,RepositoryKind kind){
    final meta=m['metadata'] is Map?Map<String,dynamic>.from(m['metadata'] as Map):<String,dynamic>{};
    final raw=m['chapters']??m['chapterList']??m['chapter_list']??m['episodes']??m['volumes']; final chapters=<RepoChapter>[];
    if(raw is List){for(var i=0;i<raw.length;i++){final e=raw[i];if(e is Map){final p=e['pages']??e['images']??e['pageUrls']??e['page_urls'];final chapterUrl=(e['url']??e['link']??e['href']??'').toString();chapters.add(RepoChapter((e['title']??e['name']??('الفصل '+(i+1).toString())).toString(),chapterUrl,pages:p is List?p.map((x)=>x is Map?(x['url']??x['src']??x['href']??'').toString():x.toString()).where(_httpUrl).toList():const []));}else if(e is String&&_httpUrl(e)){chapters.add(RepoChapter('الفصل '+(i+1).toString(),e));}}}
    return RepoItem(title:(m['title']??m['name']??meta['title']??'بدون عنوان').toString(),kind:kind,poster:(m['poster']??m['posterUrl']??m['cover']??m['coverUrl']??m['image']??meta['cover']??'').toString(),description:(m['description']??m['overview']??meta['description']??'').toString(),pageUrl:(m['pageUrl']??m['detailUrl']??m['url']??m['link']??'').toString(),streamUrl:(m['streamUrl']??m['videoUrl']??m['sourceUrl']??m['playUrl']??'').toString(),streamApiUrl:(m['streamApiUrl']??'').toString(),category:((m['category']??m['genre']??m['type']??m['group']??m['catalog']??'').toString().trim().isNotEmpty?(m['category']??m['genre']??m['type']??m['group']??m['catalog']).toString():_inferRepoCategory((m['title']??m['name']??meta['title']??'').toString()+' '+(m['description']??m['overview']??'').toString())),chapters:chapters);
  }
}
class RepositoryStore {
  static const key='loveverse_repositories_v1';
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

  static List<RepoItem> _parseHtml(String body, RepositorySource source) {
    final titleMatch=RegExp(r'<title[^>]*>(.*?)</title>',caseSensitive:false,dotAll:true).firstMatch(body);
    final pageTitle=titleMatch==null?'مانجا':_text(titleMatch.group(1)!);
    final images=_htmlImages(body,source.url);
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
    if(out.isNotEmpty) return out;
    throw Exception('تعذر فهم صفحة المستودع. جرّب رابط API أو رابط صفحة الفهرس/الفصل مباشرة.');
  }

  static List<RepoItem> _parseOpdsXml(String body, RepositorySource source) {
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
    return out;
  }

  static Future<List<RepoItem>> _fetchStremioCatalogs(String manifestBody, RepositorySource source,{int skip=0}) async {
    final manifest=jsonDecode(manifestBody);
    if(manifest is! Map || manifest['catalogs'] is! List) {
      throw Exception('ملف الإضافة لا يحتوي قائمة كتالوجات Stremio.');
    }
    final manifestUri=Uri.parse(source.url);
    final base=manifestUri.path.toLowerCase().endsWith('manifest.json')
        ? manifestUri.resolve('.')
        : manifestUri.resolve('manifest.json').resolve('.');
    final catalogs=(manifest['catalogs'] as List).whereType<Map>().toList();
    if(catalogs.isEmpty) throw Exception('الإضافة لا تحتوي كتالوجات.');
    final requests=catalogs.map((catalog) async {
      final type=(catalog['type']??'').toString();
      final id=(catalog['id']??'').toString();
      final catalogName=(catalog['name']??id).toString();
      if((type!='movie' && type!='series') || id.isEmpty) return <RepoItem>[];
      final endpoint=base.resolve('catalog/$type/$id.json').replace(queryParameters:{'skip':skip.toString()});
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
          final title=(m['name']??m['title']??'بدون عنوان').toString();
          final metaUrl=base.resolve('meta/$type/$metaId.json').toString();
          final streamUrl=base.resolve('stream/$type/$metaId.json').toString();
          return RepoItem(
            title:title,
            kind:RepositoryKind.movies,
            category:(catalogName+' '+type).toLowerCase().contains('anime')?'أنمي':(catalogName+' '+type).toLowerCase().contains('series')?'مسلسلات':'أفلام',
            poster:(m['poster']??m['posterShape']??'').toString(),
            description:(m['description']??m['year']??'').toString(),
            pageUrl:metaUrl,
            streamApiUrl:streamUrl,
          );
        }).toList();
      } catch (_) { return <RepoItem>[]; }
    }).toList();
    final groups=await Future.wait(requests);
    final out=groups.expand((x)=>x).toList();
    if(out.isEmpty) throw Exception('تم التعرف على إضافة Stremio، لكن لم تُرجع كتالوجاتها عناوين. قد تحتاج الإضافة إعداد مزوّداتها أولاً.');
    return out;
  }

  static Future<List<RepoItem>> fetch(RepositorySource source,{int skip=0}) async {
    if(!_httpUrl(source.url)) throw Exception('رابط غير صالح');
    var fetchUri=Uri.parse(source.url);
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
      return out;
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
    if(data is Map && data['resources'] is List && data['catalogs'] is List) {
      return _fetchStremioCatalogs(body,source,skip:skip);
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
        for(final e in list) {
          if(e is Map) {
            final m=Map<String,dynamic>.from(e);
            // OPDS 2 image/link objects.
            final imgs=m['images'];
            if(m['poster']==null && imgs is List && imgs.isNotEmpty && imgs.first is Map) {
              m['poster']=(imgs.first as Map)['href']??'';
            }
            final links=m['links'];
            if(m['chapters']==null && links is List) {
              m['chapters']=links.whereType<Map>().where((x)=>
                (x['rel']??'').toString().toLowerCase().contains('chapter') ||
                (x['title']??'').toString().toLowerCase().contains('chapter')).map((x)=> {
                  'title':x['title']??'فصل','url':_absolute(source.url,(x['href']??'').toString())
                }).toList();
            }
            out.add(RepoItem.fromMap(m,source.kind));
          }
        }
        if(out.isNotEmpty) return out;
      }
    }
    if(body.startsWith('<') && (body.contains('<feed') || body.contains('<entry'))) {
      try { return _parseOpdsXml(body,source); } catch (_) {}
    }
    if(body.startsWith('<') || RegExp(r'<(html|body|div|a|img)\b',caseSensitive:false).hasMatch(body)) {
      return _parseHtml(body,source);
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
    const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('التوافق التلقائي: JSON بصيغ متعددة، OPDS/Atom XML، وصفحات HTML التي تعرض روابط الفصول وصور الصفحات. المواقع التي تعتمد تطبيق JavaScript أو تسجيل دخول أو حماية خاصة قد تحتاج محوّلاً مخصصاً.',style:TextStyle(color:Colors.white70))))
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
  String _category='الكل';
  StreamSubscription<QuerySnapshot<Map<String,dynamic>>>? _sourceSub;
  bool loading=true,_loadingMore=false;
  String get title=>widget.kind==RepositoryKind.movies?'مستودعات الأفلام والمسلسلات':'مستودعات المانجا';

  @override void initState(){super.initState();_scroll.addListener(_onScroll);_loadHidden();_load();}
  Future<void> _loadHidden() async { final p=await SharedPreferences.getInstance(); if(mounted)setState(()=>_hiddenItems.addAll(p.getStringList('loveverse_hidden_repo_items_v1')??const <String>[])); }
  String _itemKey(RepoItem e)=>'${e.title}|${e.pageUrl}|${e.streamUrl}|${e.streamApiUrl}';
  Future<void> _hideItem(RepoItem e) async { _hiddenItems.add(_itemKey(e)); final p=await SharedPreferences.getInstance(); await p.setStringList('loveverse_hidden_repo_items_v1',_hiddenItems.toList()); if(mounted)setState((){}); }
  @override void dispose(){_sourceSub?.cancel();_scroll.dispose();_search.dispose();super.dispose();}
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
          setState(()=>items[source.id]=[...old,...unique]);
          _visibleCounts[source.id]=(_visibleCounts[source.id]??20)+unique.length;
          _nextSkip[source.id]=skip+20;
        }
      }
    }catch(_){}
    finally{_loadingMore=false;if(mounted)setState((){});}
  }

  Future<void> _load() async {
    try{
      await RepositoryStore.migrateLegacyIfNeeded();
      await _sourceSub?.cancel();
      _sourceSub=RepositoryStore.watch(widget.kind).listen((snapshot){
        final next=snapshot.docs.map((d)=>RepositorySource.fromMap(d.data())).toList()
          ..sort((a,b)=>a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final previousIds=sources.map((s)=>s.id).toSet();
        if(mounted)setState(()=>sources=next);
        if(loading&&mounted)setState(()=>loading=false);
        for(final source in next){
          if(!previousIds.contains(source.id)||!items.containsKey(source.id))_refresh(source);
        }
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
          TextField(controller:url,decoration:const InputDecoration(labelText:'رابط JSON أو M3U أو صفحة فهرس'),keyboardType:TextInputType.url),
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

  Future<void> _refresh(RepositorySource source) async {
    try{
      final result=await RepositoryStore.fetch(source);
      if(mounted)setState((){
        items[source.id]=result;
        _visibleCounts[source.id]=result.length<20?result.length:20;
        errors.remove(source.id);
        if(result.any((x)=>x.streamApiUrl.isNotEmpty))_nextSkip[source.id]=20;
        else _nextSkip.remove(source.id);
      });
    }catch(error){
      if(mounted)setState(()=>errors[source.id]=error.toString());
    }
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
    final query=_search.text.trim().toLowerCase();
    final categories=<String>{'الكل',...allItems.map((e)=>e.category).where((e)=>e.isNotEmpty)}.toList();
    return Directionality(
      textDirection:TextDirection.rtl,
      child:Scaffold(
        appBar:AppBar(title:Text(title),actions:[
          IconButton(onPressed:_add,icon:const Icon(Icons.add_link)),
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
                  TextField(controller:_search,onChanged:(_)=>setState((){}),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'ابحث عن فيلم أو مسلسل أو أنمي')),
                  if(widget.kind==RepositoryKind.movies)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Wrap(spacing:6,children:categories.map((c)=>ChoiceChip(label:Text(c),selected:_category==c,onSelected:(_)=>setState(()=>_category=c))).toList())),
                  if(errors.containsKey('shared'))Padding(
                    padding:const EdgeInsets.all(8),child:Text(errors['shared']!,style:const TextStyle(color:Colors.orangeAccent))),
                  ...sources.map((source){
                    final list=items[source.id]??const <RepoItem>[];
                    final visible=(_visibleCounts[source.id]??20).clamp(0,list.length);
                    final error=errors[source.id];
                    return Card(
                      child:ExpansionTile(
                        initiallyExpanded:true,
                        leading:const Icon(Icons.dns,color:_repoAccent),
                        title:Text(source.name),
                        subtitle:Text(error??'${list.length} عنصر • مشترك مع الأعضاء',maxLines:1,overflow:TextOverflow.ellipsis),
                        children:[
                          Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
                            Expanded(child:Text(source.url,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white54))),
                            IconButton(onPressed:()=>_refresh(source),icon:const Icon(Icons.refresh)),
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
                              itemCount:list.where((e)=>!_hiddenItems.contains(_itemKey(e))&&(query.isEmpty||e.title.toLowerCase().contains(query)||e.description.toLowerCase().contains(query))&&(_category=='الكل'||e.category==_category)).length,
                              gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount:2,childAspectRatio:.57,crossAxisSpacing:12,mainAxisSpacing:14),
                              itemBuilder:(context,index){
                                final visibleItems=list.where((e)=>!_hiddenItems.contains(_itemKey(e))&&(query.isEmpty||e.title.toLowerCase().contains(query)||e.description.toLowerCase().contains(query))&&(_category=='الكل'||e.category==_category)).toList();
                                final item=visibleItems[index];
                                return Card(clipBehavior:Clip.antiAlias,color:const Color(0xFF211C38),child:InkWell(
                                  onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMoviePage(item:item,tvMode:widget.tvMode))),
                                  child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                                    Expanded(child:Stack(fit:StackFit.expand,children:[
                                      item.poster.startsWith('http')
                                        ? Image.network(item.poster,cacheWidth:480,fit:BoxFit.cover,
                                            errorBuilder:(_,__,___)=>const ColoredBox(color:Color(0xFF302747),child:Icon(Icons.movie,size:46,color:_repoAccent)))
                                        : const ColoredBox(color:Color(0xFF302747),child:Icon(Icons.movie,size:46,color:_repoAccent)),
                                      Positioned(bottom:8,left:8,child:Container(
                                        padding:const EdgeInsets.all(7),decoration:BoxDecoration(color:Colors.black87,borderRadius:BorderRadius.circular(30)),
                                        child:const Icon(Icons.play_arrow,color:Colors.white,size:20))),
                                    ])),
                                    Padding(padding:const EdgeInsets.fromLTRB(9,8,9,10),child:Column(
                                      crossAxisAlignment:CrossAxisAlignment.start,children:[
                                        Row(children:[Expanded(child:Text(item.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:14))),PopupMenuButton<String>(tooltip:'إدارة العنوان',onSelected:(v){if(v=='hide')_hideItem(item);},itemBuilder:(_)=>const [PopupMenuItem(value:'hide',child:Text('إخفاء هذا العنوان من مكتبتي'))])]),
                                        if(item.description.isNotEmpty)Padding(padding:const EdgeInsets.only(top:4),
                                          child:Text(item.description,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white60))),
                                      ])),
                                  ])));
                              },
                            )
                          else
                            ...list.where((e)=>query.isEmpty||e.title.toLowerCase().contains(query)||e.description.toLowerCase().contains(query)).take(visible).map((item)=>ListTile(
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
  bool loading=false;
  List<Map<String,dynamic>> streams=[];
  String? error;
  Future<void> _play(String url) async {
    if(!_httpUrl(url))return;
    final mode=await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(c)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:Wrap(children:[
      const ListTile(title:Text('اختَر طريقة التشغيل')),
      ListTile(leading:const Icon(Icons.play_circle_outline),title:const Text('المشغّل الاعتيادي'),subtitle:const Text('تشغيل الفيديو داخل التطبيق'),onTap:()=>Navigator.pop(c,'normal')),
      ListTile(leading:const Icon(Icons.web),title:const Text('صفحة السيرفر'),subtitle:const Text('فتح صفحة الموقع داخل التطبيق'),onTap:()=>Navigator.pop(c,'server')),
      ListTile(leading:const Icon(Icons.open_in_browser),title:const Text('متصفح خارجي'),onTap:()=>Navigator.pop(c,'external')),
    ]))));
    if(!mounted||mode==null)return;
    if(mode=='external'){await launchUrl(Uri.parse(url),mode:LaunchMode.externalApplication);return;}
    Navigator.push(context,MaterialPageRoute(builder:(_)=>UniversalMediaPlayerPage(initialUrl:url,title:widget.item.title,forceWeb:mode=='server')));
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
        ...item.chapters.map((c)=>ListTile(title:Text(c.title),onTap:()=>_play(c.url))),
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
  @override Widget build(BuildContext context){return Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:Text(widget.chapter.title),actions:[if(room==null)IconButton(onPressed:_create,icon:const Icon(Icons.group_add)),if(room==null)IconButton(onPressed:_join,icon:const Icon(Icons.login))]),body:pages.isEmpty?Center(child:pagesLoading?const CircularProgressIndicator():const Text('لا توجد صفحات صور قابلة للقراءة في هذا الفصل.',textAlign:TextAlign.center)):Column(children:[if(room!=null)StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(stream:FirebaseFirestore.instance.collection('mangaReadRooms').doc(room).snapshots(),builder:(c,s){final d=s.data?.data();if(d==null)return const SizedBox.shrink();final remote=(d['pageIndex'] as num?)?.toInt()??0;if(remote!=page&&remote>=0&&remote<pages.length){WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)setState(()=>page=remote);});}return Container(width:double.infinity,padding:const EdgeInsets.all(8),color:Colors.deepPurple.withValues(alpha:.3),child:Text('مزامنة مباشرة • '+((d['members'] as List?)?.length??1).toString()+' قارئ',textAlign:TextAlign.center));}),Expanded(child:InteractiveViewer(minScale:1,maxScale:4,child:Center(child:Image.network(pages[page],fit:BoxFit.contain,loadingBuilder:(_,child,p)=>p==null?child:const CircularProgressIndicator(),errorBuilder:(_,__,___)=>const Text('تعذر تحميل الصفحة'))))),Padding(padding:const EdgeInsets.all(12),child:Row(children:[IconButton(onPressed:page>0?()=>_setPage(page-1):null,icon:const Icon(Icons.chevron_right)),Expanded(child:Text('الصفحة '+(page+1).toString()+' من '+pages.length.toString(),textAlign:TextAlign.center)),IconButton(onPressed:page<pages.length-1?()=>_setPage(page+1):null,icon:const Icon(Icons.chevron_left))]))])));}
}
,caseSensitive:false),'index.json'));
    }
    final r=await http.get(fetchUri,headers:const {
      'Accept':'application/json, application/opds+json, application/atom+xml, application/xml, text/html, text/plain, */*',
      'User-Agent':'LoveVerseReader/1.0'
    }).timeout(const Duration(seconds:25));
    if(r.statusCode<200||r.statusCode>=300) throw Exception('HTTP '+r.statusCode.toString());
    final body=utf8.decode(r.bodyBytes,allowMalformed:true).trim();
    if(body.isEmpty) throw Exception('المستودع فارغ');
    if(body.startsWith('#EXTM3U')) {
      if(source.kind==RepositoryKind.manga) throw Exception('قوائم M3U للفيديو وليست مستودعات مانجا.');
      final out=<RepoItem>[]; var title='فيديو';
      for(final line in const LineSplitter().convert(body)) {
        final v=line.trim();
        if(v.startsWith('#EXTINF:')) { final n=v.lastIndexOf(','); if(n>=0) title=v.substring(n+1).trim(); }
        else if(_httpUrl(v)&&!v.startsWith('#')) { out.add(RepoItem(title:title,kind:source.kind,streamUrl:v)); title='فيديو'; }
      }
      return out;
    }
    dynamic data;
    try { data=jsonDecode(body); } catch (_) {}
    if(data is Map && data['resources'] is List && data['catalogs'] is List) {
      return _fetchStremioCatalogs(body,source,skip:skip);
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
        for(final e in list) {
          if(e is Map) {
            final m=Map<String,dynamic>.from(e);
            // OPDS 2 image/link objects.
            final imgs=m['images'];
            if(m['poster']==null && imgs is List && imgs.isNotEmpty && imgs.first is Map) {
              m['poster']=(imgs.first as Map)['href']??'';
            }
            final links=m['links'];
            if(m['chapters']==null && links is List) {
              m['chapters']=links.whereType<Map>().where((x)=>
                (x['rel']??'').toString().toLowerCase().contains('chapter') ||
                (x['title']??'').toString().toLowerCase().contains('chapter')).map((x)=> {
                  'title':x['title']??'فصل','url':_absolute(source.url,(x['href']??'').toString())
                }).toList();
            }
            out.add(RepoItem.fromMap(m,source.kind));
          }
        }
        if(out.isNotEmpty) return out;
      }
    }
    if(body.startsWith('<') && (body.contains('<feed') || body.contains('<entry'))) {
      try { return _parseOpdsXml(body,source); } catch (_) {}
    }
    if(body.startsWith('<') || RegExp(r'<(html|body|div|a|img)\b',caseSensitive:false).hasMatch(body)) {
      return _parseHtml(body,source);
    }
    throw Exception('الصيغة غير مدعومة حالياً. الصيغ المدعومة: JSON الشائع، OPDS/Atom XML، صفحات HTML القابلة للاستخراج. ملفات الإضافات الثنائية أو المشفّرة تحتاج محوّلاً خاصاً.');
  }
}

class RepositoryHubPage extends StatelessWidget {
  const RepositoryHubPage({super.key});
  @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:const Text('المستودعات')),body:ListView(padding:const EdgeInsets.all(16),children:[
    _RepoCategory(kind:RepositoryKind.movies,title:'مستودعات الأفلام والمسلسلات',subtitle:'أفلام • مسلسلات • أنمي • قوائم M3U',icon:Icons.movie_filter,colors:const [Color(0xFF4A2E75),Color(0xFF171A36)]),
    const SizedBox(height:14),
    _RepoCategory(kind:RepositoryKind.manga,title:'مستودعات المانجا',subtitle:'مانجا • مانهوا • فصول • قارئ صفحات',icon:Icons.menu_book,colors:const [Color(0xFF174E58),Color(0xFF171A36)]),
    const Card(child:Padding(padding:EdgeInsets.all(14),child:Text('التوافق التلقائي: JSON بصيغ متعددة، OPDS/Atom XML، وصفحات HTML التي تعرض روابط الفصول وصور الصفحات. المواقع التي تعتمد تطبيق JavaScript أو تسجيل دخول أو حماية خاصة قد تحتاج محوّلاً مخصصاً.',style:TextStyle(color:Colors.white70))))
  ])));
}
class _RepoCategory extends StatelessWidget {
  const _RepoCategory({required this.kind,required this.title,required this.subtitle,required this.icon,required this.colors});
  final RepositoryKind kind;final String title,subtitle;final IconData icon;final List<Color> colors;
  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RepositoryCategoryPage(kind: kind))),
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
  const RepositoryCategoryPage({super.key,required this.kind});final RepositoryKind kind;
  @override State<RepositoryCategoryPage> createState()=>_RepositoryCategoryPageState();
}
class _RepositoryCategoryPageState extends State<RepositoryCategoryPage> {
  List<RepositorySource> sources=[];
  final Map<String,List<RepoItem>> items={};
  final Map<String,String> errors={};
  final Map<String,int> _nextSkip={};
  final Map<String,int> _visibleCounts={};
  final ScrollController _scroll=ScrollController();
  StreamSubscription<QuerySnapshot<Map<String,dynamic>>>? _sourceSub;
  bool loading=true,_loadingMore=false;
  String get title=>widget.kind==RepositoryKind.movies?'مستودعات الأفلام والمسلسلات':'مستودعات المانجا';

  @override void initState(){super.initState();_scroll.addListener(_onScroll);_load();}
  @override void dispose(){_sourceSub?.cancel();_scroll.dispose();super.dispose();}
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
          setState(()=>items[source.id]=[...old,...unique]);
          _visibleCounts[source.id]=(_visibleCounts[source.id]??20)+unique.length;
          _nextSkip[source.id]=skip+20;
        }
      }
    }catch(_){}
    finally{_loadingMore=false;if(mounted)setState((){});}
  }

  Future<void> _load() async {
    try{
      await RepositoryStore.migrateLegacyIfNeeded();
      await _sourceSub?.cancel();
      _sourceSub=RepositoryStore.watch(widget.kind).listen((snapshot){
        final next=snapshot.docs.map((d)=>RepositorySource.fromMap(d.data())).toList()
          ..sort((a,b)=>a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        final previousIds=sources.map((s)=>s.id).toSet();
        if(mounted)setState(()=>sources=next);
        if(loading&&mounted)setState(()=>loading=false);
        for(final source in next){
          if(!previousIds.contains(source.id)||!items.containsKey(source.id))_refresh(source);
        }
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
          TextField(controller:url,decoration:const InputDecoration(labelText:'رابط JSON أو M3U أو صفحة فهرس'),keyboardType:TextInputType.url),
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

  Future<void> _refresh(RepositorySource source) async {
    try{
      final result=await RepositoryStore.fetch(source);
      if(mounted)setState((){
        items[source.id]=result;
        _visibleCounts[source.id]=result.length<20?result.length:20;
        errors.remove(source.id);
        if(result.any((x)=>x.streamApiUrl.isNotEmpty))_nextSkip[source.id]=20;
        else _nextSkip.remove(source.id);
      });
    }catch(error){
      if(mounted)setState(()=>errors[source.id]=error.toString());
    }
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
    return Directionality(
      textDirection:TextDirection.rtl,
      child:Scaffold(
        appBar:AppBar(title:Text(title),actions:[
          IconButton(onPressed:_add,icon:const Icon(Icons.add_link)),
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
                  if(errors.containsKey('shared'))Padding(
                    padding:const EdgeInsets.all(8),child:Text(errors['shared']!,style:const TextStyle(color:Colors.orangeAccent))),
                  ...sources.map((source){
                    final list=items[source.id]??const <RepoItem>[];
                    final visible=(_visibleCounts[source.id]??20).clamp(0,list.length);
                    final error=errors[source.id];
                    return Card(
                      child:ExpansionTile(
                        initiallyExpanded:true,
                        leading:const Icon(Icons.dns,color:_repoAccent),
                        title:Text(source.name),
                        subtitle:Text(error??'${list.length} عنصر • مشترك مع الأعضاء',maxLines:1,overflow:TextOverflow.ellipsis),
                        children:[
                          Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
                            Expanded(child:Text(source.url,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white54))),
                            IconButton(onPressed:()=>_refresh(source),icon:const Icon(Icons.refresh)),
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
                              itemCount:visible,
                              gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount:2,childAspectRatio:.57,crossAxisSpacing:12,mainAxisSpacing:14),
                              itemBuilder:(context,index){
                                final item=list[index];
                                return Card(clipBehavior:Clip.antiAlias,color:const Color(0xFF211C38),child:InkWell(
                                  onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RepositoryMoviePage(item:item))),
                                  child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                                    Expanded(child:Stack(fit:StackFit.expand,children:[
                                      item.poster.startsWith('http')
                                        ? Image.network(item.poster,cacheWidth:480,fit:BoxFit.cover,
                                            errorBuilder:(_,__,___)=>const ColoredBox(color:Color(0xFF302747),child:Icon(Icons.movie,size:46,color:_repoAccent)))
                                        : const ColoredBox(color:Color(0xFF302747),child:Icon(Icons.movie,size:46,color:_repoAccent)),
                                      Positioned(bottom:8,left:8,child:Container(
                                        padding:const EdgeInsets.all(7),decoration:BoxDecoration(color:Colors.black87,borderRadius:BorderRadius.circular(30)),
                                        child:const Icon(Icons.play_arrow,color:Colors.white,size:20))),
                                    ])),
                                    Padding(padding:const EdgeInsets.fromLTRB(9,8,9,10),child:Column(
                                      crossAxisAlignment:CrossAxisAlignment.start,children:[
                                        Text(item.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:14)),
                                        if(item.description.isNotEmpty)Padding(padding:const EdgeInsets.only(top:4),
                                          child:Text(item.description,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11,color:Colors.white60))),
                                      ])),
                                  ])));
                              },
                            )
                          else
                            ...list.take(visible).map((item)=>ListTile(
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
  const RepositoryMoviePage({super.key,required this.item});
  final RepoItem item;
  @override State<RepositoryMoviePage> createState()=>_RepositoryMoviePageState();
}
class _RepositoryMoviePageState extends State<RepositoryMoviePage> {
  bool loading=false;
  List<Map<String,dynamic>> streams=[];
  String? error;
  void _play(String url){if(_httpUrl(url))Navigator.push(context,MaterialPageRoute(builder:(_)=>UniversalMediaPlayerPage(initialUrl:url,title:widget.item.title)));}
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
        ...item.chapters.map((c)=>ListTile(title:Text(c.title),onTap:()=>_play(c.url))),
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
              if(syncable)const SizedBox(width:8),
              if(syncable)Expanded(child:OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:url,initialName:item.title,cinemaMode:true,forceDirect:UniversalMediaLink.classify(url)==MediaLinkKind.direct))),icon:const Icon(Icons.groups),label:const Text('غرفة متزامنة'))),
            ]),
          ])));
        }),
        if(_httpUrl(direct))FilledButton.icon(onPressed:()=>_play(direct),icon:const Icon(Icons.play_arrow),label:const Text('مشاهدة داخل التطبيق')),
        if(_httpUrl(direct)&&_syncable(direct))OutlinedButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:direct,initialName:item.title,cinemaMode:true,forceDirect:UniversalMediaLink.classify(direct)==MediaLinkKind.direct))),icon:const Icon(Icons.groups),label:const Text('مشاهدة متزامنة')),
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
  @override Widget build(BuildContext context){return Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:Text(widget.chapter.title),actions:[if(room==null)IconButton(onPressed:_create,icon:const Icon(Icons.group_add)),if(room==null)IconButton(onPressed:_join,icon:const Icon(Icons.login))]),body:pages.isEmpty?Center(child:pagesLoading?const CircularProgressIndicator():const Text('لا توجد صفحات صور قابلة للقراءة في هذا الفصل.',textAlign:TextAlign.center)):Column(children:[if(room!=null)StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(stream:FirebaseFirestore.instance.collection('mangaReadRooms').doc(room).snapshots(),builder:(c,s){final d=s.data?.data();if(d==null)return const SizedBox.shrink();final remote=(d['pageIndex'] as num?)?.toInt()??0;if(remote!=page&&remote>=0&&remote<pages.length){WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)setState(()=>page=remote);});}return Container(width:double.infinity,padding:const EdgeInsets.all(8),color:Colors.deepPurple.withValues(alpha:.3),child:Text('مزامنة مباشرة • '+((d['members'] as List?)?.length??1).toString()+' قارئ',textAlign:TextAlign.center));}),Expanded(child:InteractiveViewer(minScale:1,maxScale:4,child:Center(child:Image.network(pages[page],fit:BoxFit.contain,loadingBuilder:(_,child,p)=>p==null?child:const CircularProgressIndicator(),errorBuilder:(_,__,___)=>const Text('تعذر تحميل الصفحة'))))),Padding(padding:const EdgeInsets.all(12),child:Row(children:[IconButton(onPressed:page>0?()=>_setPage(page-1):null,icon:const Icon(Icons.chevron_right)),Expanded(child:Text('الصفحة '+(page+1).toString()+' من '+pages.length.toString(),textAlign:TextAlign.center)),IconButton(onPressed:page<pages.length-1?()=>_setPage(page+1):null,icon:const Icon(Icons.chevron_left))]))])));}
}
