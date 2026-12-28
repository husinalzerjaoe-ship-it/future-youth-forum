import 'dart:convert';
import 'dart:async';
import 'package:crypto/crypto.dart' as crypto;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'watch_party.dart';
import 'iptv_epg.dart';

class IptvChannel {
  const IptvChannel({required this.name, required this.url, this.group='عام', this.logo='', this.tvgId='', this.source='', this.sourceUrl=''});
  final String name, url, group, logo, tvgId, source, sourceUrl;
  String get id => url;
  Map<String,dynamic> toJson() => {'name':name,'url':url,'group':group,'logo':logo,'tvgId':tvgId,'source':source,'sourceUrl':sourceUrl};
  factory IptvChannel.fromJson(Map<String,dynamic> j) => IptvChannel(name:j['name']?.toString()??'قناة',url:j['url']?.toString()??'',group:j['group']?.toString()??'عام',logo:j['logo']?.toString()??'',tvgId:j['tvgId']?.toString()??'',source:j['source']?.toString()??'',sourceUrl:j['sourceUrl']?.toString()??'');
}

class IptvPlaylistParser {
  static List<IptvChannel> parse(String text,{String source='',String sourceUrl='',Uri? baseUri}) {
    final result=<IptvChannel>[];
    String? name; var group='عام',logo='',tvgId='';
    final attr=RegExp(r'''([A-Za-z0-9_-]+)\s*=\s*["']([^"']*)["']''');
    for(final raw in const LineSplitter().convert(text)) {
      final line=raw.trim(); if(line.isEmpty) continue;
      if(line.startsWith('#EXTINF')) {
        final comma=line.indexOf(','), meta=comma<0?line:line.substring(0,comma);
        final values=<String,String>{};
        for(final m in attr.allMatches(meta)) { values[m.group(1)!.toLowerCase()]=m.group(2)!; }
        name=comma>=0&&comma+1<line.length?line.substring(comma+1).trim():(values['tvg-name']??'');
        group=(values['group-title']??'').trim(); if(group.isEmpty) group='عام';
        logo=values['tvg-logo']??''; tvgId=values['tvg-id']??'';
        if(name!.isEmpty) name=tvgId.isEmpty?'قناة':tvgId;
        continue;
      }
      if(line.startsWith('#')) continue;
      final parsed=Uri.tryParse(line); if(parsed==null) {name=null;continue;}
      final uri=parsed.hasScheme?parsed:(baseUri?.resolveUri(parsed)??parsed);
      if(!{'http','https'}.contains(uri.scheme)||uri.host.isEmpty) {name=null;continue;}
      result.add(IptvChannel(name:name==null||name!.isEmpty?uri.host:name!,url:uri.toString(),group:group,logo:logo,tvgId:tvgId,source:source,sourceUrl:sourceUrl));
      name=null; group='عام'; logo=''; tvgId='';
    }
    return result;
  }
}

class IptvCenterPage extends StatefulWidget {
  const IptvCenterPage({super.key, this.tvMode = false});
  final bool tvMode;
  @override State<IptvCenterPage> createState()=>_IptvCenterPageState();
}
class _IptvCenterPageState extends State<IptvCenterPage> {
  // Allow larger M3U/M3U8 playlists while keeping memory use bounded.
  static const int _maxPlaylistBytes = 64 * 1024 * 1024;
  static const _key='future_youth_iptv_channels_v1';
  static const _epgKey='future_youth_iptv_epg_v1';
  static const _hiddenSharedKey='future_youth_iptv_hidden_shared_channels_v1';
  final _url=TextEditingController(),_name=TextEditingController(),_search=TextEditingController(),_epgUrl=TextEditingController();
  final List<IptvChannel> _channels=[]; final List<IptvChannel> _sharedChannels=[]; final Set<String> _favorites={};
  final Set<String> _hiddenSharedChannels={};
  bool _publishToMembers=false;
  bool get _isFounder => FirebaseAuth.instance.currentUser?.email?.toLowerCase() == 'husinalzerjaoe@gmail.com';
  StreamSubscription<QuerySnapshot<Map<String,dynamic>>>? _sharedSub;
  final List<IptvProgram> _programs=[];
  bool _loading=true,_busy=false; String _category='الكل',_query='',_lastPublishError='';
  @override void initState(){super.initState();_load();_listenShared();}
  @override void dispose(){_sharedSub?.cancel();_url.dispose();_name.dispose();_search.dispose();_epgUrl.dispose();super.dispose();}
  void _listenShared() {
    _sharedSub = FirebaseFirestore.instance.collection('iptvSharedPlaylists')
      .orderBy('updatedAt', descending:true).snapshots().listen((snapshot) async {
        try {
          final groups = await Future.wait(snapshot.docs.map((doc) async {
            final channels = await doc.reference.collection('channels').orderBy('index').get();
            return channels.docs.map((item) {
              final data = item.data();
              return IptvChannel(name:data['name']?.toString() ?? 'قناة',url:data['url']?.toString() ?? '',group:data['group']?.toString() ?? 'عام',logo:data['logo']?.toString() ?? '',tvgId:data['tvgId']?.toString() ?? '',source:data['source']?.toString() ?? doc.data()['name']?.toString() ?? 'مكتبة مشتركة',sourceUrl:data['sourceUrl']?.toString() ?? '');
            }).where((channel) => channel.url.isNotEmpty).toList();
          }));
          if (!mounted) return;
          setState(() { _sharedChannels..clear()..addAll(groups.expand((items) => items)); });
        } catch (_) { /* Local IPTV remains available if cloud sync is offline. */ }
      }, onError: (_) { /* Cloud sync must not block local playback. */ });
  }

  String _sharedId(String source, String sourceUrl, List<IptvChannel> items) {
    final identity = sourceUrl.isNotEmpty ? sourceUrl : '$source|${items.isEmpty ? '' : items.first.url}';
    return crypto.sha256.convert(utf8.encode(identity)).toString();
  }

  Future<bool> _publishSharedPlaylist(String source, List<IptvChannel> items, {String sourceUrl = ''}) async {
    final user = FirebaseAuth.instance.currentUser;
    _lastPublishError = '';
    if (user == null) {
      _lastPublishError = 'لا يوجد حساب Firebase مسجل الدخول.';
      return false;
    }
    if (items.isEmpty || items.length > 10000 || sourceUrl.length > 2048) {
      _lastPublishError = 'بيانات القائمة خارج الحدود المسموحة.';
      return false;
    }
    try {
      // Refresh the Firebase ID token before Firestore evaluates the founder claim.
      // This avoids using a stale email claim after account/provider changes.
      await user.getIdToken(true);
      final token = await user.getIdTokenResult();
      final tokenEmail = (token.claims?['email'] ?? '').toString().trim().toLowerCase();
      if (tokenEmail != 'husinalzerjaoe@gmail.com') {
        _lastPublishError = 'حساب Firebase الحالي ليس حساب المؤسس المعتمد. سجّل الدخول بحساب المؤسس ثم أعد المحاولة.';
        return false;
      }
      final sharedName = source.trim().isEmpty ? 'قائمة IPTV' : (source.length > 100 ? source.substring(0,100) : source);
      final parent = FirebaseFirestore.instance.collection('iptvSharedPlaylists').doc(_sharedId(sharedName, sourceUrl, items));
      await parent.set({'name':sharedName,'sourceUrl':sourceUrl,'ownerUid':user.uid,'channelCount':items.length,'updatedBy':user.uid,'updatedAt':FieldValue.serverTimestamp()}, SetOptions(merge:true));
      final old = await parent.collection('channels').get();
      for (var start=0; start<old.docs.length; start+=400) {
        final batch=FirebaseFirestore.instance.batch();
        for (final doc in old.docs.skip(start).take(400)) { batch.delete(doc.reference); }
        await batch.commit();
      }
      for (var start=0; start<items.length; start+=400) {
        final batch=FirebaseFirestore.instance.batch();
        final chunk=items.skip(start).take(400).toList();
        for (var i=0; i<chunk.length; i++) {
          final c=chunk[i];
          batch.set(parent.collection('channels').doc((start+i).toString().padLeft(6,'0')), {'index':start+i,'name':c.name.length > 160 ? c.name.substring(0,160) : c.name,'url':c.url,'group':c.group.length > 100 ? c.group.substring(0,100) : c.group,'logo':c.logo.length > 2048 ? c.logo.substring(0,2048) : c.logo,'tvgId':c.tvgId.length > 160 ? c.tvgId.substring(0,160) : c.tvgId,'source':sharedName,'sourceUrl':sourceUrl});
        }
        await batch.commit();
      }
      await parent.update({'channelCount':items.length,'updatedAt':FieldValue.serverTimestamp(),'updatedBy':user.uid});
      return true;
    } catch (e, stack) {
      _lastPublishError = e.toString();
      debugPrint('IPTV shared publish failed: $e\\n$stack');
      return false;
    }
  }
  Future<void> _load() async {
    try { final p=await SharedPreferences.getInstance(),raw=p.getString(_key);
      if(raw!=null){final data=jsonDecode(raw);if(data is List)_channels.addAll(data.whereType<Map>().map((e)=>IptvChannel.fromJson(Map<String,dynamic>.from(e))));}
      _favorites.addAll(p.getStringList(_key+'_favorites')??const []);
      _hiddenSharedChannels.addAll(p.getStringList(_hiddenSharedKey)??const []);
      final epgRaw=p.getString(_epgKey);
      if(epgRaw!=null){final epgData=jsonDecode(epgRaw);if(epgData is List)_programs.addAll(epgData.whereType<Map>().map((e)=>IptvProgram.fromJson(Map<String,dynamic>.from(e))));}
    } catch(_){}
    if(mounted)setState(()=>_loading=false);
  }
  Future<void> _save() async {final p=await SharedPreferences.getInstance();await p.setString(_key,jsonEncode(_channels.map((e)=>e.toJson()).toList()));await p.setStringList(_key+'_favorites',_favorites.toList());await p.setStringList(_hiddenSharedKey,_hiddenSharedChannels.toList());await p.setString(_epgKey,jsonEncode(_programs.map((e)=>e.toJson()).toList()));}
  void _toast(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  void _replace(String source,List<IptvChannel> items){_channels.removeWhere((e)=>e.source==source);_channels.addAll(items);_channels.sort((a,b)=>a.name.toLowerCase().compareTo(b.name.toLowerCase()));}
  Future<void> _addUrl() async {
    final uri=Uri.tryParse(_url.text.trim());
    if(uri==null||!{'http','https'}.contains(uri.scheme)||uri.host.isEmpty){_toast('أدخل رابط M3U صحيح يبدأ بـ http أو https.');return;}
    setState(()=>_busy=true);
    try{
      final response=await http.get(uri,headers:const {'Accept':'application/x-mpegURL, text/plain, */*'}).timeout(const Duration(seconds:25));
      if(response.statusCode!=200)throw Exception('استجابة المصدر '+response.statusCode.toString());
      if(response.bodyBytes.length>_maxPlaylistBytes)throw Exception('القائمة أكبر من الحد الأقصى (64 ميغابايت).');
      final source=_name.text.trim().isEmpty?uri.host:_name.text.trim();
      final items=IptvPlaylistParser.parse(utf8.decode(response.bodyBytes,allowMalformed:true),source:source,sourceUrl:uri.toString(),baseUri:uri);
      if(items.isEmpty)throw Exception('لم نعثر على قنوات صالحة.');
      _replace(source,items);await _save();_url.clear();_name.clear();
      if (_publishToMembers) {
        final shared=await _publishSharedPlaylist(source,items,sourceUrl:uri.toString());
        _toast(shared?'تم استيراد ونشر '+items.length.toString()+' قناة لكل الأعضاء.':'تم حفظها عندك، وتعذر النشر العام: '+(_lastPublishError.isEmpty?'تحقق من صلاحية حساب المؤسس.':_lastPublishError));
      } else { _toast('تم استيراد '+items.length.toString()+' قناة وحفظها عندك فقط.'); }
    }catch(e){_toast('تعذر استيراد القائمة: '+e.toString());}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _importReadyFreePlaylists() async {
    if (_busy) return;
    const sources = <Map<String,String>>[
      {
        'name':'Legal Free IPTV • قنوات مجانية منشورة رسمياً',
        'url':'https://biskyt.github.io/legalFreeIPTVplaylist/live.m3u',
      },
      {
        'name':'Legal Free IPTV • أفلام ملكية عامة وتراخيص مفتوحة',
        'url':'https://biskyt.github.io/legalFreeIPTVplaylist/movies.m3u',
      },
      {
        'name':'Legal Free IPTV • مسلسلات مجانية مرخصة',
        'url':'https://biskyt.github.io/legalFreeIPTVplaylist/series.m3u',
      },
    ];
    setState(()=>_busy=true);
    var imported=0, failed=0;
    try {
      for (final source in sources) {
        try {
          final uri=Uri.parse(source['url']!);
          final response=await http.get(uri,headers:const {
            'Accept':'application/x-mpegURL, text/plain, */*',
          }).timeout(const Duration(seconds:30));
          if(response.statusCode!=200)throw Exception('HTTP ${response.statusCode}');
          if(response.bodyBytes.length>_maxPlaylistBytes)throw Exception('القائمة أكبر من 64 ميغابايت');
          final parsed=IptvPlaylistParser.parse(
            utf8.decode(response.bodyBytes,allowMalformed:true),
            source:source['name']!,sourceUrl:uri.toString(),baseUri:uri,
          );
          if(parsed.isEmpty)throw Exception('القائمة فارغة');
          _replace(source['name']!,parsed);
          if(_publishToMembers) {
            final published=await _publishSharedPlaylist(source['name']!,parsed,sourceUrl:uri.toString());
            if(!published)throw Exception(_lastPublishError.isEmpty?'تعذر النشر المشترك':_lastPublishError);
          }
          imported+=parsed.length;
        } catch (_) { failed++; }
      }
      await _save();
      _toast('استوردت $imported عنصر من المصادر المجانية. ${failed>0?'تعذر تحميل $failed قوائم.':_publishToMembers?' وتم نشرها للأعضاء.':' حُفظت عندك فقط.'}');
    } finally {
      if(mounted)setState(()=>_busy=false);
    }
  }
  Future<void> _importFile() async {
    try{
      final picked=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['m3u','m3u8','txt'],withData:true);
      if(picked==null||picked.files.isEmpty)return;
      final file=picked.files.first,bytes=picked.files.first.bytes;
      if(bytes==null){_toast('تعذر قراءة الملف.');return;}
      if(bytes.length>_maxPlaylistBytes){_toast('الملف أكبر من الحد الأقصى (64 ميغابايت).');return;}
      final items=IptvPlaylistParser.parse(utf8.decode(bytes,allowMalformed:true),source:file.name);
      if(items.isEmpty){_toast('الملف لا يحتوي قنوات M3U صالحة.');return;}
      _replace(file.name,items);await _save();
      if (_publishToMembers) {
        final shared=await _publishSharedPlaylist(file.name,items);
        _toast(shared?'تم استيراد ونشر '+items.length.toString()+' قناة لكل الأعضاء.':'تم حفظها عندك، وتعذر النشر العام: '+(_lastPublishError.isEmpty?'تحقق من صلاحية حساب المؤسس.':_lastPublishError));
      } else { _toast('تم استيراد '+items.length.toString()+' قناة وحفظها عندك فقط.'); }
    }catch(e){_toast('تعذر استيراد الملف: '+e.toString());}
  }
  Future<void> _importEpg() async {
    try {
      final picked=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['xml','xmltv','txt'],withData:true);
      if(picked==null||picked.files.isEmpty)return;
      final bytes=picked.files.first.bytes;
      if(bytes==null){_toast('تعذر قراءة ملف دليل البرامج.');return;}
      if(bytes.length>8*1024*1024){_toast('ملف الدليل أكبر من 8 ميغابايت.');return;}
      final parsed=IptvEpgParser.parse(utf8.decode(bytes,allowMalformed:true));
      if(parsed.isEmpty){_toast('لم نعثر على برامج XMLTV صالحة.');return;}
      setState((){_programs..clear()..addAll(parsed);});
      await _save();
      _toast('تم استيراد دليل البرامج: '+parsed.length.toString()+' برنامج.');
    } catch(e){_toast('تعذر استيراد دليل البرامج: '+e.toString());}
  }
  Future<void> _importEpgFromUrl() async {
    final controller = TextEditingController(text: _epgUrl.text);
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('استيراد دليل XMLTV من رابط'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'رابط XMLTV',
                  hintText: 'https://example.com/epg.xml',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'استخدم رابط دليل برامج مسموح لك باستخدامه. لا تضع كلمات مرور أو رموز دخول خاصة في الرابط.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('استيراد')),
          ],
        ),
      ),
    );
    controller.dispose();
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
      _toast('أدخل رابط XMLTV صحيح يبدأ بـ http أو https.');
      return;
    }
    setState(() => _busy = true);
    try {
      final response = await http.get(
        uri,
        headers: const {'Accept': 'application/xml, text/xml, */*'},
      ).timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) {
        throw Exception('استجابة المصدر ' + response.statusCode.toString());
      }
      if (response.bodyBytes.length > _maxPlaylistBytes) {
        throw Exception('ملف الدليل أكبر من 8 ميغابايت.');
      }
      final parsed = IptvEpgParser.parse(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (parsed.isEmpty) throw Exception('لم نعثر على برامج XMLTV صالحة.');
      if (!mounted) return;
      setState(() {
        _programs
          ..clear()
          ..addAll(parsed);
        _epgUrl.text = uri.toString();
      });
      await _save();
      _toast('تم استيراد دليل البرامج من الرابط: ' + parsed.length.toString() + ' برنامج.');
    } catch (e) {
      _toast('تعذر استيراد دليل البرامج: ' + e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showEpgGuide() async {
    final now=DateTime.now();
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,builder:(ctx)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:SizedBox(height:MediaQuery.of(ctx).size.height*.78,child:Column(children:[
      Padding(padding:const EdgeInsets.all(14),child:Row(children:[const Expanded(child:Text('دليل البرامج EPG',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900))),Wrap(spacing:4,children:[TextButton.icon(onPressed:(){Navigator.pop(ctx);_importEpg();},icon:const Icon(Icons.file_upload_outlined),label:const Text('ملف')),TextButton.icon(onPressed:(){Navigator.pop(ctx);_importEpgFromUrl();},icon:const Icon(Icons.link_rounded),label:const Text('رابط'))])])),
      Expanded(child:_programs.isEmpty?const Center(child:Text('استورد ملف XMLTV لعرض البرامج الحالية والقادمة.')):ListView.builder(itemCount:_allChannels.length,itemBuilder:(_,i){final c=_allChannels[i];final current=c.tvgId.isEmpty?null:IptvEpgParser.current(_programs,c.tvgId,now);final next=c.tvgId.isEmpty?null:IptvEpgParser.next(_programs,c.tvgId,now);return ListTile(leading:const Icon(Icons.live_tv),title:Text(c.name),subtitle:Text(current==null?'لا يوجد برنامج حالي':('الآن: '+current.title+' • '+TimeOfDay.fromDateTime(current.start.toLocal()).format(context)+' - '+TimeOfDay.fromDateTime(current.stop.toLocal()).format(context))+'\\n'+(next==null?'لا يوجد برنامج قادم':'التالي: '+next.title)),isThreeLine:true,onTap:(){Navigator.pop(ctx);Navigator.push(context,MaterialPageRoute(builder:(_)=>IptvPlayerPage(channel:c)));});})),
    ])))));
  }
  Future<void> _favorite(IptvChannel c) async {setState(()=>_favorites.contains(c.id)?_favorites.remove(c.id):_favorites.add(c.id));await _save();}
  Future<void> _removeChannel(IptvChannel channel) async {
    final confirmed = await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('حذف القناة؟'),
      content:Text('راح تختفي قناة «${channel.name}» من قائمتك فقط. إذا كانت مشتركة، ما راح تنحذف من مكتبة بقية الأعضاء.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حذف'))],
    ));
    if (confirmed != true) return;
    setState(() {
      if (channel.source.startsWith('مشتركة • ')) {
        _hiddenSharedChannels.add(channel.id);
      } else {
        _channels.removeWhere((item)=>item.id==channel.id && item.source==channel.source);
      }
      _favorites.remove(channel.id);
    });
    await _save();
    _toast('تم حذف القناة من قائمتك.');
  }
  Future<void> _removeSource(String source) async {
    final ids=_channels.where((e)=>e.source==source).map((e)=>e.id).toSet();
    setState((){_channels.removeWhere((e)=>e.source==source);_favorites.removeAll(ids);});await _save();_toast('تم حذف المصدر.');
  }
  List<IptvChannel> get _allChannels { final localUrls=_channels.map((c)=>c.url).toSet(); return [..._channels,..._sharedChannels.where((c)=>!localUrls.contains(c.url) && !_hiddenSharedChannels.contains(c.url)).map((c)=>IptvChannel(name:c.name,url:c.url,group:c.group,logo:c.logo,tvgId:c.tvgId,source:'مشتركة • '+c.source,sourceUrl:c.sourceUrl))]; }
  List<String> get _categories=>['الكل','المفضلة',...(_allChannels.map((e)=>e.group).toSet().toList()..sort())];
  List<IptvChannel> get _visible=>_allChannels.where((c){
    final cat=_category=='الكل'||(_category=='المفضلة'?_favorites.contains(c.id):c.group==_category),q=_query.trim().toLowerCase();
    return cat&&(q.isEmpty||c.name.toLowerCase().contains(q)||c.group.toLowerCase().contains(q)||c.source.toLowerCase().contains(q));
  }).toList();

  @override Widget build(BuildContext context){
    final visible=_visible;
    return Directionality(textDirection:TextDirection.rtl,child:Scaffold(
      appBar:widget.tvMode?null:AppBar(title:const Text('مركز التلفزيون وIPTV'),actions:[
        IconButton(tooltip:'مكتبة الأفلام والمسلسلات والأنمي',onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const IptvEntertainmentLibraryPage())),icon:const Icon(Icons.video_library_rounded)),
        IconButton(tooltip:'تحديث المصادر',onPressed:_busy?null:_refreshAllSources,icon:const Icon(Icons.refresh_rounded)),
        IconButton(tooltip:'دليل البرامج',onPressed:_showEpgGuide,icon:const Icon(Icons.calendar_month_rounded)),
        IconButton(tooltip:'استيراد ملف XMLTV',onPressed:_importEpg,icon:const Icon(Icons.event_available_rounded)),
        IconButton(tooltip:'استيراد XMLTV من رابط',onPressed:_busy?null:_importEpgFromUrl,icon:const Icon(Icons.link_rounded)),
        IconButton(tooltip:'إدارة المصادر',onPressed:_manageSources,icon:const Icon(Icons.playlist_add_check)),
        IconButton(tooltip:'استيراد ملف',onPressed:_busy?null:_importFile,icon:const Icon(Icons.file_open)),
      ]),
      body:_loading?const Center(child:CircularProgressIndicator()):widget.tvMode?_TvIptvScreen(channels:visible):ListView(padding:const EdgeInsets.all(14),children:[
        _hero(),const SizedBox(height:12),
        Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('إضافة قائمة من رابط',style:TextStyle(fontWeight:FontWeight.w900)),const SizedBox(height:8),
          SwitchListTile.adaptive(
            contentPadding:EdgeInsets.zero,
            value:_publishToMembers && _isFounder,
            onChanged:_isFounder?(value)=>setState(()=>_publishToMembers=value):null,
            title:const Text('نشر القائمة لكل الأعضاء'),
            subtitle:Text(_isFounder
              ? (_publishToMembers?'سيشاهد الأعضاء القنوات بعد النشر.':'مطفأ: القائمة خاصة بك فقط.')
              : 'النشر العام متاح لحساب المؤسس فقط؛ يمكنك الاستيراد لنفسك.'),
          ),
          TextField(controller:_name,decoration:const InputDecoration(labelText:'اسم القائمة (اختياري)',border:OutlineInputBorder())),
          const SizedBox(height:8),
          TextField(controller:_url,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'رابط M3U / M3U8',hintText:'https://example.com/list.m3u',border:OutlineInputBorder())),
          const SizedBox(height:9),
          FilledButton.icon(onPressed:_busy?null:_addUrl,icon:_busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.playlist_add),label:Text(_busy?'جاري الاستيراد...':'استيراد القنوات')),
          TextButton.icon(onPressed:_busy?null:_importFile,icon:const Icon(Icons.folder_open),label:const Text('اختيار ملف M3U من الجهاز')),
        ]))),
        const SizedBox(height:10),
        TextField(controller:_search,onChanged:(v)=>setState(()=>_query=v),decoration:InputDecoration(hintText:'ابحث عن قناة أو تصنيف...',prefixIcon:const Icon(Icons.search),suffixIcon:_query.isEmpty?null:IconButton(onPressed:(){_search.clear();setState(()=>_query='');},icon:const Icon(Icons.close)),border:OutlineInputBorder(borderRadius:BorderRadius.circular(14)))),
        const SizedBox(height:9),
        SizedBox(height:42,child:ListView.separated(scrollDirection:Axis.horizontal,itemCount:_categories.length,separatorBuilder:(_,__)=>const SizedBox(width:7),itemBuilder:(_,i)=>ChoiceChip(label:Text(_categories[i]),selected:_category==_categories[i],onSelected:(_)=>setState(()=>_category=_categories[i])))),
        const SizedBox(height:12),
        Row(children:[Expanded(child:Text('القنوات والمكتبة المشتركة ('+visible.length.toString()+')',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900))),TextButton(onPressed:_manageSources,child:const Text('المصادر'))]),
        if(visible.isEmpty)const Card(child:Padding(padding:EdgeInsets.all(24),child:Column(children:[Icon(Icons.live_tv_outlined,size:44,color:Colors.grey),SizedBox(height:8),Text('ماكو قنوات مضافة حالياً',style:TextStyle(fontWeight:FontWeight.bold)),Text('أضف قائمة تملك حق استخدامها أو استورد ملف M3U.',textAlign:TextAlign.center,style:TextStyle(color:Colors.grey))]))) else ...visible.take(250).map(_channelTile),
        if(visible.length>250)const Text('نعرض أول 250 قناة للمحافظة على سرعة الصفحة. استخدم البحث للتصفية.'),
      ]),
    ));
  }
  Future<void> _openWatchParty([IptvChannel? channel]) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPartyLobbyPage(
      initialUrl: channel?.url,
      initialName: channel == null ? 'غرفة IPTV جماعية' : 'مشاهدة ${channel.name}',
      forceDirect: channel != null,
    )));
  }

  Widget _hero()=>Container(padding:const EdgeInsets.all(17),decoration:BoxDecoration(borderRadius:BorderRadius.circular(21),gradient:const LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[Color(0xFF4B3D9B),Color(0xFF1B2945),Color(0xFF123A46)])),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Icon(Icons.live_tv,color:Color(0xFFE4DEFF),size:32),const SizedBox(height:8),
    const Text('شاهد قنواتك بمكان واحد',style:TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.w900)),
    const SizedBox(height:5),const Text('استيراد M3U وM3U8، ومشاركة مكتبتك مع أعضاء الملتقى.',style:TextStyle(color:Colors.white70)),
    const SizedBox(height:10),Text(_allChannels.length.toString()+' قناة • '+_channels.map((e)=>e.source).toSet().length.toString()+' مصدر محلي • '+_sharedChannels.length.toString()+' قناة مشتركة',style:const TextStyle(color:Colors.white)),
    const SizedBox(height:12),Wrap(spacing:8,runSpacing:8,children:[...(widget.tvMode ? <Widget>[] : <Widget>[FilledButton.icon(onPressed:()=>_openWatchParty(),icon:const Icon(Icons.groups_rounded),label:const Text('غرف مشاهدة IPTV مع الأصدقاء'))]),OutlinedButton.icon(onPressed:_showEpgGuide,icon:const Icon(Icons.calendar_month),label:Text('دليل البرامج ('+_programs.length.toString()+')'))]), 
  ]));


  Widget _channelTile(IptvChannel c)=>Card(margin:const EdgeInsets.only(bottom:7),child:ListTile(
    leading:ClipRRect(borderRadius:BorderRadius.circular(9),child:Container(width:46,height:46,color:Theme.of(context).colorScheme.surfaceContainerHighest,padding:const EdgeInsets.all(5),child:c.logo.startsWith('https://')?Image.network(c.logo,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const Icon(Icons.tv)):const Icon(Icons.tv))),
    title:Text(c.name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w800)),
    subtitle:Text(c.group+' • '+c.source,maxLines:1,overflow:TextOverflow.ellipsis),
    trailing:Wrap(children:[
      if(!widget.tvMode) IconButton(tooltip:'شاهد مع الأصدقاء',onPressed:()=>_openWatchParty(c),icon:const Icon(Icons.groups_rounded)),
      IconButton(tooltip:'المفضلة',onPressed:()=>_favorite(c),icon:Icon(_favorites.contains(c.id)?Icons.favorite:Icons.favorite_border,color:_favorites.contains(c.id)?Colors.redAccent:null)),
      IconButton(tooltip:'حذف من قائمتي',onPressed:()=>_removeChannel(c),icon:const Icon(Icons.delete_outline_rounded,color:Colors.redAccent)),
    ]),
    onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>IptvPlayerPage(channel:c, tvMode:widget.tvMode))),
  ));
  Future<void> _refreshSource(String source) async {
    final old = _channels.where((e) => e.source == source).toList();
    if (old.isEmpty || old.first.sourceUrl.isEmpty) { _toast('هذا المصدر ملف محلي ولا يملك رابط تحديث.'); return; }
    final uri = Uri.tryParse(old.first.sourceUrl);
    if (uri == null || !{'http','https'}.contains(uri.scheme)) { _toast('رابط تحديث المصدر غير صالح.'); return; }
    setState(() => _busy = true);
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 25));
      if (response.statusCode != 200) throw Exception('HTTP '+response.statusCode.toString());
      if (response.bodyBytes.length > _maxPlaylistBytes) throw Exception('القائمة أكبر من الحد الأقصى (64 ميغابايت).');
      final items = IptvPlaylistParser.parse(utf8.decode(response.bodyBytes,allowMalformed:true),source:source,sourceUrl:uri.toString(),baseUri:uri);
      if (items.isEmpty) throw Exception('القائمة لا تحتوي قنوات صالحة.');
      _replace(source,items); await _save(); _toast('تم تحديث '+items.length.toString()+' قناة.');
    } catch(e) { _toast('فشل تحديث المصدر: '+e.toString()); }
    finally { if(mounted) setState(() => _busy = false); }
  }
  Future<void> _refreshSharedSources() async {
    final email = FirebaseAuth.instance.currentUser?.email?.toLowerCase();
    if (email != 'husinalzerjaoe@gmail.com') return;
    setState(() => _busy = true);
    var updated = 0;
    var skipped = 0;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('iptvSharedPlaylists')
          .get()
          .timeout(const Duration(seconds: 20));
      for (final doc in snapshot.docs) {
        if (!mounted) return;
        final data = doc.data();
        final sourceUrl = data['sourceUrl']?.toString() ?? '';
        final sourceName = data['name']?.toString() ?? 'قائمة IPTV';
        final uri = Uri.tryParse(sourceUrl);
        if (uri == null || !{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
          skipped++;
          continue;
        }
        try {
          final response = await http.get(uri).timeout(const Duration(seconds: 25));
          if (response.statusCode != 200 || response.bodyBytes.length > 8 * 1024 * 1024) {
            skipped++;
            continue;
          }
          final items = IptvPlaylistParser.parse(
            utf8.decode(response.bodyBytes, allowMalformed: true),
            source: sourceName,
            sourceUrl: uri.toString(),
            baseUri: uri,
          );
          if (items.isEmpty || !await _publishSharedPlaylist(sourceName, items, sourceUrl: uri.toString())) {
            skipped++;
            continue;
          }
          updated++;
        } catch (_) {
          skipped++;
        }
      }
      _toast('تحديث المكتبة المشتركة: تم تحديث $updated قائمة، وتعذر تحديث $skipped.');
    } catch (e) {
      _toast('تعذر تحديث المكتبة المشتركة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshAllSources() async {
    final sources = _channels.where((e)=>e.sourceUrl.isNotEmpty).map((e)=>e.source).toSet().toList();
    final isFounder = FirebaseAuth.instance.currentUser?.email?.toLowerCase() == 'husinalzerjaoe@gmail.com';
    if (sources.isEmpty && !isFounder) {
      _toast('لا توجد قوائم روابط محلية لتحديثها.');
      return;
    }
    for (final source in sources) {
      if (!mounted) return;
      await _refreshSource(source);
    }
    if (isFounder) await _refreshSharedSources();
  }
  Future<void> _manageSources() async {
    final sources=_channels.map((e)=>e.source).toSet().toList()..sort();
    if(sources.isEmpty){_toast('ماكو مصادر محفوظة بعد.');return;}
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,builder:(ctx)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:ListView(shrinkWrap:true,padding:const EdgeInsets.all(14),children:[
      const Text('مصادرك المحفوظة',style:TextStyle(fontSize:19,fontWeight:FontWeight.w900)),
      ...sources.map((s)=>ListTile(leading:const Icon(Icons.playlist_play),title:Text(s),subtitle:Text(_channels.where((e)=>e.source==s).length.toString()+' قناة'),trailing:Wrap(spacing:0,children:[if(_channels.any((e)=>e.source==s&&e.sourceUrl.isNotEmpty))IconButton(tooltip:'تحديث القائمة',icon:const Icon(Icons.refresh),onPressed:(){Navigator.pop(ctx);_refreshSource(s);}),IconButton(icon:const Icon(Icons.delete_outline),onPressed:(){Navigator.pop(ctx);_removeSource(s);})]))),
    ]))));
  }
}

class IptvPlayerPage extends StatefulWidget {
  const IptvPlayerPage({super.key,required this.channel, this.tvMode = false});
  final IptvChannel channel;
  final bool tvMode;
  @override State<IptvPlayerPage> createState()=>_IptvPlayerPageState();
}
class _IptvPlayerPageState extends State<IptvPlayerPage> {
  VideoPlayerController? _player; bool _loading=true; String? _error;
  @override void initState(){super.initState();_initialize();}
  Future<void> _initialize() async {
    final old=_player;_player=null;await old?.dispose();if(!mounted)return;
    setState(() { _loading = true; _error = null; });
    try{
      final uri=Uri.parse(widget.channel.url);
      if(!{'http','https'}.contains(uri.scheme)||uri.host.isEmpty)throw const FormatException();
      final p=VideoPlayerController.networkUrl(uri,httpHeaders:const {'User-Agent':'FutureYouthForum/1.0'});
      _player=p;await p.initialize().timeout(const Duration(seconds:30));if(!mounted)return;await p.play();setState(()=>_loading=false);
    }catch(_){if(mounted)setState(() { _loading = false; _error = 'تعذر تشغيل القناة. قد يكون الرابط متوقفاً أو يحتاج صلاحية أو صيغة غير مدعومة.'; });}
  }
  @override void dispose(){_player?.dispose();super.dispose();}
  String _time(Duration d)=>d.inMinutes.toString().padLeft(2,'0')+':'+(d.inSeconds%60).toString().padLeft(2,'0');
  @override Widget build(BuildContext context){
    final p=_player;
    return Directionality(textDirection:TextDirection.rtl,child:Scaffold(backgroundColor:Colors.black,appBar:AppBar(backgroundColor:Colors.black,title:Text(widget.channel.name,maxLines:1,overflow:TextOverflow.ellipsis),actions:widget.tvMode?const []:[IconButton(tooltip:'شاهد مع الأصدقاء',onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:widget.channel.url,initialName:'مشاهدة ${widget.channel.name}',forceDirect:true))),icon:const Icon(Icons.groups_rounded))]),body:Column(children:[
      Expanded(child:Center(child:_loading?const CircularProgressIndicator(color:Colors.white):_error!=null||p==null||!p.value.isInitialized
        ?Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.live_tv,color:Colors.white70,size:48),const SizedBox(height:10),Text(_error??'تعذر تشغيل القناة.',textAlign:TextAlign.center,style:const TextStyle(color:Colors.white)),const SizedBox(height:12),FilledButton.icon(onPressed:_initialize,icon:const Icon(Icons.refresh),label:const Text('إعادة المحاولة'))]))
        :AspectRatio(aspectRatio:p.value.aspectRatio>0?p.value.aspectRatio:16/9,child:Stack(fit:StackFit.expand,children:[
          VideoPlayer(p),
          Center(child:ValueListenableBuilder<VideoPlayerValue>(valueListenable:p,builder:(_,v,__)=>IconButton.filledTonal(iconSize:48,onPressed:()async{v.isPlaying?await p.pause():await p.play();if(mounted)setState((){});},icon:Icon(v.isPlaying?Icons.pause_rounded:Icons.play_arrow_rounded)))),
          Align(alignment:Alignment.bottomCenter,child:Padding(padding:const EdgeInsets.all(8),child:VideoProgressIndicator(p,allowScrubbing:true))),
        ])))),
      if(p!=null&&p.value.isInitialized)Padding(padding:const EdgeInsets.fromLTRB(12,5,12,14),child:Row(children:[
        const Icon(Icons.live_tv,color:Colors.white70),const SizedBox(width:7),Expanded(child:Text(widget.channel.group,style:const TextStyle(color:Colors.white70))),
        ValueListenableBuilder<VideoPlayerValue>(valueListenable:p,builder:(_,v,__)=>Text(v.duration==Duration.zero?'بث مباشر':_time(v.position)+' / '+_time(v.duration),style:const TextStyle(color:Colors.white70,fontSize:12))),
        IconButton(tooltip:'إعادة الاتصال',onPressed:_initialize,icon:const Icon(Icons.refresh,color:Colors.white)),
      ])),
    ])));
  }
}

/// V57 categorized library for user-authorized M3U sources.
class _TvIptvScreen extends StatefulWidget {
  const _TvIptvScreen({required this.channels});
  final List<IptvChannel> channels;
  @override State<_TvIptvScreen> createState()=>_TvIptvScreenState();
}
class _TvIptvScreenState extends State<_TvIptvScreen> {
  final _search=TextEditingController();
  VideoPlayerController? _player;
  IptvChannel? _selected;
  String _query='';
  bool _loading=false,_fullscreen=false;
  String? _error;
  int _request=0;
  List<IptvChannel> get _filtered => widget.channels.where((c) =>
    _query.isEmpty || c.name.toLowerCase().contains(_query.toLowerCase()) ||
    c.group.toLowerCase().contains(_query.toLowerCase())).toList();

  @override void dispose(){
    _search.dispose();_player?.dispose();
    if(_fullscreen)SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<void> _play(IptvChannel channel) async {
    if (_selected?.url==channel.url && _player?.value.isInitialized==true) return;
    final request=++_request;
    final old=_player;_player=null;await old?.dispose();
    if(!mounted)return;
    setState(()=>_selected=channel);
    setState(()=>_loading=true);
    try{
      final uri=Uri.parse(channel.url);
      if(!{'http','https'}.contains(uri.scheme)||uri.host.isEmpty)throw const FormatException();
      final player=VideoPlayerController.networkUrl(uri,httpHeaders:const {
        'User-Agent':'Mozilla/5.0 (Linux; Android TV) AppleWebKit/537.36 Chrome/120.0 Safari/537.36',
        'Accept':'*/*',
      });
      _player=player;
      await player.initialize().timeout(const Duration(seconds:35));
      if(!mounted||request!=_request){await player.dispose();return;}
      await player.play();
      if(mounted)setState(()=>_loading=false);
    }catch(e){
      if(mounted&&request==_request)setState(()=>_loading=false);
      if(mounted&&request==_request)setState(()=>_error='تعذر تشغيل هذه القناة. جرّب قناة أخرى أو تحقق من الرابط.');
    }
  }

  Future<void> _activateChannel(IptvChannel channel) async {
    if(_selected?.url==channel.url&&_player?.value.isInitialized==true){
      await _setFullscreen(true);
    }else{
      await _setFullscreen(false);
      await _play(channel);
    }
  }

  Future<void> _setFullscreen(bool value) async {
    if(!mounted||_fullscreen==value)return;
    setState(()=>_fullscreen=value);
    await SystemChrome.setEnabledSystemUIMode(
      value?SystemUiMode.immersiveSticky:SystemUiMode.edgeToEdge);
  }

  Future<void> _stepChannel(int delta) async {
    final list=_filtered;
    if(list.isEmpty)return;
    final index=list.indexWhere((c)=>c.url==_selected?.url);
    final next=(index<0?0:(index+delta+list.length)%list.length);
    await _play(list[next]);
  }

  KeyEventResult _handleRemoteKey(FocusNode node,KeyEvent event){
    if(event is! KeyDownEvent)return KeyEventResult.ignored;
    if(_fullscreen&&(event.logicalKey==LogicalKeyboardKey.goBack||
      event.logicalKey==LogicalKeyboardKey.escape||
      event.logicalKey==LogicalKeyboardKey.browserBack)){
      _setFullscreen(false);return KeyEventResult.handled;
    }
    if(_fullscreen&&event.logicalKey==LogicalKeyboardKey.arrowDown){
      _stepChannel(1);return KeyEventResult.handled;
    }
    if(_fullscreen&&event.logicalKey==LogicalKeyboardKey.arrowUp){
      _stepChannel(-1);return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override Widget build(BuildContext context){
    final channels=_filtered;
    final player=_player;
    final ready=player?.value.isInitialized==true;
    return Focus(
      autofocus:true,onKeyEvent:_handleRemoteKey,
      child:Directionality(textDirection:TextDirection.rtl,child:ColoredBox(
        color:Colors.black,
        child:SafeArea(child:_fullscreen
          ?Stack(fit:StackFit.expand,children:[
              if(ready)VideoPlayer(player!) else const Center(child:Icon(Icons.live_tv_rounded,color:Colors.white24,size:110)),
              if(_loading)const Center(child:CircularProgressIndicator(color:Colors.white)),
              if(_error!=null)Center(child:Text(_error!,style:const TextStyle(color:Colors.white),textAlign:TextAlign.center)),
              Positioned(top:12,left:18,right:18,child:Row(children:[
                IconButton.filledTonal(tooltip:'رجوع للقنوات',onPressed:()=>_setFullscreen(false),
                  icon:const Icon(Icons.arrow_back,color:Colors.white)),
                const SizedBox(width:8),
                Expanded(child:Text(_selected?.name??'البث المباشر',maxLines:1,overflow:TextOverflow.ellipsis,
                  style:const TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.w900))),
                IconButton.filledTonal(tooltip:'القناة السابقة',onPressed:()=>_stepChannel(-1),
                  icon:const Icon(Icons.skip_previous,color:Colors.white)),
                IconButton.filledTonal(tooltip:'القناة التالية',onPressed:()=>_stepChannel(1),
                  icon:const Icon(Icons.skip_next,color:Colors.white)),
              ])),
              if(ready)Positioned(bottom:12,left:20,right:20,child:Row(children:[
                Expanded(child:Text(_selected?.group??'',style:const TextStyle(color:Colors.white70))),
                ValueListenableBuilder<VideoPlayerValue>(valueListenable:player!,builder:(_,value,__)=>IconButton.filledTonal(
                  onPressed:()=>value.isPlaying?player.pause():player.play(),
                  icon:Icon(value.isPlaying?Icons.pause:Icons.play_arrow,color:Colors.white))),
              ])),
            ])
          :Row(children:[
              SizedBox(width:MediaQuery.sizeOf(context).width*.29,child:Container(
                decoration:const BoxDecoration(color:Color(0xFF10101B),border:Border(left:BorderSide(color:Color(0x553F3B64)))),
                child:Column(children:[
                  Padding(padding:const EdgeInsets.fromLTRB(12,12,12,8),child:TextField(
                    controller:_search,onChanged:(v)=>setState(()=>_query=v),
                    style:const TextStyle(color:Colors.white,fontSize:16),
                    decoration:InputDecoration(hintText:'بحث عن قناة',prefixIcon:const Icon(Icons.search,color:Colors.white70),
                      filled:true,fillColor:const Color(0xFF242238),
                      border:OutlineInputBorder(borderRadius:BorderRadius.circular(12),borderSide:BorderSide.none)))),
                  Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:4),child:Row(children:[
                    const Icon(Icons.live_tv,color:Color(0xFFB99AFF),size:18),const SizedBox(width:7),
                    Expanded(child:Text('القنوات ('+channels.length.toString()+')',
                      style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w900))),
                  ])),
                  Expanded(child:channels.isEmpty
                    ?const Center(child:Text('لا توجد قنوات مطابقة',style:TextStyle(color:Colors.white70)))
                    :ListView.builder(itemCount:channels.length,itemBuilder:(context,index){
                      final channel=channels[index];final selected=_selected?.url==channel.url;
                      return Padding(padding:const EdgeInsets.symmetric(horizontal:7,vertical:2),child:Focus(
                        autofocus:index==0&&_selected==null,
                        child:Builder(builder:(context){
                          final focused=Focus.of(context).hasFocus;
                          return Material(color:selected||focused?const Color(0xFF49327A):Colors.transparent,
                            borderRadius:BorderRadius.circular(10),child:InkWell(
                              onTap:()=>_activateChannel(channel),
                              child:Container(padding:const EdgeInsets.symmetric(horizontal:9,vertical:10),
                                decoration:BoxDecoration(borderRadius:BorderRadius.circular(10),
                                  border:Border.all(color:focused?const Color(0xFFFFD88A):Colors.transparent,width:2)),
                                child:Row(children:[
                                  ClipRRect(borderRadius:BorderRadius.circular(6),child:Container(width:34,height:34,color:const Color(0xFF292638),
                                    child:channel.logo.startsWith('http')
                                      ?Image.network(channel.logo,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const Icon(Icons.tv,color:Colors.white70,size:19))
                                      :const Icon(Icons.tv,color:Colors.white70,size:19))),
                                  const SizedBox(width:9),
                                  Expanded(child:Text(channel.name,maxLines:1,overflow:TextOverflow.ellipsis,
                                    style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700,fontSize:14))),
                                  if(selected)const Icon(Icons.equalizer,color:Color(0xFFFFD88A),size:18),
                                ])),
                            ));
                        }),
                      ));
                    })),
                ]))),
              Expanded(child:Stack(fit:StackFit.expand,children:[
                if(ready)VideoPlayer(player!)
                else const Center(child:Icon(Icons.live_tv_rounded,color:Colors.white24,size:110)),
                if(_loading)const Center(child:CircularProgressIndicator(color:Colors.white))
                else if(_error!=null)Center(child:Container(padding:const EdgeInsets.all(22),
                  decoration:BoxDecoration(color:const Color(0xDD171421),borderRadius:BorderRadius.circular(16)),
                  child:Column(mainAxisSize:MainAxisSize.min,children:[
                    const Icon(Icons.error_outline,color:Colors.orangeAccent,size:42),const SizedBox(height:10),
                    Text(_error!,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:16)),
                    const SizedBox(height:12),FilledButton(onPressed:_selected==null?null:()=>_play(_selected!),
                      child:const Text('إعادة المحاولة')),
                  ]))),
                if(_selected!=null)Positioned(right:18,bottom:14,left:18,child:Row(children:[
                  Expanded(child:Text(_selected!.name,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w900,fontSize:17),
                    maxLines:1,overflow:TextOverflow.ellipsis)),
                  if(ready)ValueListenableBuilder<VideoPlayerValue>(valueListenable:player!,builder:(_,value,__)=>IconButton.filledTonal(
                    onPressed:()=>value.isPlaying?player.pause():player.play(),
                    icon:Icon(value.isPlaying?Icons.pause:Icons.play_arrow))),
                  if(ready)IconButton.filledTonal(tooltip:'ملء الشاشة',onPressed:()=>_setFullscreen(true),
                    icon:const Icon(Icons.fullscreen,color:Colors.white)),
                ])),
              ])),
            ])),
      )),
    );
  }
}

class IptvEntertainmentLibraryPage extends StatefulWidget {
  const IptvEntertainmentLibraryPage({super.key});
  @override State<IptvEntertainmentLibraryPage> createState() => _IptvEntertainmentLibraryPageState();
}

class _IptvEntertainmentLibraryPageState extends State<IptvEntertainmentLibraryPage> {
  static const _key = 'fyf_v57_entertainment_items_v1';
  static const _favoriteKey = 'fyf_v57_entertainment_favorites_v1';
  final _url = TextEditingController();
  final _name = TextEditingController();
  final _search = TextEditingController();
  final List<IptvChannel> _items = [];
  final Set<String> _favorites = {};
  static const _tabs = ['الكل', 'قنوات', 'أفلام', 'مسلسلات', 'أنمي', 'المفضلة'];
  bool _loading = true, _busy = false, _cloudSyncing = false;
  String _tab = 'الكل', _query = '';
  String? get _uid => FirebaseAuth.instance.currentUser?.uid;
  String _cloudId(IptvChannel item) => crypto.sha256.convert(utf8.encode(item.source + '|' + item.url)).toString();
  @override void initState() { super.initState(); _load(); }
  @override void dispose() { _url.dispose(); _name.dispose(); _search.dispose(); super.dispose(); }

  String _kind(IptvChannel item) {
    final text = (item.group + ' ' + item.name).toLowerCase();
    if (RegExp(r'أنمي|انمي|anime|cartoon').hasMatch(text)) return 'أنمي';
    if (RegExp(r'مسلسل|مسلسلات|series|season|episode|s[0-9]{1,2}e[0-9]{1,2}|الحلقة').hasMatch(text)) return 'مسلسلات';
    if (RegExp(r'أفلام|افلام|فيلم|movie|movies|cinema|film').hasMatch(text) || RegExp(r'\.(mp4|mkv|avi|mov)(\?|$)', caseSensitive: false).hasMatch(item.url)) return 'أفلام';
    return 'قنوات';
  }
  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is List) _items.addAll(decoded.whereType<Map>().map((e) => IptvChannel.fromJson(Map<String, dynamic>.from(e))));
      }
      _favorites.addAll(p.getStringList(_favoriteKey) ?? const []);
    } catch (e) { debugPrint('V57 library restore failed: $e'); }
    if (mounted) setState(() => _loading = false);
    await _syncFromCloud();
  }
  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(_items.map((e) => e.toJson()).toList()));
    await p.setStringList(_favoriteKey, _favorites.toList());
  }
  Future<void> _syncFromCloud() async {
    final uid = _uid;
    if (uid == null || _cloudSyncing) return;
    _cloudSyncing = true;
    try {
      final snapshot = await FirebaseFirestore.instance.collection('iptvUserLibraries').doc(uid).collection('items').get().timeout(const Duration(seconds: 20));
      final byId = <String, IptvChannel>{for (final item in _items) _cloudId(item): item};
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final item = IptvChannel.fromJson(data);
        if (item.url.isEmpty) continue;
        byId[doc.id] = item;
        if (data['favorite'] == true) _favorites.add(item.id);
      }
      _items..clear()..addAll(byId.values);
      await _save();
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('V57 IPTV cloud restore failed: $e');
    } finally { _cloudSyncing = false; }
  }
  Future<void> _syncToCloud([Iterable<IptvChannel>? selected]) async {
    final uid = _uid;
    if (uid == null) return;
    final items = (selected ?? _items).toList();
    try {
      for (var start = 0; start < items.length; start += 350) {
        final batch = FirebaseFirestore.instance.batch();
        for (final item in items.skip(start).take(350)) {
          final ref = FirebaseFirestore.instance.collection('iptvUserLibraries').doc(uid).collection('items').doc(_cloudId(item));
          batch.set(ref, {...item.toJson(), 'favorite': _favorites.contains(item.id), 'updatedAt': FieldValue.serverTimestamp()});
        }
        await batch.commit();
      }
    } catch (e) {
      debugPrint('V57 IPTV cloud sync failed: $e');
      _toast('تم الحفظ على الجهاز، لكن تعذرت المزامنة السحابية. تحقق من نشر قواعد V57 والاتصال.');
    }
  }
  void _toast(String value) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value))); }

  Future<void> _addUrl() async {
    final uri = Uri.tryParse(_url.text.trim());
    if (uri == null || !{'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) { _toast('أدخل رابط M3U صحيح يبدأ بـ http أو https.'); return; }
    setState(() => _busy = true);
    try {
      final response = await http.get(uri, headers: const {'Accept': 'application/x-mpegURL, text/plain, */*'}).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) throw Exception('HTTP ' + response.statusCode.toString());
      if (response.bodyBytes.length > 64 * 1024 * 1024) throw Exception('القائمة أكبر من 64 ميغابايت.');
      final label = _name.text.trim().isEmpty ? uri.host : _name.text.trim();
      final parsed = IptvPlaylistParser.parse(utf8.decode(response.bodyBytes, allowMalformed: true), source: label, sourceUrl: uri.toString(), baseUri: uri);
      if (parsed.isEmpty) throw Exception('لم نعثر على عناصر M3U صالحة.');
      _items.removeWhere((e) => e.source == label); _items.addAll(parsed);
      await _save(); await _syncToCloud(parsed); _url.clear(); _name.clear();
      _toast('تم استيراد ' + parsed.length.toString() + ' عنصر. راجع التصنيفات التلقائية.');
    } catch (e) { _toast('تعذر استيراد المصدر: ' + e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _importReadyFreePlaylists() async {
    if (_busy) return;
    const sources = <Map<String, String>>[
      {
        'name': 'Legal Free IPTV • قنوات مجانية',
        'url': 'https://biskyt.github.io/legalFreeIPTVplaylist/live.m3u',
      },
      {
        'name': 'Legal Free IPTV • أفلام مجانية',
        'url': 'https://biskyt.github.io/legalFreeIPTVplaylist/movies.m3u',
      },
      {
        'name': 'Legal Free IPTV • مسلسلات مجانية',
        'url': 'https://biskyt.github.io/legalFreeIPTVplaylist/series.m3u',
      },
    ];
    setState(() => _busy = true);
    var imported = 0;
    var failed = 0;
    final changed = <IptvChannel>[];
    try {
      for (final source in sources) {
        try {
          final uri = Uri.parse(source['url']!);
          final response = await http.get(uri, headers: const {
            'Accept': 'application/x-mpegURL, text/plain, */*',
          }).timeout(const Duration(seconds: 30));
          if (response.statusCode != 200) {
            throw Exception('HTTP ${response.statusCode}');
          }
          if (response.bodyBytes.length > 64 * 1024 * 1024) {
            throw Exception('القائمة أكبر من 64 ميغابايت');
          }
          final parsed = IptvPlaylistParser.parse(
            utf8.decode(response.bodyBytes, allowMalformed: true),
            source: source['name']!,
            sourceUrl: uri.toString(),
            baseUri: uri,
          );
          if (parsed.isEmpty) throw Exception('القائمة لا تحتوي عناصر صالحة');
          _items.removeWhere((item) => item.source == source['name']);
          _items.addAll(parsed);
          changed.addAll(parsed);
          imported += parsed.length;
        } catch (error) {
          failed++;
          debugPrint('Ready IPTV import failed for ${source['url']}: $error');
        }
      }
      await _save();
      if (changed.isNotEmpty) await _syncToCloud(changed);
      _toast(
        'استوردت $imported عنصر من المصادر الجاهزة. '
        '${failed > 0 ? 'تعذر تحميل $failed قوائم؛ تحقق من اتصالها.' : 'تم تحديث المكتبة.'}',
      );
    } catch (error) {
      _toast('تعذر حفظ القوائم الجاهزة: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addFile() async {
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['m3u', 'm3u8', 'txt'], withData: true);
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.first; final bytes = file.bytes;
      if (bytes == null) throw Exception('تعذر قراءة الملف.');
      if (bytes.length > 64 * 1024 * 1024) throw Exception('الملف أكبر من 64 ميغابايت.');
      final parsed = IptvPlaylistParser.parse(utf8.decode(bytes, allowMalformed: true), source: file.name);
      if (parsed.isEmpty) throw Exception('الملف لا يحتوي عناصر M3U صالحة.');
      _items.removeWhere((e) => e.source == file.name); _items.addAll(parsed); await _save(); await _syncToCloud(parsed);
      _toast('تمت إضافة ' + parsed.length.toString() + ' عنصر من الملف.');
    } catch (e) { _toast('تعذر استيراد الملف: ' + e.toString()); }
  }
  Future<void> _refresh(String source) async {
    IptvChannel? match;
    for (final item in _items) { if (item.source == source && item.sourceUrl.isNotEmpty) { match = item; break; } }
    if (match == null) { _toast('هذا المصدر ملف محلي؛ أعد استيراد الملف بعد تحديثه.'); return; }
    final uri = Uri.tryParse(match.sourceUrl); if (uri == null || !{'http', 'https'}.contains(uri.scheme)) return;
    setState(() => _busy = true);
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) throw Exception('HTTP ' + response.statusCode.toString());
      if (response.bodyBytes.length > 64 * 1024 * 1024) throw Exception('القائمة أكبر من 64 ميغابايت.');
      final parsed = IptvPlaylistParser.parse(utf8.decode(response.bodyBytes, allowMalformed: true), source: source, sourceUrl: uri.toString(), baseUri: uri);
      if (parsed.isEmpty) throw Exception('القائمة المحدثة فارغة.');
      _items.removeWhere((e) => e.source == source); _items.addAll(parsed); await _save(); await _syncToCloud(parsed);
      _toast('تم تحديث المصدر: ' + parsed.length.toString() + ' عنصر.');
    } catch (e) { _toast('فشل تحديث المصدر: ' + e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  List<IptvChannel> get _visible {
    final q = _query.trim().toLowerCase();
    return _items.where((item) {
      final kind = _kind(item);
      final tabMatch = _tab == 'الكل' || (_tab == 'المفضلة' ? _favorites.contains(item.id) : _tab == kind);
      final queryMatch = q.isEmpty || item.name.toLowerCase().contains(q) || item.group.toLowerCase().contains(q) || item.source.toLowerCase().contains(q);
      return tabMatch && queryMatch;
    }).toList();
  }
  Future<void> _favorite(IptvChannel item) async { setState(() { if (!_favorites.add(item.id)) _favorites.remove(item.id); }); await _save(); await _syncToCloud([item]); }
  Future<void> _remove(IptvChannel item) async {
    setState(() { _items.removeWhere((e) => e.id == item.id && e.source == item.source); _favorites.remove(item.id); });
    await _save();
    final uid = _uid;
    if (uid != null) { try { await FirebaseFirestore.instance.collection('iptvUserLibraries').doc(uid).collection('items').doc(_cloudId(item)).delete(); } catch (e) { debugPrint('V57 IPTV cloud delete failed: $e'); } }
  }
  void _room(IptvChannel item) { Navigator.push(context, MaterialPageRoute(builder: (_) => WatchPartyLobbyPage(initialUrl: item.url, initialName: 'مشاهدة جماعية • ' + item.name, forceDirect: true))); }
  Widget _sources() {
    final sources = _items.map((e) => e.source).where((e) => e.isNotEmpty).toSet().toList()..sort();
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.source_outlined),
        title: Text('مصادري (' + sources.length.toString() + ')'),
        children: sources.map<Widget>((source) {
          final count = _items.where((e) => e.source == source).length;
          return ListTile(
            title: Text(source),
            subtitle: Text(count.toString() + ' عنصر'),
            trailing: IconButton(
              onPressed: _busy ? null : () => _refresh(source),
              icon: const Icon(Icons.refresh_rounded),
            ),
          );
        }).toList(),
      ),
    );
  }
  @override Widget build(BuildContext context) {
    final visible = _visible;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      appBar: AppBar(title: const Text('مكتبة الترفيه V57'), actions: [IconButton(tooltip: 'مزامنة مكتبتي', onPressed: _cloudSyncing ? null : _syncFromCloud, icon: const Icon(Icons.cloud_sync_rounded))]),
      body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(padding: const EdgeInsets.all(14), children: [
        Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF30245F), Color(0xFF17243D), Color(0xFF12424A)])), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.movie_filter_rounded, color: Colors.white, size: 34), const SizedBox(height: 8),
          const Text('كل مكتبتك بمكان واحد', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
          Text(_items.length.toString() + ' عنصر • ' + _items.map((e) => e.source).toSet().length.toString() + ' مصدر', style: const TextStyle(color: Colors.white70)),
          const Text('استورد قوائم M3U المصرّح لك باستخدامها وصنّف محتواها وابنِ مكتبتك الخاصة.', style: TextStyle(color: Colors.white70, height: 1.5)),
        ])),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('إضافة مصدر جديد', style: TextStyle(fontWeight: FontWeight.w900)),
          const Text('تُزامَن روابط القوائم مع حسابك الخاص. لا تستخدم رابطاً يحتوي كلمة مرور أو رمز دخول لا تريد حفظه سحابياً.', style: TextStyle(fontSize: 12, color: Colors.orangeAccent)),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'اسم المصدر (اختياري)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: _url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'رابط M3U / M3U8', hintText: 'https://…', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          FilledButton.icon(onPressed: _busy ? null : _addUrl, icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add_link_rounded), label: Text(_busy ? 'جاري الاستيراد…' : 'استيراد القائمة')),
          OutlinedButton.icon(onPressed: _busy ? null : _addFile, icon: const Icon(Icons.folder_open_rounded), label: const Text('استيراد ملف M3U من الجهاز')),
          OutlinedButton.icon(onPressed: _busy ? null : _importReadyFreePlaylists, icon: const Icon(Icons.public_rounded), label: const Text('استيراد مصادر مجانية جاهزة')),
        ]))),
        _sources(),
        TextField(controller: _search, onChanged: (v) => setState(() => _query = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'ابحث بالاسم أو التصنيف أو المصدر', border: OutlineInputBorder())),
        const SizedBox(height: 10),
        SizedBox(height: 42, child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: _tabs.length, separatorBuilder: (_, __) => const SizedBox(width: 7), itemBuilder: (_, i) => ChoiceChip(label: Text(_tabs[i]), selected: _tab == _tabs[i], onSelected: (_) => setState(() => _tab = _tabs[i])))),
        const SizedBox(height: 10),
        Text('النتائج (' + visible.length.toString() + ')', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        if (visible.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(22), child: Text('ماكو عناصر بهذا التصنيف. أضف رابط قائمة أو غيّر البحث.', textAlign: TextAlign.center)))
        else ...visible.take(300).map((item) => Card(margin: const EdgeInsets.only(bottom: 7), child: ListTile(
          leading: CircleAvatar(child: Icon(_kind(item) == 'أنمي' ? Icons.animation_rounded : _kind(item) == 'أفلام' ? Icons.movie_rounded : _kind(item) == 'مسلسلات' ? Icons.video_library_rounded : Icons.live_tv_rounded)),
          title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(_kind(item) + ' • ' + item.group + ' • ' + item.source, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: PopupMenuButton<String>(onSelected: (v) { if (v == 'favorite') _favorite(item); if (v == 'room') _room(item); if (v == 'delete') _remove(item); }, itemBuilder: (_) => [PopupMenuItem(value: 'favorite', child: Text(_favorites.contains(item.id) ? 'إزالة من المفضلة' : 'إضافة للمفضلة')), const PopupMenuItem(value: 'room', child: Text('إنشاء غرفة مشاهدة')), const PopupMenuItem(value: 'delete', child: Text('حذف من مكتبتي'))]),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => IptvPlayerPage(channel: item))),
        ))),
        if (visible.length > 300) const Text('نعرض أول 300 نتيجة للحفاظ على سرعة الصفحة. استخدم البحث للتصفية.'),
        const Padding(padding: EdgeInsets.only(top: 12), child: Text('تُحفظ المكتبة محلياً وتُزامَن مع حسابك بعد نشر قواعد V57. التصنيف يعتمد على أسماء المجموعات والعناصر في القائمة وقد يحتاج تصحيحاً إذا كانت بيانات المصدر غير واضحة. تشغيل الصيغ يعتمد على دعم الجهاز والمشغّل والمصدر.', style: TextStyle(fontSize: 12, color: Colors.grey, height: 1.5))),
      ]),
    ));
  }
}
