import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';
import 'cinema_hub.dart';
import 'v22_cinema_discovery.dart';
import 'v59_vod_cinema_library.dart';
import 'watch_party.dart';
import 'universal_media_player.dart';

const _col='cinemaCatalog', _accent=Color(0xFFB68CFF), _gold=Color(0xFFFFD88A);
// Keep the catalogue query on Firestore's automatic single-field index.
// Results are sorted locally in _Library, avoiding a composite-index permission dependency.
Stream<QuerySnapshot<Map<String,dynamic>>> _items()=>FirebaseFirestore.instance.collection(_col).where('status',isEqualTo:'published').snapshots();
Future<void> _details(BuildContext c,QueryDocumentSnapshot<Map<String,dynamic>> d,{bool tvMode=false}) async {
 final data=d.data();
 if((data['ageRating']??'عام')=='18+'){
  final allowed=await showDialog<bool>(context:c,builder:(ctx)=>AlertDialog(
   title:const Text('محتوى للبالغين +18'),
   content:const Text('هذا العمل مصنّف للبالغين. هل تؤكد أنك بعمر 18 سنة أو أكثر؟ هذا تأكيد ذاتي وليس تحققاً رسمياً من العمر.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('رجوع')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('أنا +18، متابعة'))],
  ));
  if(allowed!=true)return;
 }
 if(!c.mounted)return;
 Navigator.push(c,MaterialPageRoute(builder:(_)=>CinemaTitleV68(id:d.id,data:data,tvMode:tvMode)));
}
Widget _fallback()=>const ColoredBox(color:Color(0xFF211C38),child:Center(child:Icon(Icons.movie,size:48,color:_accent)));
bool _isHttpUrl(String value){final u=Uri.tryParse(value.trim());return u!=null&&{'http','https'}.contains(u.scheme)&&u.host.isNotEmpty;}

class CinemaV68Page extends StatefulWidget{const CinemaV68Page({super.key,this.tvMode=false});final bool tvMode;@override State<CinemaV68Page> createState()=>_CinemaV68PageState();}
class _CinemaV68PageState extends State<CinemaV68Page>{
 int tab=0;final labels=['المكتبة','محتوى مجاني','الحلقات','التقييمات','المشغل','المشاهدة','المجتمع','التقويم','الإدارة'];
 @override Widget build(BuildContext c)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(
 appBar:AppBar(title:const Text('سينما عالم الفريدو وفاطمه'),actions:[
  if(!widget.tvMode)IconButton(icon:const Icon(Icons.link),tooltip:'تشغيل رابط من أي سيرفر',onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const UniversalMediaPlayerPage()))),
  if(!widget.tvMode)IconButton(icon:const Icon(Icons.groups),tooltip:'غرف المشاهدة',onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const WatchPartyLobbyPage()))),
  if(!widget.tvMode)PopupMenuButton<String>(onSelected:(v){Widget? p;if(v=='old')p=const CinemaHubPage();if(v=='vod')p=const VodCinemaLibraryPage();if(v=='new')p=const V22CinemaDiscoveryPage();if(p!=null)Navigator.push(c,MaterialPageRoute(builder:(_)=>p!));},itemBuilder:(_)=>const [PopupMenuItem(value:'old',child:Text('المكتبة المفتوحة القديمة')),PopupMenuItem(value:'vod',child:Text('مصادري الخاصة')),PopupMenuItem(value:'new',child:Text('اكتشاف الأعمال الحديثة'))])
 ]),
 body:Column(children:[
  Container(margin:const EdgeInsets.all(12),padding:const EdgeInsets.all(16),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),gradient:const LinearGradient(colors:[Color(0xFF35205E),Color(0xFF14172E),Color(0xFF174455)])),child:const Row(children:[Icon(Icons.movie_filter,color:_gold,size:34),SizedBox(width:12),Expanded(child:Text('أفلام عربية وأجنبية • مسلسلات • أنمي • تقييمات • حلقات • مشاهدة جماعية',style:TextStyle(color:Colors.white,fontWeight:FontWeight.bold)))])),
  SizedBox(height:widget.tvMode?58:46,child:ListView(scrollDirection:Axis.horizontal,children:List.generate(widget.tvMode?3:labels.length,(i){final label=widget.tvMode?const ['المكتبة','متابعة المشاهدة','المفضلة'][i]:labels[i];return Padding(padding:const EdgeInsets.symmetric(horizontal:4),child:ChoiceChip(label:Text(label),selected:tab==i,onSelected:(_)=>setState(()=>tab=i)));}))),
  Expanded(child:IndexedStack(index:tab,children:widget.tvMode?const [_Library(tvMode:true),_PlayerIndex(tvMode:true),_Library(tvMode:true,favoritesOnly:true)]:const [_Library(),_OpenCatalog(),_EpisodeIndex(),_RatingIndex(),_PlayerIndex(),_WatchIndex(),_CommunityIndex(),_CalendarIndex(),_AdminIndex()])),
 ])));
}
class _Library extends StatefulWidget{
 const _Library({this.tvMode=false,this.favoritesOnly=false});final bool tvMode,favoritesOnly;
 @override State<_Library> createState()=>_LibraryState();
}
class _LibraryState extends State<_Library>{
 final search=TextEditingController();
 final FocusNode _tvFirstPosterFocus=FocusNode(debugLabel:'LoveVerse first movie poster');
 String type='الكل';
 bool adultUnlocked=false,onlyFavorites=false;
 static const types=['الكل','فيلم','مسلسل','أنمي','فيلم عربي','فيلم أجنبي','وثائقي'];
 String query='';
 @override void initState(){super.initState();onlyFavorites=widget.favoritesOnly;}
 @override void dispose(){search.dispose();_tvFirstPosterFocus.dispose();super.dispose();}
 Future<void> _unlockAdults() async{
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
   title:const Text('فتح تصنيف +18'),
   content:const Text('سيظهر فقط المحتوى الذي صنّفه مدير المكتبة +18. هل تؤكد أن عمرك 18 سنة أو أكثر؟ التأكيد الذاتي لا يُعدّ تحققاً رسمياً من العمر.'),
   actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('تأكيد +18'))],
  ));
  if(mounted&&ok==true)setState(()=>adultUnlocked=true);
 }
 Future<void> _toggleFavorite(String id,Map<String,dynamic> data) async{
  final uid=FirebaseAuth.instance.currentUser?.uid;
  if(uid==null){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('سجّل الدخول حتى تحفظ المفضلة.')));return;}
  final ref=FirebaseFirestore.instance.collection('users').doc(uid).collection('cinemaFavorites').doc(id);
  try{
   final old=await ref.get();
   if(old.exists){await ref.delete();}
   else{await ref.set({'title':(data['title']??'').toString(),'year':(data['year']??'').toString(),'addedAt':FieldValue.serverTimestamp()});}
  }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تعذر تحديث المفضلة. تحقق من اتصالك وقواعد Firestore.')));}
 }
 @override Widget build(BuildContext c){
  final uid=FirebaseAuth.instance.currentUser?.uid;
  final favRef=uid==null?null:FirebaseFirestore.instance.collection('users').doc(uid).collection('cinemaFavorites');
  return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
   stream:_items(),
   builder:(c,s){
    if(s.hasError)return const Center(child:Text('تعذر تحميل المكتبة. راجع اتصال Firestore وقواعده.'));
    if(!s.hasData)return const Center(child:CircularProgressIndicator());
    final favStream=favRef?.snapshots();
    return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
     stream:favStream,
     builder:(c,f){
      final favoriteIds=(f.data?.docs??[]).map((d)=>d.id).toSet();
      final docs=s.data!.docs.where((d){
       final x=d.data(),title=(x['title']??'').toString().toLowerCase(),original=(x['originalTitle']??'').toString().toLowerCase();
       final adult=(x['ageRating']??'عام')=='18+';
       if(adult&&!adultUnlocked)return false;
       if(onlyFavorites&&!favoriteIds.contains(d.id))return false;
       if(type!='الكل'&&(x['type']??'فيلم')!=type)return false;
       if(query.isNotEmpty&&!title.contains(query.toLowerCase())&&!original.contains(query.toLowerCase()))return false;
       return true;
      }).toList()..sort((a,b)=>(b.data()['year']??'').toString().compareTo((a.data()['year']??'').toString()));
      return Column(children:[
       Padding(padding:const EdgeInsets.fromLTRB(12,10,12,5),child:Focus(
        onKeyEvent:(node,event){
         if(widget.tvMode && event is KeyDownEvent && event.logicalKey==LogicalKeyboardKey.arrowDown){
          _tvFirstPosterFocus.requestFocus();
          return KeyEventResult.handled;
         }
         return KeyEventResult.ignored;
        },
        child:TextField(
         controller:search,onChanged:(v)=>setState(()=>query=v),
         decoration:InputDecoration(hintText:'ابحث باسم الفيلم أو المسلسل أو الأنمي',prefixIcon:const Icon(Icons.search),suffixIcon:query.isEmpty?null:IconButton(onPressed:(){setState((){search.clear();query='';});},icon:const Icon(Icons.close)),filled:true,fillColor:const Color(0xFF242039),border:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide.none)),
        ),
       )),
       SizedBox(height:44,child:ListView(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:8),children:[
        ...types.map((x)=>Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:ChoiceChip(label:Text(x),selected:type==x,onSelected:(_)=>setState(()=>type=x)))),
       ])),
       Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:4),child:Row(children:[
        FilterChip(avatar:const Icon(Icons.favorite,size:16),label:const Text('مفضلاتي'),selected:onlyFavorites,onSelected:(v)=>setState(()=>onlyFavorites=v)),
        const SizedBox(width:8),
        FilterChip(avatar:const Icon(Icons.lock_outline,size:16),label:Text(adultUnlocked?'+18 مفتوح':'إظهار +18'),selected:adultUnlocked,onSelected:(v){if(v){_unlockAdults();}else{setState(()=>adultUnlocked=false);}}),
        const Spacer(),Text('${docs.length} عمل',style:const TextStyle(color:Colors.white60,fontSize:12)),
       ])),
       Expanded(child:docs.isEmpty?Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Icon(Icons.movie_filter_outlined,size:48,color:_accent),const SizedBox(height:10),
        Text(onlyFavorites?'ما عندك أعمال محفوظة بالمفضلة.':query.isNotEmpty?'ما لقينا نتائج مطابقة.':'المكتبة فارغة حالياً.',style:const TextStyle(color:Colors.white70)),
        if(query.isNotEmpty||onlyFavorites)TextButton(onPressed:(){setState((){query='';onlyFavorites=false;search.clear();});},child:const Text('مسح الفلاتر')),
       ])):GridView.builder(
        padding:EdgeInsets.fromLTRB(widget.tvMode?18:10,6,widget.tvMode?18:10,14),itemCount:docs.length,
         gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: widget.tvMode ? 5 : 2, childAspectRatio: widget.tvMode ? 0.82 : 0.66, crossAxisSpacing: widget.tvMode ? 14.0 : 9.0, mainAxisSpacing: widget.tvMode ? 14.0 : 9.0),
        itemBuilder:(c,i){
         final d=docs[i],x=d.data(),p=(x['posterUrl']??'').toString(),isFav=favoriteIds.contains(d.id),adult=(x['ageRating']??'عام')=='18+';
         return Focus(
          autofocus:widget.tvMode&&i==0,
          focusNode:widget.tvMode&&i==0?_tvFirstPosterFocus:null,
          child:Card(clipBehavior:Clip.antiAlias,color:const Color(0xFF211C38),child:InkWell(onTap:()=>_details(c,d,tvMode:widget.tvMode),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Expanded(child:Stack(fit:StackFit.expand,children:[
           p.startsWith('https://')?Image.network(p,fit:BoxFit.cover,errorBuilder:(_,__,___)=>_fallback()):_fallback(),
           Positioned(top:6,left:6,child:IconButton.filledTonal(onPressed:()=>_toggleFavorite(d.id,x),icon:Icon(isFav?Icons.favorite:Icons.favorite_border,color:isFav?Colors.pinkAccent:Colors.white),tooltip:isFav?'إزالة من المفضلة':'أضف للمفضلة')),
           if(adult)const Positioned(top:8,right:8,child:Text('+18',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w900,backgroundColor:Colors.red))),
          ])),
          Padding(padding:const EdgeInsets.fromLTRB(8,7,8,9),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
           Text((x['title']??'عمل بدون عنوان').toString(),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold)),
           const SizedBox(height:3),Text('${(x['type']??'فيلم')} • ${(x['year']??'غير محدد')}',style:const TextStyle(color:Colors.white60,fontSize:11)),
          ])),
         ]))));
        },
       )),
      ]);
     },
    );
   },
  );
 }
}
List<Map<String,String>> _cinemaSources(Map<String,dynamic> data){
 final raw=data['sources'];final out=<Map<String,String>>[];
 if(raw is List){for(final item in raw){if(item is Map){final name=(item['name']??'سيرفر').toString().trim(),url=(item['url']??'').toString().trim();if(name.isNotEmpty&&_isHttpUrl(url))out.add({'name':name,'url':url});}}}
 final legacy=(data['sourceUrl']??'').toString().trim();
 if(_isHttpUrl(legacy)&&!out.any((x)=>x['url']==legacy))out.insert(0,{'name':(data['sourceName']??'المصدر الأساسي').toString(),'url':legacy});
 return out;
}
bool _looksLikeDirectMedia(String url)=>RegExp(r'\.(mp4|m3u8|m4v|webm|mov|mkv|mpd|ts)(\?|#|$)',caseSensitive:false).hasMatch(url);

class CinemaTitleV68 extends StatelessWidget{
 const CinemaTitleV68({super.key,required this.id,required this.data,this.tvMode=false});final String id;final Map<String,dynamic> data;final bool tvMode;
 CollectionReference<Map<String,dynamic>> get eps=>FirebaseFirestore.instance.collection(_col).doc(id).collection('episodes');
 CollectionReference<Map<String,dynamic>> get rates=>FirebaseFirestore.instance.collection(_col).doc(id).collection('ratings');
 CollectionReference<Map<String,dynamic>> get comments=>FirebaseFirestore.instance.collection(_col).doc(id).collection('comments');
 bool get _isFounder=>FirebaseAuth.instance.currentUser?.email?.toLowerCase()=='husinalzerjaoe@gmail.com';
 Future<void> _editMainSource(BuildContext c)async{
  final source=TextEditingController(text:(data['sourceUrl']??'').toString()),name=TextEditingController(text:(data['sourceName']??'').toString()),kind=TextEditingController(text:(data['sourceType']??'').toString()),sub=TextEditingController(text:(data['subtitleUrl']??'').toString()),servers=TextEditingController(text:_cinemaSources(data).where((x)=>x['url']!=(data['sourceUrl']??'').toString()).map((x)=>'${x['name']} | ${x['url']}').join('\n'));
  final ok=await showDialog<bool>(context:c,builder:(x)=>AlertDialog(title:const Text('تعديل مصدر العمل'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:source,decoration:const InputDecoration(labelText:'رابط التشغيل الجديد')),TextField(controller:name,decoration:const InputDecoration(labelText:'اسم المصدر')),TextField(controller:kind,decoration:const InputDecoration(labelText:'نوع المصدر')),TextField(controller:sub,decoration:const InputDecoration(labelText:'رابط الترجمة (اختياري)')),TextField(controller:servers,minLines:3,maxLines:7,decoration:const InputDecoration(labelText:'سيرفرات إضافية — كل سطر: الاسم | الرابط',hintText:'Vidhide | https://...\nVidmoly | https://...\nVipserver | https://...'))])),actions:[TextButton(onPressed:()=>Navigator.pop(x,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(x,true),child:const Text('حفظ'))]));
  if(ok==true){final u=source.text.trim(),su=sub.text.trim();final extra=<Map<String,String>>[];for(final line in servers.text.split('\n')){final parts=line.split('|');if(parts.length>=2){final n=parts.first.trim(),link=parts.skip(1).join('|').trim();if(n.isNotEmpty&&_isHttpUrl(link))extra.add({'name':n,'url':link});}}if((u.isNotEmpty&&!_isHttpUrl(u))||(su.isNotEmpty&&!_isHttpUrl(su))||servers.text.split('\n').any((line)=>line.trim().isNotEmpty&&!line.contains('|'))){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('استخدم رابط HTTP أو HTTPS صحيح')));}else{await FirebaseFirestore.instance.collection(_col).doc(id).update({'sourceUrl':u,'sourceName':name.text.trim(),'sourceType':kind.text.trim(),'subtitleUrl':su,'sources':[if(u.isNotEmpty){'name':name.text.trim().isEmpty?'المصدر الأساسي':name.text.trim(),'url':u},...extra],'updatedAt':FieldValue.serverTimestamp()});ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('تم تحديث مصدر العمل')));}}
  source.dispose();name.dispose();kind.dispose();sub.dispose();servers.dispose();
 }
 Future<void> _openCinemaSource(BuildContext c,Map<String,String> source)async{
  final link=source['url']??'';if(!_isHttpUrl(link))return;
  if(_looksLikeDirectMedia(link)){
   await Navigator.push(c,MaterialPageRoute(builder:(_)=>CinemaPlayerV68(url:link,title:(data['title']??'').toString(),titleId:id,subtitleUrl:(data['subtitleUrl']??'').toString(),tvMode:tvMode)));
  }else{
   await Navigator.push(c,MaterialPageRoute(builder:(_)=>UniversalMediaPlayerPage(initialUrl:link)));
  }
 }
 Future<void> _removeMainSource(BuildContext c)async{
  final ok=await showDialog<bool>(context:c,builder:(x)=>AlertDialog(title:const Text('حذف مصدر التشغيل؟'),content:const Text('سيُحذف رابط التشغيل فقط، ويبقى الفيلم وصوره وتقييماته في المكتبة.'),actions:[TextButton(onPressed:()=>Navigator.pop(x,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(x,true),child:const Text('حذف المصدر'))]));
  if(ok==true){await FirebaseFirestore.instance.collection(_col).doc(id).update({'sourceUrl':'','sourceName':'','sourceType':'','updatedAt':FieldValue.serverTimestamp()});if(c.mounted)ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('تم حذف رابط التشغيل مع إبقاء العمل')));}
 }
 Future<void> _editEpisode(BuildContext c,QueryDocumentSnapshot<Map<String,dynamic>> episode)async{
  final d=episode.data(),t=TextEditingController(text:(d['title']??'').toString()),u=TextEditingController(text:(d['sourceUrl']??'').toString()),sub=TextEditingController(text:(d['subtitleUrl']??'').toString()),season=TextEditingController(text:(d['season']??1).toString()),number=TextEditingController(text:(d['episode']??1).toString()),servers=TextEditingController(text:_cinemaSources(d).where((x)=>x['url']!=(d['sourceUrl']??'').toString()).map((x)=>'${x['name']} | ${x['url']}').join('\\n'));
  final ok=await showDialog<bool>(context:c,builder:(x)=>AlertDialog(title:const Text('تعديل الحلقة ومصادرها'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:t,decoration:const InputDecoration(labelText:'اسم الحلقة')),TextField(controller:season,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'الموسم')),TextField(controller:number,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'رقم الحلقة')),TextField(controller:u,decoration:const InputDecoration(labelText:'رابط التشغيل الأساسي')),TextField(controller:sub,decoration:const InputDecoration(labelText:'رابط الترجمة')),TextField(controller:servers,minLines:3,maxLines:7,decoration:const InputDecoration(labelText:'سيرفرات إضافية — الاسم | الرابط'))])),actions:[TextButton(onPressed:()=>Navigator.pop(x,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(x,true),child:const Text('حفظ'))]));
  if(ok==true){final url=u.text.trim(),subtitle=sub.text.trim(),extra=<Map<String,String>>[];for(final line in servers.text.split('\\n')){final parts=line.split('|');if(parts.length>=2&&parts.first.trim().isNotEmpty&&_isHttpUrl(parts.skip(1).join('|').trim()))extra.add({'name':parts.first.trim(),'url':parts.skip(1).join('|').trim()});}if(t.text.trim().isEmpty||(url.isNotEmpty&&!_isHttpUrl(url))||(subtitle.isNotEmpty&&!_isHttpUrl(subtitle))||servers.text.split('\\n').any((x)=>x.trim().isNotEmpty&&!x.contains('|'))){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('تحقق من الاسم والروابط')));}else{await episode.reference.update({'title':t.text.trim(),'season':int.tryParse(season.text)??1,'episode':int.tryParse(number.text)??1,'sourceUrl':url,'subtitleUrl':subtitle,'sources':[if(url.isNotEmpty){'name':'المصدر الأساسي','url':url},...extra]});}}
  t.dispose();u.dispose();sub.dispose();season.dispose();number.dispose();servers.dispose();
 }
 Future<void> _openEpisodeSources(BuildContext c,Map<String,dynamic> episode,String episodeTitle)async{
  final options=_cinemaSources(episode);if(options.isEmpty){ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('لا توجد مصادر لهذه الحلقة')));return;}
  if(options.length==1){final source=options.first,link=source['url']!;if(_looksLikeDirectMedia(link)){await Navigator.push(c,MaterialPageRoute(builder:(_)=>CinemaPlayerV68(url:link,title:episodeTitle,titleId:id,subtitleUrl:(episode['subtitleUrl']??'').toString(),tvMode:tvMode)));}else{await Navigator.push(c,MaterialPageRoute(builder:(_)=>UniversalMediaPlayerPage(initialUrl:link)));}return;}
  await showModalBottomSheet<void>(context:c,builder:(ctx)=>Directionality(textDirection:TextDirection.rtl,child:SafeArea(child:ListView(shrinkWrap:true,children:[const ListTile(title:Text('اختار سيرفر الحلقة')), ...options.map((source)=>ListTile(leading:const Icon(Icons.play_circle_outline),title:Text(source['name']!),onTap:(){Navigator.pop(ctx);final link=source['url']!;if(_looksLikeDirectMedia(link)){Navigator.push(c,MaterialPageRoute(builder:(_)=>CinemaPlayerV68(url:link,title:episodeTitle,titleId:id,subtitleUrl:(episode['subtitleUrl']??'').toString(),tvMode:tvMode)));}else{Navigator.push(c,MaterialPageRoute(builder:(_)=>UniversalMediaPlayerPage(initialUrl:link)));}}))]))));
 }
 Future<void> _deleteEpisode(BuildContext c,QueryDocumentSnapshot<Map<String,dynamic>> episode)async{
  final ok=await showDialog<bool>(context:c,builder:(x)=>AlertDialog(title:const Text('حذف الحلقة؟'),content:Text('سيتم حذف الحلقة "'+(episode.data()['title']??'').toString()+'" فقط.'),actions:[TextButton(onPressed:()=>Navigator.pop(x,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(x,true),child:const Text('حذف'))]));
  if(ok==true)await episode.reference.delete();
 }
 Future<void> rate(BuildContext c)async{
 final uid=FirebaseAuth.instance.currentUser?.uid;if(uid==null)return;int score=8;final review=TextEditingController();final old=await rates.doc(uid).get();
 if(old.exists){score=(old.data()?['score'] as num?)?.toInt()??8;review.text=(old.data()?['review']??'').toString();}
 final ok=await showDialog<bool>(context:c,builder:(ctx)=>StatefulBuilder(builder:(ctx,set)=>AlertDialog(title:const Text('تقييم من 10'),content:Column(mainAxisSize:MainAxisSize.min,children:[Slider(value:score.toDouble(),min:1,max:10,divisions:9,onChanged:(v)=>set(()=>score=v.round())),Text(score.toString()+' / 10'),TextField(controller:review,maxLength:500,maxLines:3)]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حفظ'))])));
 if(ok==true)await rates.doc(uid).set({'userId':uid,'score':score,'review':review.text.trim(),'createdAt':old.exists?(old.data()?['createdAt']??FieldValue.serverTimestamp()):FieldValue.serverTimestamp(),'updatedAt':FieldValue.serverTimestamp()});review.dispose();
 }
 Future<void> addComment(BuildContext c)async{final uid=FirebaseAuth.instance.currentUser?.uid;if(uid==null)return;final t=TextEditingController();final ok=await showDialog<bool>(context:c,builder:(x)=>AlertDialog(title:const Text('تعليق'),content:TextField(controller:t,maxLength:500,maxLines:3),actions:[TextButton(onPressed:()=>Navigator.pop(x,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(x,true),child:const Text('نشر'))]));if(ok==true&&t.text.trim().isNotEmpty)await comments.add({'userId':uid,'text':t.text.trim(),'createdAt':FieldValue.serverTimestamp()});t.dispose();}
 Future<void> addEpisode(BuildContext c)async{final t=TextEditingController(),u=TextEditingController(),sub=TextEditingController(),s=TextEditingController(text:'1'),n=TextEditingController(text:'1');final ok=await showDialog<bool>(context:c,builder:(x)=>AlertDialog(title:const Text('إضافة حلقة'),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:t,decoration:const InputDecoration(labelText:'اسم الحلقة')),TextField(controller:s,decoration:const InputDecoration(labelText:'الموسم')),TextField(controller:n,decoration:const InputDecoration(labelText:'رقم الحلقة')),TextField(controller:u,decoration:const InputDecoration(labelText:'رابط HTTPS')),TextField(controller:sub,decoration:const InputDecoration(labelText:'رابط ترجمة SRT/VTT (اختياري)'))]),actions:[TextButton(onPressed:()=>Navigator.pop(x,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(x,true),child:const Text('إضافة'))]));if(ok==true&&t.text.trim().isNotEmpty&&u.text.startsWith('https://')&&(sub.text.trim().isEmpty||sub.text.trim().startsWith('https://')))await eps.add({'title':t.text.trim(),'season':int.tryParse(s.text)??1,'episode':int.tryParse(n.text)??1,'sourceUrl':u.text.trim(),'subtitleUrl':sub.text.trim(),'createdAt':FieldValue.serverTimestamp()});t.dispose();u.dispose();sub.dispose();s.dispose();n.dispose();}
 @override Widget build(BuildContext c)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:Text((data['title']??'تفاصيل العمل').toString()),actions:[IconButton(onPressed:()=>rate(c),icon:const Icon(Icons.star,color:_gold)),if(_isFounder)IconButton(onPressed:()=>addEpisode(c),icon:const Icon(Icons.playlist_add)),if(_isFounder)PopupMenuButton<String>(onSelected:(v){if(v=='edit')_editMainSource(c);if(v=='remove')_removeMainSource(c);},itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('تغيير مصدر الفيلم')),PopupMenuItem(value:'remove',child:Text('حذف مصدر الفيلم'))])]),body:ListView(padding:const EdgeInsets.all(14),children:[
 ClipRRect(borderRadius:BorderRadius.circular(16),child:AspectRatio(aspectRatio:16/8,child:((data['backdropUrl']??data['posterUrl'])??'').toString().startsWith('https://')?Image.network((data['backdropUrl']??data['posterUrl']).toString(),fit:BoxFit.cover,errorBuilder:(_,__,___)=>_fallback()):_fallback())),
 Text((data['title']??'').toString(),style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold)),Text((data['originalTitle']??'').toString()+' • '+(data['year']??'').toString()+' • '+(data['type']??'').toString()),Text((data['description']??'').toString()),
 StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:rates.snapshots(),builder:(c,s){final r=s.data?.docs??[];final avg=r.isEmpty?0.0:r.fold<double>(0,(v,d)=>v+((d.data()['score'] as num?)?.toDouble()??0))/r.length;return ListTile(leading:const Icon(Icons.star,color:_gold),title:Text(r.isEmpty?'لا توجد تقييمات':avg.toStringAsFixed(1)+' / 10'),subtitle:Text(r.length.toString()+' تقييم'),trailing:TextButton(onPressed:()=>rate(c),child:const Text('قيّم')));}),
 if(_cinemaSources(data).isNotEmpty)...[
 const Padding(padding:EdgeInsets.only(top:14,bottom:8),child:Text('اختر سيرفر المشاهدة',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold))),
 Wrap(spacing:8,runSpacing:8,children:_cinemaSources(data).map((source)=>FilledButton.tonalIcon(onPressed:()=>_openCinemaSource(c,source),icon:const Icon(Icons.play_circle_outline),label:Text(source['name']??'سيرفر'))).toList()),
 if(!tvMode&&_cinemaSources(data).any((x)=>_looksLikeDirectMedia(x['url']??'')))OutlinedButton.icon(onPressed:(){final direct=_cinemaSources(data).firstWhere((x)=>_looksLikeDirectMedia(x['url']??''));Navigator.push(c,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:direct['url']!,initialName:(data['title']??'').toString(),cinemaMode:true,forceDirect:true)));},icon:const Icon(Icons.groups),label:const Text('شاهد مع الأصدقاء'))
 ],
 if(_isFounder)Align(alignment:AlignmentDirectional.centerStart,child:TextButton.icon(onPressed:()=>_editMainSource(c),icon:const Icon(Icons.add_link),label:const Text('إدارة وإضافة سيرفرات'))),
 Row(children:[const Expanded(child:Text('المواسم والحلقات',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold))),if(FirebaseAuth.instance.currentUser?.email?.toLowerCase()=='husinalzerjaoe@gmail.com')TextButton(onPressed:()=>addEpisode(c),child:const Text('إضافة حلقة'))]),
 StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:eps.snapshots(),builder:(c,s){if(!s.hasData)return const Center(child:CircularProgressIndicator());final rows=[...s.data!.docs]..sort((a,b){final x=a.data(),y=b.data();final z=((x['season'] as num?)?.toInt()??1).compareTo((y['season'] as num?)?.toInt()??1);return z!=0?z:((x['episode'] as num?)?.toInt()??1).compareTo((y['episode'] as num?)?.toInt()??1);});return Column(children:rows.asMap().entries.map((e){final x=e.value.data();return ListTile(title:Text((x['title']??'حلقة').toString()),subtitle:Text('الموسم '+(x['season']??1).toString()+' • الحلقة '+(x['episode']??e.key+1).toString()),trailing:_isFounder?PopupMenuButton<String>(onSelected:(v){if(v=='edit')_editEpisode(c,e.value);if(v=='delete')_deleteEpisode(c,e.value);},itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('تعديل رابط الحلقة')),PopupMenuItem(value:'delete',child:Text('حذف الحلقة'))]):null,onTap:()=>_openEpisodeSources(c,x,(data['title']??'').toString()+' — '+(x['title']??'').toString()));}).toList());}),
 Row(children:[const Expanded(child:Text('نقاشات الأعضاء')),TextButton(onPressed:()=>addComment(c),child:const Text('أضف تعليق'))]),
 StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:comments.orderBy('createdAt',descending:true).limit(40).snapshots(),builder:(c,s)=>Column(children:(s.data?.docs??[]).map((d)=>ListTile(leading:const Icon(Icons.forum),title:Text((d.data()['text']??'').toString()))).toList())),
 ])));
}

class CinemaPlayerV68 extends StatefulWidget{const CinemaPlayerV68({super.key,required this.url,required this.title,this.titleId,this.subtitleUrl,this.episodes=const [],this.index=0,this.tvMode=false});final String url,title;final bool tvMode;final String? titleId;final String? subtitleUrl;final List<QueryDocumentSnapshot<Map<String,dynamic>>> episodes;final int index;@override State<CinemaPlayerV68> createState()=>_CinemaPlayerV68State();}
class _CinemaPlayerV68State extends State<CinemaPlayerV68>{VideoPlayerController? v;String? error;bool busy=true;double speed=1;late int current;late String url,title;String? activeSubtitleUrl;DateTime _lastProgressSave=DateTime.fromMillisecondsSinceEpoch(0);bool _savingProgress=false;bool autoPlayNext=true,_autoAdvanceTriggered=false;bool _tvControlsVisible=true;Timer? _tvControlsTimer;final FocusNode _tvPlayerFocus=FocusNode(debugLabel:'TV player controls');List<_SubtitleCue> _subtitleCues=[];String _activeSubtitle='';
 @override void initState(){super.initState();current=widget.index;url=widget.url;title=widget.title;activeSubtitleUrl=widget.subtitleUrl;init();}
 Future<void> init()async{
  Object? lastError;
  const headerSets=<Map<String,String>>[
   {'User-Agent':'Mozilla/5.0 (Linux; Android 11) AppleWebKit/537.36 Chrome/120.0 Safari/537.36','Accept':'*/*'},
   <String,String>{},
  ];
  try{
   VideoPlayerController? readyController;
   for(final headers in headerSets){
    final candidate=VideoPlayerController.networkUrl(Uri.parse(url),httpHeaders:headers);
    v=candidate;
    try{
     await candidate.initialize().timeout(const Duration(seconds:35));
     readyController=candidate;
     break;
    }catch(e){
     lastError=e;
     await candidate.dispose();
     if(identical(v,candidate))v=null;
    }
   }
   if(readyController==null)throw Exception('تعذر تشغيل المصدر بعد تجربة الاتصال بالترويسات وبدونها: $lastError');
   final x=readyController;
   if(activeSubtitleUrl!=null&&activeSubtitleUrl!.startsWith('https://'))await _loadSubtitles(activeSubtitleUrl!);
   if(widget.titleId!=null){
    try{
     final uid=FirebaseAuth.instance.currentUser?.uid;
     if(uid!=null){
      final saved=await FirebaseFirestore.instance.collection('users').doc(uid).collection('cinemaProgress').doc(widget.titleId).get();
      final ms=(saved.data()?['positionMs'] as num?)?.toInt()??0;
      if(ms>5000&&ms<x.value.duration.inMilliseconds-10000)await x.seekTo(Duration(milliseconds:ms));
     }
    }catch(e){debugPrint('Cinema resume position unavailable: $e');}
   }
   x.addListener(_onPlaybackProgress);
   await x.play();
   if(mounted){setState(()=>error=null);if(widget.tvMode)_scheduleTvControlsHide();}
  }catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 void _onPlaybackProgress(){final player=v;if(player==null||!player.value.isInitialized)return;if(widget.tvMode&&!player.value.isPlaying&&!_tvControlsVisible){_tvControlsTimer?.cancel();if(mounted)setState(()=>_tvControlsVisible=true);}final pos=player.value.position;String caption='';for(final cue in _subtitleCues){if(pos>=cue.start&&pos<=cue.end){caption=cue.text;break;}}if(caption!=_activeSubtitle&&mounted)setState(()=>_activeSubtitle=caption);if(DateTime.now().difference(_lastProgressSave)>=const Duration(seconds:15)){_saveProgress();}final duration=player.value.duration;if(autoPlayNext&&widget.episodes.isNotEmpty&&current+1<widget.episodes.length&&duration>Duration.zero&&duration-pos<=const Duration(seconds:2)&&!_autoAdvanceTriggered){_autoAdvanceTriggered=true;Future<void>.delayed(const Duration(milliseconds:500),(){if(mounted)select(current+1);});}}
 Future<void> _loadSubtitles(String subtitleUrl)async{try{final response=await http.get(Uri.parse(subtitleUrl)).timeout(const Duration(seconds:15));if(response.statusCode<200||response.statusCode>=300)return;final raw=utf8.decode(response.bodyBytes,allowMalformed:true).replaceAll('\r','');final blocks=raw.split(RegExp(r'\n\s*\n'));final cues=< _SubtitleCue>[];final timing=RegExp(r'(?:(\d{1,2}):)?(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(?:(\d{1,2}):)?(\d{2}):(\d{2})[,.](\d{3})');for(final block in blocks){final lines=block.split('\n');final index=lines.indexWhere((line)=>timing.hasMatch(line));if(index<0||index+1>=lines.length)continue;final match=timing.firstMatch(lines[index])!;int ms(int h,int m,int s,int milli)=>(h*3600+m*60+s)*1000+milli;final start=Duration(milliseconds:ms(int.tryParse(match.group(1)??'0')??0,int.parse(match.group(2)!),int.parse(match.group(3)!),int.parse(match.group(4)!)));final end=Duration(milliseconds:ms(int.tryParse(match.group(5)??'0')??0,int.parse(match.group(6)!),int.parse(match.group(7)!),int.parse(match.group(8)!)));final text=lines.skip(index+1).where((x)=>x.trim().isNotEmpty&&!x.startsWith('NOTE')).join('\n').replaceAll(RegExp(r'<[^>]+>'),'').replaceAll('&amp;','&').replaceAll('&lt;','<').replaceAll('&gt;','>').trim();if(text.isNotEmpty&&end>start)cues.add(_SubtitleCue(start,end,text));}cues.sort((a,b)=>a.start.compareTo(b.start));if(mounted)setState(()=>_subtitleCues=cues);}catch(e){debugPrint('Subtitle load failed: $e');}}
 Future<void> _saveProgress({bool force=false})async{
 final uid=FirebaseAuth.instance.currentUser?.uid,id=widget.titleId,player=v;
 if(uid==null||id==null||id.isEmpty||player==null||!player.value.isInitialized||_savingProgress)return;
 if(!force&&DateTime.now().difference(_lastProgressSave)<const Duration(seconds:15))return;
 _savingProgress=true;_lastProgressSave=DateTime.now();
 try{final position=player.value.position.inMilliseconds,duration=player.value.duration.inMilliseconds;
 await FirebaseFirestore.instance.collection('users').doc(uid).collection('cinemaProgress').doc(id).set({
 'titleId':id,'title':widget.title,'episodeTitle':title,'url':url,
 'positionMs':position<0?0:position,'durationMs':duration<0?0:duration,
 'completed':duration>0&&position/duration>=0.9,'updatedAt':FieldValue.serverTimestamp()
 },SetOptions(merge:true));
 }catch(e){debugPrint('Cinema progress save failed: $e');}finally{_savingProgress=false;}
 }
 Future<void> select(int i)async{if(i<0||i>=widget.episodes.length)return;final d=widget.episodes[i].data(),u=(d['sourceUrl']??'').toString();if(!u.startsWith('https://'))return;await _saveProgress(force:true);await v?.dispose();v=null;setState(() { current=i; url=u; title=(d['title']??widget.title).toString(); activeSubtitleUrl=(d['subtitleUrl']??'').toString(); _subtitleCues=[]; _activeSubtitle='';_autoAdvanceTriggered=false; busy=true; });await init();}
 void _scheduleTvControlsHide(){_tvControlsTimer?.cancel();if(!widget.tvMode||v?.value.isPlaying!=true)return;_tvControlsTimer=Timer(const Duration(seconds:5),(){if(mounted&&v?.value.isPlaying==true)setState(()=>_tvControlsVisible=false);});}
 void _revealTvControls(){if(!widget.tvMode)return;if(!_tvControlsVisible&&mounted)setState(()=>_tvControlsVisible=true);_scheduleTvControlsHide();}
 @override void dispose(){_tvControlsTimer?.cancel();_tvPlayerFocus.dispose();_saveProgress(force:true);v?.removeListener(_onPlaybackProgress);v?.dispose();super.dispose();}
 Widget _buildTvPlayer(BuildContext c) {
  final player = v;
  final ready = player?.value.isInitialized == true;
  return Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _tvPlayerFocus,
        autofocus: true,
        onKeyEvent: (node,event) { _revealTvControls(); return KeyEventResult.ignored; },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _revealTvControls,
          child: Stack(
        fit: StackFit.expand,
        children: [
          if (ready)
            Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: player!.value.size.width,
                  height: player.value.size.height,
                  child: VideoPlayer(player),
                ),
              ),
            )
          else
            Center(
              child: busy
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(error ?? 'تعذر تشغيل هذا المصدر',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 22)),
                    ),
            ),
          if (_activeSubtitle.isNotEmpty)
            Positioned(
              left: 40, right: 40, bottom: 150,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .82),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(_activeSubtitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 24,
                      fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          if (_tvControlsVisible) Positioned(
            top: 0, left: 0, right: 0,
            child: SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter,
                    colors: [Colors.black.withValues(alpha: .85), Colors.transparent],
                  ),
                ),
                child: Row(children: [
                  IconButton(
                    autofocus: true,
                    tooltip: 'رجوع',
                    onPressed: () => Navigator.maybePop(c),
                    icon: const Icon(Icons.arrow_back, color: Colors.white, size: 30),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(title, maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 22,
                      fontWeight: FontWeight.bold))),
                ]),
              ),
            ),
          ),
          if (ready && _tvControlsVisible)
            Positioned(
              left: 0, right: 0, bottom: 0,
              child: SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(28, 12, 28, 18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter, end: Alignment.topCenter,
                      colors: [Colors.black.withValues(alpha: .94), Colors.transparent],
                    ),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Slider(
                      value: player!.value.duration.inMilliseconds <= 0 ? 0 :
                        (player.value.position.inMilliseconds /
                          player.value.duration.inMilliseconds).clamp(0.0, 1.0),
                      onChanged: (value) {
                        player.seekTo(Duration(
                          milliseconds: (player.value.duration.inMilliseconds * value).round()));
                        setState(() {});
                      },
                    ),
                    Row(children: [
                      Text(_clock(player.value.position),
                        style: const TextStyle(color: Colors.white70, fontSize: 16)),
                      const Spacer(),
                      IconButton(
                        tooltip: 'الحلقة السابقة',
                        onPressed: current > 0 ? () => select(current - 1) : null,
                        icon: const Icon(Icons.skip_previous, color: Colors.white, size: 30),
                      ),
                      IconButton(
                        tooltip: 'رجوع 30 ثانية',
                        onPressed: () => player.seekTo(Duration(
                          milliseconds: (player.value.position.inMilliseconds - 30000)
                            .clamp(0, player.value.duration.inMilliseconds))),
                        icon: const Icon(Icons.replay_30, color: Colors.white, size: 32),
                      ),
                      IconButton(
                        autofocus: true,
                        tooltip: 'تشغيل / إيقاف',
                        onPressed: () {
                          if (player.value.isPlaying) {
                            player.pause(); _saveProgress(force: true);
                          } else { player.play(); }
                          setState(() {});
                        },
                        icon: Icon(player.value.isPlaying ? Icons.pause_circle_filled :
                          Icons.play_circle_fill, color: Colors.white, size: 48),
                      ),
                      IconButton(
                        tooltip: 'تقديم 30 ثانية',
                        onPressed: () => player.seekTo(Duration(
                          milliseconds: (player.value.position.inMilliseconds + 30000)
                            .clamp(0, player.value.duration.inMilliseconds))),
                        icon: const Icon(Icons.forward_30, color: Colors.white, size: 32),
                      ),
                      IconButton(
                        tooltip: 'الحلقة التالية',
                        onPressed: current + 1 < widget.episodes.length
                          ? () => select(current + 1) : null,
                        icon: const Icon(Icons.skip_next, color: Colors.white, size: 30),
                      ),
                      const Spacer(),
                      Text(_clock(player.value.duration),
                        style: const TextStyle(color: Colors.white70, fontSize: 16)),
                      PopupMenuButton<double>(
                        tooltip: 'سرعة التشغيل',
                        onSelected: (value) {
                          speed = value; player.setPlaybackSpeed(value); setState(() {});
                        },
                        itemBuilder: (_) => <double>[.5, .75, 1, 1.25, 1.5, 1.75, 2]
                          .map((value) => PopupMenuItem(value: value,
                            child: Text('${value}x'))).toList(),
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Icon(Icons.speed, color: Colors.white, size: 28),
                        ),
                      ),
                    ]),
                  ]),
                ),
              ),
            ),
        ],
      ),
        ),
      ),
    ),
  );
}

@override Widget build(BuildContext c) =>
  widget.tvMode ? _buildTvPlayer(c) : _buildPhonePlayer(c);

Widget _buildPhonePlayer(BuildContext c)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(appBar:AppBar(title:Text(title),actions:[if(!widget.tvMode)IconButton(icon:const Icon(Icons.groups),onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>WatchPartyLobbyPage(initialUrl:url,initialName:title,cinemaMode:true,forceDirect:true))))]),body:ListView(padding:const EdgeInsets.all(12),children:[
 AspectRatio(aspectRatio:16/9,child:ColoredBox(color:Colors.black,child:Stack(alignment:Alignment.center,children:[Positioned.fill(child:Center(child:busy?const CircularProgressIndicator():v?.value.isInitialized==true?AspectRatio(aspectRatio:v!.value.aspectRatio,child:VideoPlayer(v!)):Text(error??'الرابط غير جاهز',style:const TextStyle(color:Colors.white)))),if(_activeSubtitle.isNotEmpty)Positioned(left:12,right:12,bottom:22,child:Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),decoration:BoxDecoration(color:Colors.black.withValues(alpha:.78),borderRadius:BorderRadius.circular(8)),child:Text(_activeSubtitle,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white,fontSize:17,fontWeight:FontWeight.w600))))]))),
 if(v?.value.isInitialized==true)...[if(widget.tvMode)Padding(padding:const EdgeInsets.symmetric(horizontal:18,vertical:8),child:Column(children:[Slider(value:v!.value.duration.inMilliseconds<=0?0:(v!.value.position.inMilliseconds/v!.value.duration.inMilliseconds).clamp(0.0,1.0),onChanged:(value){v!.seekTo(Duration(milliseconds:(v!.value.duration.inMilliseconds*value).round()));setState((){});},),Row(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[Text(_clock(v!.value.position),style:const TextStyle(color:Colors.white70)),Text(_clock(v!.value.duration),style:const TextStyle(color:Colors.white70))])]))else VideoProgressIndicator(v!,allowScrubbing:true),Row(mainAxisAlignment:MainAxisAlignment.center,children:[IconButton(tooltip:'رجوع 30 ثانية',onPressed:()=>v!.seekTo(Duration(milliseconds:(v!.value.position.inMilliseconds-30000).clamp(0,v!.value.duration.inMilliseconds))),icon:const Icon(Icons.replay_30)),IconButton(tooltip:'رجوع 10 ثوانٍ',onPressed:()=>v!.seekTo(Duration(milliseconds:(v!.value.position.inMilliseconds-10000).clamp(0,v!.value.duration.inMilliseconds))),icon:const Icon(Icons.replay_10)),IconButton(tooltip:'تشغيل / إيقاف',onPressed:(){if(v!.value.isPlaying){v!.pause();_saveProgress(force:true);}else{v!.play();}setState((){});},icon:Icon(v!.value.isPlaying?Icons.pause:Icons.play_arrow)),IconButton(tooltip:'تقديم 10 ثوانٍ',onPressed:()=>v!.seekTo(Duration(milliseconds:(v!.value.position.inMilliseconds+10000).clamp(0,v!.value.duration.inMilliseconds))),icon:const Icon(Icons.forward_10)),IconButton(tooltip:'تقديم 30 ثانية',onPressed:()=>v!.seekTo(Duration(milliseconds:(v!.value.position.inMilliseconds+30000).clamp(0,v!.value.duration.inMilliseconds))),icon:const Icon(Icons.forward_30)),PopupMenuButton<double>(tooltip:'سرعة التشغيل',onSelected:(x){speed=x;v!.setPlaybackSpeed(x);setState((){});},itemBuilder:(_)=><double>[.5,.75,1,1.25,1.5,1.75,2].map((x)=>PopupMenuItem<double>(value:x,child:Text(x.toString()+'x'))).toList())])],
 if(widget.episodes.isNotEmpty)...[SwitchListTile(title:const Text('تشغيل الحلقة التالية تلقائياً'),subtitle:const Text('ينتقل للحلقة التالية عند انتهاء الحالية'),value:autoPlayNext,onChanged:(value)=>setState(()=>autoPlayNext=value)),Row(children:[Expanded(child:OutlinedButton(onPressed:current>0?()=>select(current-1):null,child:const Text('الحلقة السابقة'))),Expanded(child:FilledButton(onPressed:current+1<widget.episodes.length?()=>select(current+1):null,child:const Text('الحلقة التالية')))])],
 Text(_subtitleCues.isNotEmpty?'الترجمة العربية مفعّلة داخل المشغّل.':'لا توجد ترجمة مدمجة لهذا المصدر.',style:const TextStyle(color:Colors.grey,fontSize:12)),
 ])));
}

String _clock(Duration d){String two(int n)=>n.toString().padLeft(2,'0');final h=d.inHours,m=d.inMinutes.remainder(60),s=d.inSeconds.remainder(60);return h>0?'$h:${two(m)}:${two(s)}':'${two(m)}:${two(s)}';}

class _SubtitleCue{const _SubtitleCue(this.start,this.end,this.text);final Duration start,end;final String text;}

class _EpisodeIndex extends StatelessWidget{const _EpisodeIndex();@override Widget build(BuildContext c)=>_workList(c,'الحلقات');}
class _RatingIndex extends StatelessWidget{const _RatingIndex();@override Widget build(BuildContext c)=>_workList(c,'التقييمات');}
class _CommunityIndex extends StatelessWidget{const _CommunityIndex();@override Widget build(BuildContext c)=>_workList(c,'المجتمع');}
Widget _workList(BuildContext c,String label)=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:_items(),builder:(c,s){if(!s.hasData)return const Center(child:CircularProgressIndicator());return ListView(children:s.data!.docs.map((d)=>ListTile(leading:Icon(label=='التقييمات'?Icons.star:label=='المجتمع'?Icons.forum:Icons.video_library,color:_accent),title:Text((d.data()['title']??'').toString()),subtitle:Text(label+' • افتح صفحة العمل للتفاصيل'),onTap:()=>_details(c,d))).toList());});
class _PlayerIndex extends StatelessWidget{const _PlayerIndex({this.tvMode=false});final bool tvMode;@override Widget build(BuildContext c){
 final uid=FirebaseAuth.instance.currentUser?.uid;if(uid==null)return const Center(child:Text('سجّل الدخول لمتابعة مشاهداتك.'));
 return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:FirebaseFirestore.instance.collection('users').doc(uid).collection('cinemaProgress').orderBy('updatedAt',descending:true).limit(30).snapshots(),builder:(c,s){
 if(s.hasError)return const Center(child:Text('تعذر تحميل سجل المشاهدة.'));if(!s.hasData)return const Center(child:CircularProgressIndicator());
 final docs=s.data!.docs.where((d)=>d.data()['completed']!=true&&((d.data()['url']??'').toString().startsWith('https://'))).toList();
 if(docs.isEmpty)return const Center(child:Text('ما عندك مشاهدات غير مكتملة حالياً.'));
 return ListView(children:docs.map((d){final x=d.data(),p=(x['positionMs'] as num?)?.toInt()??0,dur=(x['durationMs'] as num?)?.toInt()??0;final progress=dur>0?(p/dur).clamp(0.0,1.0):0.0;
 return Card(child:ListTile(leading:const Icon(Icons.play_circle_fill,color:_accent,size:34),title:Text((x['title']??'عمل سينمائي').toString()),subtitle:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text((x['episodeTitle']??'متابعة المشاهدة').toString()),const SizedBox(height:5),LinearProgressIndicator(value:progress)]),trailing:const Icon(Icons.chevron_left),onTap:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>CinemaPlayerV68(url:x['url'].toString(),title:(x['episodeTitle']??x['title']??'').toString(),titleId:d.id,tvMode:tvMode)))));
 }).toList());
 });
}}
class _WatchIndex extends StatelessWidget{const _WatchIndex();@override Widget build(BuildContext c)=>Center(child:FilledButton.icon(onPressed:()=>Navigator.push(c,MaterialPageRoute(builder:(_)=>const WatchPartyLobbyPage())),icon:const Icon(Icons.groups),label:const Text('دخول غرف المشاهدة المتزامنة')));}
class _CalendarIndex extends StatelessWidget{const _CalendarIndex();@override Widget build(BuildContext c)=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:_items(),builder:(c,s){if(!s.hasData)return const Center(child:CircularProgressIndicator());final d=[...s.data!.docs]..sort((a,b)=>(a.data()['releaseDate']??'9999').toString().compareTo((b.data()['releaseDate']??'9999').toString()));return ListView(children:d.map((x)=>ListTile(leading:const Icon(Icons.event,color:_accent),title:Text((x.data()['title']??'').toString()),subtitle:Text((x.data()['releaseDate']??'موعد غير محدد').toString()),onTap:()=>_details(c,x))).toList());});}

class _AdminIndex extends StatefulWidget{const _AdminIndex();@override State<_AdminIndex> createState()=>_AdminIndexState();}
class _AdminIndexState extends State<_AdminIndex>{
 final title=TextEditingController(),original=TextEditingController(),year=TextEditingController(),poster=TextEditingController(),backdrop=TextEditingController(),desc=TextEditingController(),source=TextEditingController(),sourceName=TextEditingController(),sourceType=TextEditingController(text:'رابط مباشر / HLS'),subtitle=TextEditingController(),date=TextEditingController(),productionDate=TextEditingController(),country=TextEditingController(),genres=TextEditingController(),language=TextEditingController(),duration=TextEditingController(),trailer=TextEditingController();String type='فيلم',ageRating='عام';bool busy=false;
 bool get founder=>FirebaseAuth.instance.currentUser?.email?.toLowerCase()=='husinalzerjaoe@gmail.com';
 @override void dispose(){for(final x in [title,original,year,poster,backdrop,desc,source,sourceName,sourceType,subtitle,date,productionDate,country,genres,language,duration,trailer]){x.dispose();}super.dispose();}
 Future<void> add()async{if(title.text.trim().length<2){_showError('اكتب اسم العمل بشكل صحيح');return;}final urls=[poster.text,backdrop.text,source.text,subtitle.text,trailer.text];if(urls.any((x)=>x.trim().isNotEmpty&&!x.trim().startsWith('https://'))){_showError('كل الروابط يجب أن تبدأ بـ HTTPS');return;}final y=int.tryParse(year.text.trim());if(year.text.trim().isNotEmpty&&(y==null||y<1880||y>DateTime.now().year+10)){_showError('تحقق من سنة الإنتاج');return;}final mins=int.tryParse(duration.text.trim());if(duration.text.trim().isNotEmpty&&(mins==null||mins<1||mins>1000)){_showError('مدة العمل بالدقائق غير صحيحة');return;}setState(()=>busy=true);try{final user=FirebaseAuth.instance.currentUser;if(user==null)throw Exception('انتهت جلسة الدخول');final uid=user.uid;await FirebaseFirestore.instance.collection(_col).add({'title':title.text.trim(),'originalTitle':original.text.trim(),'year':year.text.trim(),'type':type,'posterUrl':poster.text.trim(),'backdropUrl':backdrop.text.trim(),'description':desc.text.trim(),'sourceUrl':source.text.trim(),'sourceName':sourceName.text.trim(),'sourceType':sourceType.text.trim(),'subtitleUrl':subtitle.text.trim(),'trailerUrl':trailer.text.trim(),'ageRating':ageRating,'releaseDate':date.text.trim(),'productionDate':productionDate.text.trim(),'productionCountry':country.text.trim(),'genres':genres.text.trim(),'language':language.text.trim(),'durationMinutes':mins??0,'status':'published','createdBy':uid,'createdAt':FieldValue.serverTimestamp(),'updatedAt':FieldValue.serverTimestamp()});for(final x in [title,original,year,poster,backdrop,desc,source,sourceName,sourceType,subtitle,date,productionDate,country,genres,language,duration,trailer]){x.clear();}if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم نشر العمل في المكتبة')));}on FirebaseException catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('فشل النشر (${e.code}): ${e.message??'تحقق من صلاحيات المكتبة وبيانات العمل'}')));}catch(e){_showError('تعذر النشر: $e');}finally{if(mounted)setState(()=>busy=false);}}

 Future<void> editWork(QueryDocumentSnapshot<Map<String,dynamic>> doc)async{
  final d=doc.data();
  final t=TextEditingController(text:(d['title']??'').toString()),o=TextEditingController(text:(d['originalTitle']??'').toString()),y=TextEditingController(text:(d['year']??'').toString()),p=TextEditingController(text:(d['posterUrl']??'').toString()),b=TextEditingController(text:(d['backdropUrl']??'').toString()),desc=TextEditingController(text:(d['description']??'').toString()),u=TextEditingController(text:(d['sourceUrl']??'').toString()),sn=TextEditingController(text:(d['sourceName']??'').toString()),st=TextEditingController(text:(d['sourceType']??'').toString()),sub=TextEditingController(text:(d['subtitleUrl']??'').toString()),tr=TextEditingController(text:(d['trailerUrl']??'').toString());
  String kind=(d['type']??'فيلم').toString(),age=(d['ageRating']??'عام').toString();
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setDialog)=>AlertDialog(title:const Text('تعديل بيانات العمل'),content:SizedBox(width:520,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
   TextField(controller:t,decoration:const InputDecoration(labelText:'اسم العمل')),
   TextField(controller:o,decoration:const InputDecoration(labelText:'الاسم الأصلي')),
   DropdownButtonFormField<String>(value:['فيلم','مسلسل','أنمي','فيلم عربي','فيلم أجنبي','وثائقي'].contains(kind)?kind:'فيلم',items:['فيلم','مسلسل','أنمي','فيلم عربي','فيلم أجنبي','وثائقي'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setDialog(()=>kind=v??'فيلم'),decoration:const InputDecoration(labelText:'النوع')),
   TextField(controller:y,decoration:const InputDecoration(labelText:'السنة')),
   TextField(controller:desc,maxLines:4,decoration:const InputDecoration(labelText:'الوصف والقصة')),
   TextField(controller:p,decoration:const InputDecoration(labelText:'رابط صورة الغلاف')),
   TextField(controller:b,decoration:const InputDecoration(labelText:'رابط صورة الخلفية')),
   TextField(controller:u,decoration:const InputDecoration(labelText:'رابط التشغيل')),
   TextField(controller:sn,decoration:const InputDecoration(labelText:'اسم المصدر')),
   TextField(controller:st,decoration:const InputDecoration(labelText:'نوع المصدر')),
   TextField(controller:sub,decoration:const InputDecoration(labelText:'رابط الترجمة')),
   TextField(controller:tr,decoration:const InputDecoration(labelText:'رابط الإعلان')),
   DropdownButtonFormField<String>(value:['عام','18+'].contains(age)?age:'عام',items:const [DropdownMenuItem(value:'عام',child:Text('عام')),DropdownMenuItem(value:'18+',child:Text('+18'))],onChanged:(v)=>setDialog(()=>age=v??'عام'),decoration:const InputDecoration(labelText:'التصنيف العمري')),
  ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حفظ التعديلات'))])));
  if(ok==true){
   final urls=[p.text,b.text,u.text,sub.text,tr.text].map((x)=>x.trim()).where((x)=>x.isNotEmpty);
   if(t.text.trim().length<2||urls.any((x)=>!_validWebUrl(x))){_showError('تحقق من الاسم والروابط؛ يجب أن تكون روابط HTTP أو HTTPS صحيحة.');}
   else{try{await doc.reference.update({'title':t.text.trim(),'originalTitle':o.text.trim(),'year':y.text.trim(),'type':kind,'description':desc.text.trim(),'posterUrl':p.text.trim(),'backdropUrl':b.text.trim(),'sourceUrl':u.text.trim(),'sourceName':sn.text.trim(),'sourceType':st.text.trim(),'subtitleUrl':sub.text.trim(),'trailerUrl':tr.text.trim(),'ageRating':age,'updatedAt':FieldValue.serverTimestamp()});_showError('تم حفظ التعديلات مباشرة في المكتبة.');}catch(e){_showError('تعذر حفظ التعديلات: $e');}}
  }
  for(final x in [t,o,y,p,b,desc,u,sn,st,sub,tr]){x.dispose();}
 }
 bool _validWebUrl(String value){final uri=Uri.tryParse(value);return uri!=null&&{'http','https'}.contains(uri.scheme)&&uri.host.isNotEmpty;}
 Future<void> deleteWork(QueryDocumentSnapshot<Map<String,dynamic>> doc)async{
  final name=(doc.data()['title']??'هذا العمل').toString();
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('حذف العمل نهائياً؟'),content:Text('سيتم حذف "$name" من مكتبة السينما. لا يمكن التراجع عن هذا الإجراء.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('إلغاء')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('حذف العمل'))]));
  if(ok!=true)return;
  try{
   final parent=doc.reference;
   for(final subName in ['episodes','comments']){
    final col=parent.collection(subName);
    while(true){final page=await col.limit(400).get();if(page.docs.isEmpty)break;final batch=FirebaseFirestore.instance.batch();for(final item in page.docs){batch.delete(item.reference);}await batch.commit();if(page.docs.length<400)break;}
   }
   await parent.delete();
   if(mounted)_showError('تم حذف العمل من المكتبة.');
  }catch(e){_showError('تعذر حذف العمل بالكامل: $e');}
 }

void _showError(String message){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(message)));}
 @override Widget build(BuildContext c){if(!founder)return const Center(child:Text('لوحة الإدارة للمؤسس فقط.'));return ListView(padding:const EdgeInsets.all(16),children:[const Text('إدارة المكتبة • أضف الأعمال أو عدّل بياناتها واحذف ما لا تريده مباشرة من التطبيق.'),
  FilledButton.icon(onPressed:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const _MyCimaProbePage())),icon:const Icon(Icons.travel_explore),label:const Text('اختبار استيراد صفحة MyCima')),
  const SizedBox(height:8),TextField(controller:title,decoration:const InputDecoration(labelText:'اسم العمل *')),TextField(controller:original,decoration:const InputDecoration(labelText:'الاسم الأصلي')),DropdownButtonFormField<String>(value:type,items:['فيلم','مسلسل','أنمي','فيلم عربي','فيلم أجنبي','وثائقي'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:(x)=>setState(()=>type=x??'فيلم')),TextField(controller:year,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'سنة الإنتاج')),TextField(controller:productionDate,decoration:const InputDecoration(labelText:'تاريخ الإنتاج / التصوير')),TextField(controller:date,decoration:const InputDecoration(labelText:'تاريخ الإصدار YYYY-MM-DD')),TextField(controller:country,decoration:const InputDecoration(labelText:'بلد الإنتاج')),TextField(controller:genres,decoration:const InputDecoration(labelText:'التصنيف / الأنواع (افصل بفاصلة)')),TextField(controller:language,decoration:const InputDecoration(labelText:'لغة العمل')),TextField(controller:duration,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'المدة بالدقائق')),TextField(controller:poster,decoration:const InputDecoration(labelText:'رابط الغلاف HTTPS')),TextField(controller:backdrop,decoration:const InputDecoration(labelText:'رابط الخلفية HTTPS')),TextField(controller:desc,maxLines:3,decoration:const InputDecoration(labelText:'القصة والوصف')),TextField(controller:sourceName,decoration:const InputDecoration(labelText:'اسم المصدر / السيرفر')),TextField(controller:sourceType,decoration:const InputDecoration(labelText:'نوع المصدر (MP4 / HLS / DASH / Embed)')),TextField(controller:source,decoration:const InputDecoration(labelText:'رابط التشغيل HTTPS (اختياري)')),TextField(controller:subtitle,decoration:const InputDecoration(labelText:'رابط الترجمة SRT أو VTT')),TextField(controller:trailer,decoration:const InputDecoration(labelText:'رابط الإعلان الرسمي HTTPS')),DropdownButtonFormField<String>(value:ageRating,items:const [DropdownMenuItem(value:'عام',child:Text('تصنيف عام')),DropdownMenuItem(value:'18+',child:Text('تصنيف +18'))],onChanged:(x)=>setState(()=>ageRating=x??'عام')),const SizedBox(height:12),FilledButton(onPressed:busy?null:add,child:Text(busy?'جارٍ النشر':'نشر العمل')),const Divider(height:32),const Text('الأعمال المنشورة • إدارة مباشرة',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:_items(),builder:(ctx,snap){if(snap.hasError)return const Text('تعذر تحميل قائمة الإدارة.');if(!snap.hasData)return const Center(child:CircularProgressIndicator());final docs=[...snap.data!.docs]..sort((a,b)=>(b.data()['updatedAt'] as Timestamp?)?.compareTo((a.data()['updatedAt'] as Timestamp?)??Timestamp(0,0))??0);return Column(children:docs.map((doc){final d=doc.data();return Card(child:ListTile(leading:const Icon(Icons.movie,color:_accent),title:Text((d['title']??'عمل بدون عنوان').toString()),subtitle:Text((d['type']??'').toString()+' • '+(d['year']??'').toString()),trailing:PopupMenuButton<String>(onSelected:(v){if(v=='edit')editWork(doc);if(v=='delete')deleteWork(doc);},itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('تعديل الاسم والوصف والصور والمصدر')),PopupMenuItem(value:'delete',child:Text('حذف العمل نهائياً'))])));}).toList());})]);}
}


class _MyCimaProbePage extends StatefulWidget {
 const _MyCimaProbePage({super.key});
 @override State<_MyCimaProbePage> createState()=>_MyCimaProbePageState();
}
class _MyCimaProbePageState extends State<_MyCimaProbePage> {
 final url=TextEditingController(text:'https://vid.mycima.cc/play.php?vid=dbb5cdfdf');
 final pasted=TextEditingController();
 final manualEpisodes=TextEditingController();
 final bulkUrls=TextEditingController();
 bool busy=false,saving=false;
 String? error,title,description,poster,method;
 List<Map<String,String>> episodes=[];
 String _clean(String v)=>v.replaceAll(RegExp(r'<script[\s\S]*?</script>|<style[\s\S]*?</style>',caseSensitive:false),' ')
  .replaceAll(RegExp(r'<[^>]*>'),' ').replaceAll('&amp;','&').replaceAll('&quot;','"')
  .replaceAll('&#39;',"'").replaceAll('&nbsp;',' ').replaceAll('&#039;',"'")
  .replaceAll(RegExp(r'\s+'),' ').trim();
 String? _meta(String html,String key) {
  final k=RegExp.escape(key);
  final patterns=[
   RegExp('<meta[^>]*(?:property|name)=["\\x27]'+k+'["\\x27][^>]*content=["\\x27]([^"\\x27]*)["\\x27]',caseSensitive:false),
   RegExp('<meta[^>]*content=["\\x27]([^"\\x27]*)["\\x27][^>]*(?:property|name)=["\\x27]'+k+'["\\x27]',caseSensitive:false)
  ];
  for(final p in patterns){final m=p.firstMatch(html);if(m!=null)return _clean(m.group(1)??'');}
  return null;
 }
 String? _vid(String value)=>Uri.tryParse(value.trim())?.queryParameters['vid'];
 String _externalId(Uri uri){final vid=uri.queryParameters['vid'];if(vid!=null&&vid.isNotEmpty)return vid;final segment=uri.pathSegments.isEmpty?'page':uri.pathSegments.last;final raw=(segment.isEmpty?'page':segment)+'_'+uri.query;final safe=raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'),'_');return safe.length>90?safe.substring(0,90):safe;}
 String _absolute(Uri base,String value){
  final v=value.trim().replaceAll('&amp;','&');
  final u=Uri.tryParse(v);
  if(u==null)return '';
  if(u.hasScheme)return u.toString();
  return base.resolveUri(u).toString();
 }
 Map<String,dynamic> _parse(Uri base,String body) {
  final html=body;
  var foundTitle=_meta(html,'og:title')??_meta(html,'twitter:title');
  if(foundTitle==null||foundTitle.isEmpty)foundTitle=_clean(RegExp(r'<h1\b[^>]*>([\s\S]*?)</h1>',caseSensitive:false).firstMatch(html)?.group(1)??'');
  if(foundTitle.isEmpty)foundTitle=_clean(RegExp(r'<title[^>]*>([\s\S]*?)</title>',caseSensitive:false).firstMatch(html)?.group(1)??'');
  if(foundTitle.isEmpty)foundTitle=RegExp(r'^#\s+(.+)$',multiLine:true).firstMatch(html)?.group(1)?.trim()??'';
  final foundDescription=_meta(html,'og:description')??_meta(html,'description')??'';
  var foundPoster=_meta(html,'og:image')??_meta(html,'twitter:image')??'';
  if(foundPoster.isNotEmpty)foundPoster=_absolute(base,foundPoster);
  final foundEpisodes=<Map<String,String>>[];
  void addEpisode(String href,String label){
   final absolute=_absolute(base,href),parsed=Uri.tryParse(absolute);
   if(parsed==null||!{'http','https'}.contains(parsed.scheme)||parsed.host.isEmpty)return;
   // Never treat artwork, logos, tag/search pages or arbitrary same-site links as episodes.
   final path=parsed.path.toLowerCase();
   if(RegExp(r'\.(png|jpe?g|gif|webp|svg|ico|css|js|woff2?)(\?|$)',caseSensitive:false).hasMatch(path))return;
   final isEpisodePage=RegExp(r'(?:^|/)(?:watch|play|episode|episodes|embed)(?:\.php)?/?
  }
  final anchor=RegExp(r'<a\b[^>]*href=["\x27]([^"\x27]+)["\x27][^>]*>([\s\S]*?)</a>',caseSensitive:false);
  for(final m in anchor.allMatches(html)){addEpisode(m.group(1)!,m.group(2)??'');}
  final markdownLinks=RegExp(r'\[([^\]]+)\]\((https?://[^)\s]+)\)',caseSensitive:false);
  for(final m in markdownLinks.allMatches(html)){addEpisode(m.group(2)!,m.group(1)??'');}
  final plainLinks=RegExp(r'https?://[^\s"<>]+(?:watch|play)\.php\?[^\s"<>]*vid=[^\s"<>]+',caseSensitive:false);
  for(final m in plainLinks.allMatches(html)){addEpisode(m.group(0)!,'');}
  foundEpisodes.sort((a,b){
   int number(Map<String,String> e){final m=RegExp(r'(?:الحلقة|episode|ep)\s*([0-9]+)',caseSensitive:false).firstMatch(e['title']??'');return int.tryParse(m?.group(1)??'')??99999;}
   return number(a).compareTo(number(b));
  });
  return {'title':foundTitle,'description':foundDescription,'poster':foundPoster,'episodes':foundEpisodes};
 }
 bool _useResult(Map<String,dynamic> r,String via){
  final t=(r['title']??'').toString().trim(),e=(r['episodes'] as List).cast<Map<String,String>>(),p=(r['poster']??'').toString();
  if(t.isEmpty&&e.isEmpty&&p.isEmpty)return false;
  setState((){title=t.isEmpty?'عمل من الموقع':t;description=(r['description']??'').toString();poster=p;episodes=e;method=via;error=null;});
  return true;
 }
 Future<void> _readDirect(Uri page) async {
  final response=await http.get(page,headers:{
   'User-Agent':'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36',
   'Accept':'text/html,application/xhtml+xml'
  }).timeout(const Duration(seconds:18));
  if(response.statusCode<200||response.statusCode>=300)throw Exception('رفض الموقع الطلب برمز HTTP '+response.statusCode.toString());
  final result=_parse(page,utf8.decode(response.bodyBytes,allowMalformed:true));
  if(!_useResult(result,'الاتصال المباشر'))throw Exception('وصلنا للموقع لكن لم نجد بيانات قابلة للاستيراد.');
 }
 Future<bool> _validateAndStart() async {
  FocusScope.of(context).unfocus();
  final parsed=Uri.tryParse(url.text.trim());
  if(parsed==null||!{'http','https'}.contains(parsed.scheme)||parsed.host.isEmpty||parsed.userInfo.isNotEmpty){
   setState(()=>error='أدخل رابط صفحة صحيحاً يبدأ بـ HTTP أو HTTPS.');return false;
  }
  setState((){busy=true;error=null;title=null;description=null;poster=null;episodes=[];method=null;});
  return true;
 }
 Future<void> testDirect() async {
  if(!await _validateAndStart())return;
  try{await _readDirect(Uri.parse(url.text.trim()));}
  catch(e){if(mounted)setState(()=>error='فشل الاتصال المباشر: '+e.toString().replaceFirst('Exception: ',''));}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> testReader() async {
  if(!await _validateAndStart())return;
  try{
   final page=Uri.parse(url.text.trim());
   final target='https://r.jina.ai/http://'+page.host+page.path+(page.hasQuery?'?'+page.query:'');
   final response=await http.get(Uri.parse(target),headers:{'Accept':'text/plain','User-Agent':'LoveVerse mobile importer'}).timeout(const Duration(seconds:25));
   if(response.statusCode<200||response.statusCode>=300)throw Exception('قارئ الصفحة رجع HTTP '+response.statusCode.toString());
   final result=_parse(page,utf8.decode(response.bodyBytes,allowMalformed:true));
   if(!_useResult(result,'قارئ الصفحات العام'))throw Exception('القارئ لم يرجع بيانات كافية. جرّب لصق محتوى الصفحة.');
  }catch(e){if(mounted)setState(()=>error='تعذرت طريقة قارئ الصفحة: '+e.toString().replaceFirst('Exception: ',''));}
  finally{if(mounted)setState(()=>busy=false);}
 }

 Future<void> importBatchPages() async {
  FocusScope.of(context).unfocus();
  final rawBulk=bulkUrls.text;
  final extracted=RegExp(r"""https?://[^\s"'<>),]+""",caseSensitive:false)
      .allMatches(rawBulk).map((m)=>m.group(0)!.trim()).where((x)=>x.isNotEmpty).toList();
  final lines=(extracted.isNotEmpty?extracted:rawBulk.split(RegExp(r'[\r\n,;]+')))
      .map((x)=>x.trim()).where((x)=>x.isNotEmpty).toList();
  if(lines.isEmpty){setState(()=>error='الصق روابط الأعمال؛ كل رابط بسطر مستقل.');return;}
  if(lines.length>30){setState(()=>error='الحد الأقصى 30 رابطاً في الدفعة الواحدة.');return;}
  final pages=<Uri>[];
  for(final line in lines){
   final u=Uri.tryParse(line);
   if(u==null||!{'http','https'}.contains(u.scheme)||u.host.isEmpty||u.userInfo.isNotEmpty){setState(()=>error='يوجد رابط غير صالح: $line');return;}
   if(!pages.any((p)=>p.toString()==u.toString()))pages.add(u);
  }
  setState(()=>busy=true);
  var saved=0,skipped=0;
  final problems=<String>[];
  try{
   for(final page in pages){
    try{
     String html='';
     try{
      final r=await http.get(page,headers:{'User-Agent':'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36','Accept':'text/html,application/xhtml+xml'}).timeout(const Duration(seconds:15));
      if(r.statusCode>=200&&r.statusCode<300)html=utf8.decode(r.bodyBytes,allowMalformed:true);
     }catch(_){}
     if(html.isEmpty){
      final target='https://r.jina.ai/http://'+page.host+page.path+(page.hasQuery?'?'+page.query:'');
      final r=await http.get(Uri.parse(target),headers:{'Accept':'text/plain'}).timeout(const Duration(seconds:20));
      if(r.statusCode<200||r.statusCode>=300)throw Exception('تعذر جلب الصفحة');
      html=utf8.decode(r.bodyBytes,allowMalformed:true);
     }
     final data=_parse(page,html),workTitle=(data['title']??'').toString().trim();
     if(workTitle.isEmpty)throw Exception('لم يظهر عنوان');
     final id=_externalId(page),ref=FirebaseFirestore.instance.collection('cinemaCatalog').doc('external_'+page.host.replaceAll('.','_')+'_'+id);
     final exists=await ref.get(),episodeRows=(data['episodes'] as List).cast<Map<String,String>>();
     final isSeries=RegExp(r'الحلقة|episode|الموسم|season',caseSensitive:false).hasMatch(workTitle)||episodeRows.isNotEmpty;
     final uid=FirebaseAuth.instance.currentUser?.uid;
     if(uid==null)throw Exception('انتهت جلسة الدخول');
     await ref.set({
      'title':workTitle.replaceAll(RegExp(r'\s*[-|]\s*(?:مشاهدة|تحميل).*$'),'').trim(),'originalTitle':workTitle,
      'type':isSeries?'مسلسل':'فيلم','year':'','posterUrl':(data['poster']??'').toString(),
      'backdropUrl':(data['poster']??'').toString(),'description':(data['description']??'').toString(),
      'sourceUrl':'','sourceName':'','sourceType':'','ageRating':'عام','status':'published','releaseDate':'',
      'createdBy':uid,'externalSource':page.host,'externalPageUrl':page.toString(),'externalId':id,
      'importMethod':'استيراد دفعة','episodeCount':episodeRows.length,'updatedAt':FieldValue.serverTimestamp(),
      if(!exists.exists)'createdAt':FieldValue.serverTimestamp()
     },SetOptions(merge:true));
     for(var i=0;i<episodeRows.length;i++){
      final ep=episodeRows[i],eid=ep['id']!;
      final episodeRef=ref.collection('episodes').doc('mycima_'+eid);
        await episodeRef.set({
       'title':ep['title'],'season':1,'episode':i+1,'externalPageUrl':ep['url'],'externalId':eid,
       'updatedAt':FieldValue.serverTimestamp(),if(!oldEpisode.exists)'createdAt':FieldValue.serverTimestamp()
      },SetOptions(merge:true));
     }
     if(exists.exists)skipped++;else saved++;
    }catch(e){problems.add(page.toString()+' — '+e.toString().replaceFirst('Exception: ',''));}
   }
   if(mounted)setState(()=>error='اكتملت الدفعة: أُضيف '+saved.toString()+' عمل، وحُدّث/تكرر '+skipped.toString()+'، وفشل '+problems.length.toString()+'.\n'+problems.take(4).join('\n'));
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('اكتمل الاستيراد: '+saved.toString()+' جديد • '+skipped.toString()+' مكرر/محدّث • '+problems.length.toString()+' فشل')));
  }finally{if(mounted)setState(()=>busy=false);}
 }

 void parsePasted() {
  FocusScope.of(context).unfocus();
  final page=Uri.tryParse(url.text.trim());
  if(page==null||!{'http','https'}.contains(page.scheme)||page.host.isEmpty||page.userInfo.isNotEmpty){setState(()=>error='أدخل رابط صفحة HTTP أو HTTPS صالحاً من أي موقع.');return;}
  if(pasted.text.trim().isEmpty){setState(()=>error='الصق نص الصفحة أو HTML أولاً.');return;}
  final result=_parse(page,pasted.text);
  if(!_useResult(result,'المحتوى الملصوق'))setState(()=>error='لم أجد عنواناً أو صورة أو روابط حلقات. الصق HTML الصفحة أو نص قارئ الصفحة.');
 }
 void addManualEpisodes(){
  final page=Uri.tryParse(url.text.trim());
  if(page==null||!{'http','https'}.contains(page.scheme)||page.host.isEmpty){setState(()=>error='أدخل رابط صفحة HTTP أو HTTPS أولاً.');return;}
  var added=0;
  for(final line in manualEpisodes.text.split(RegExp(r'[\r\n]+'))){
   final value=line.trim();if(value.isEmpty)continue;
   final parts=value.split('|'),link=parts.last.trim(),u=Uri.tryParse(link);
   if(u==null||u.host.isEmpty||!{'http','https'}.contains(u.scheme))continue;
   final id=_externalId(u);if(episodes.any((e)=>e['id']==id))continue;
   episodes.add({'id':id,'title':parts.length>1?parts.first.trim():'حلقة '+(episodes.length+1).toString(),'url':link});added++;
  }
  setState(()=>error=added>0?'تمت إضافة $added رابط حلقة يدوياً.':'لم أجد روابط حلقات واضحة في الأسطر؛ اكتب اسم الحلقة ثم | ثم رابط صفحتها.');
 }
 Future<void> importToLibrary() async {
  if(title==null||title!.trim().isEmpty){setState(()=>error='افحص الرابط بإحدى الطرق أولاً.');return;}
  final uid=FirebaseAuth.instance.currentUser?.uid;
  if(uid==null){setState(()=>error='سجّل الدخول بحساب المؤسس قبل الاستيراد.');return;}
  final page=Uri.parse(url.text.trim()),id=_externalId(Uri.parse(url.text.trim()));
  if(id.isEmpty){setState(()=>error='تعذر استخراج معرّف الصفحة.');return;}
  setState(()=>saving=true);
  try{
   final parent=FirebaseFirestore.instance.collection('cinemaCatalog').doc('external_'+page.host.replaceAll('.','_')+'_'+id);
   final oldParent=await parent.get();
   final batch=FirebaseFirestore.instance.batch();
   final kind=RegExp(r'الحلقة|episode|الموسم|season',caseSensitive:false).hasMatch(title!)||episodes.isNotEmpty?'مسلسل':'فيلم';
   final cleanTitle=title!.replaceAll(RegExp(r'\s*[-|]\s*(?:مشاهدة|تحميل).*$'),'').trim();
   batch.set(parent,{
    'title':cleanTitle,'originalTitle':title,'type':kind,'year':'',
    'posterUrl':poster??'','backdropUrl':poster??'','description':description??'',
    'sourceUrl':'','sourceName':'','sourceType':'',
    'ageRating':'عام','status':'published','releaseDate':'',
    'externalSource':page.host,'externalPageUrl':page.toString(),'externalId':id,
    'importMethod':method??'manual','episodeCount':episodes.length,
    'updatedAt':FieldValue.serverTimestamp(),
    if(!oldParent.exists)'createdBy':uid,
    if(!oldParent.exists)'createdAt':FieldValue.serverTimestamp()
   },SetOptions(merge:true));
   for(var i=0;i<episodes.length;i++){
    final ep=episodes[i],eid=ep['id']!;
    final seasonMatch=RegExp(r'(?:الموسم|season)\s*([0-9]+)',caseSensitive:false).firstMatch(ep['title']??'');
    final episodeMatch=RegExp(r'(?:الحلقة|episode|ep)\s*([0-9]+)',caseSensitive:false).firstMatch(ep['title']??'');
    final episodeRef=parent.collection('episodes').doc('mycima_'+eid);
    final oldEpisode=await episodeRef.get();
    batch.set(episodeRef,{
     'title':ep['title'],'season':int.tryParse(seasonMatch?.group(1)??'')??1,
     'episode':int.tryParse(episodeMatch?.group(1)??'')??i+1,
     'externalPageUrl':ep['url'],'externalId':eid,'updatedAt':FieldValue.serverTimestamp()
    },SetOptions(merge:true));
   }
   await batch.commit();
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تم حفظ بيانات العمل و'+episodes.length.toString()+' صفحة حلقة. صفحات الحلقات ليست روابط تشغيل مباشرة.')));
  }catch(e){if(mounted)setState(()=>error='تعذر الحفظ في Firestore: '+e.toString());}
  finally{if(mounted)setState(()=>saving=false);}
 }
 @override void dispose(){url.dispose();pasted.dispose();manualEpisodes.dispose();bulkUrls.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(
  appBar:AppBar(title:const Text('استيراد من مواقع الأفلام والمسلسلات')),
  body:ListView(padding:const EdgeInsets.all(16),children:[
   const Text('استيراد للهاتف فقط من مواقع متعددة: جرّب الاتصال المباشر أو قارئ الصفحة أو لصق HTML/النص. يعتمد نجاح استخراج البيانات على بنية الموقع وإتاحته؛ لا نتجاوز الحماية ولا نعتبر صفحة السيرفر رابط فيديو.',style:TextStyle(color:Colors.white70)),
   const SizedBox(height:12),
   TextField(controller:url,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'رابط صفحة الفيلم أو المسلسل أو الحلقة')),
   const SizedBox(height:10),
   Wrap(spacing:8,runSpacing:8,children:[
    FilledButton.icon(onPressed:busy||saving?null:testDirect,icon:const Icon(Icons.public),label:const Text('استيراد مباشر')),
    OutlinedButton.icon(onPressed:busy||saving?null:testReader,icon:const Icon(Icons.travel_explore),label:const Text('طريقة القارئ')),
   ]),
   if(busy||saving)const Padding(padding:EdgeInsets.all(12),child:LinearProgressIndicator()),
   if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:const TextStyle(color:Colors.orangeAccent))),
   const Divider(height:28),
   const Text('الطريقة الثالثة: الصق محتوى الصفحة',style:TextStyle(fontWeight:FontWeight.bold)),
   TextField(controller:pasted,minLines:3,maxLines:7,decoration:const InputDecoration(hintText:'الصق HTML الصفحة أو النص الذي يعرضه قارئ الصفحة')),
   Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:busy||saving?null:parsePasted,icon:const Icon(Icons.content_paste_search),label:const Text('تحليل المحتوى الملصوق'))),
   const Divider(height:28),
   const Text('إضافة روابط الحلقات يدوياً كخطة احتياط',style:TextStyle(fontWeight:FontWeight.bold)),
   const Text('كل سطر: اسم الحلقة | رابط صفحة الحلقة من أي موقع'),
   TextField(controller:manualEpisodes,minLines:2,maxLines:5,decoration:const InputDecoration(hintText:'الحلقة 1 | https://vid.mycima.cc/watch.php?vid=...')),
   Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:addManualEpisodes,icon:const Icon(Icons.playlist_add),label:const Text('إضافة الروابط إلى القائمة'))),
   const Divider(height:28),
   const Text('استيراد جماعي من مواقع متعددة — حتى 30 رابطاً دفعة واحدة',style:TextStyle(fontWeight:FontWeight.bold)),
   const Text('الصق روابط مباشرة أو قائمة CSV/JSON تحتوي روابط صفحات، حتى لو كانت ضمن نص. سيحاول الاتصال المباشر ثم قارئ الصفحة، ويتخطى الروابط المكررة.'),
   TextField(controller:bulkUrls,minLines:3,maxLines:7,keyboardType:TextInputType.multiline,decoration:const InputDecoration(hintText:'https://vid.mycima.cc/play.php?vid=...\nhttps://vid.mycima.cc/watch.php?vid=...')),
   Align(alignment:Alignment.centerLeft,child:FilledButton.tonalIcon(onPressed:busy||saving?null:importBatchPages,icon:const Icon(Icons.playlist_add_check),label:const Text('استيراد كل الروابط'))),
   if(title!=null)...[
    const Divider(height:24),
    Text(title!,style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    if(poster!=null&&poster!.startsWith('http'))Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Image.network(poster!,height:180,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const SizedBox.shrink())),
    if(description!=null&&description!.isNotEmpty)Text(description!),
    Text('طريقة الجلب: '+(method??'—')+' • صفحات الحلقات: '+episodes.length.toString()),
    if(episodes.isEmpty)const Text('لم يتم اكتشاف حلقات بعد. يمكنك إضافة روابطها في الحقل الاحتياطي.'),
    ...episodes.map((e)=>ListTile(dense:true,leading:const Icon(Icons.link),title:Text(e['title']!),subtitle:Text(e['url']!,maxLines:1,overflow:TextOverflow.ellipsis))),
    const SizedBox(height:12),
    FilledButton.icon(onPressed:saving?null:importToLibrary,icon:const Icon(Icons.download_done),label:Text(saving?'جارٍ الحفظ...':'حفظ العمل والحلقات في المكتبة'))
   ]
  ])
 ));
}
class _OpenCatalog extends StatefulWidget {
 const _OpenCatalog();
 @override State<_OpenCatalog> createState()=>_OpenCatalogState();
}
class _OpenCatalogState extends State<_OpenCatalog> {
 final search=TextEditingController();
 String category='الأكثر مشاهدة';
 bool busy=false,adultUnlocked=false;
 String? error;
 List<Map<String,dynamic>> rows=[];
 int page=1;
 static const categories=['الأكثر مشاهدة','أفلام كلاسيكية','رسوم وأنمي','وثائقيات','أفلام قصيرة','مسلسلات','أفلام عربية'];
 @override void initState(){super.initState();load();}
 @override void dispose(){search.dispose();super.dispose();}
 String get query {
  final term=search.text.trim();
  String q='mediatype:movies AND licenseurl:*publicdomain*';
  if(category=='أفلام كلاسيكية')q+=' AND collection:feature_films';
  if(category=='رسوم وأنمي')q+=' AND (subject:animation OR subject:cartoon OR subject:anime)';
  if(category=='وثائقيات')q+=' AND (subject:documentary OR subject:history OR subject:science)';
  if(category=='أفلام قصيرة')q+=' AND (subject:short OR runtime:[0 TO 1800])';
  if(category=='مسلسلات')q+=' AND collection:classic_tv';
  if(category=='أفلام عربية')q+=' AND (language:Arabic OR subject:Arabic)';
  if(term.isNotEmpty)q+=' AND "'+term.replaceAll('"','')+'"';
  return q;
 }
 Future<void> load({bool more=false}) async {
  if(busy)return;
  setState((){busy=true;error=null;});
  if(!more){page=1;rows=[];}else{page++;}
  try{
   final uri=Uri.https('archive.org','/advancedsearch.php',{'q':query,'fl[]':'identifier,title,year,licenseurl','rows':'35','page':page.toString(),'output':'json','sort[]':'downloads desc'});
   final res=await http.get(uri).timeout(const Duration(seconds:25));
   if(res.statusCode!=200)throw Exception('Archive unavailable: '+res.statusCode.toString());
   final json=jsonDecode(utf8.decode(res.bodyBytes)) as Map<String,dynamic>;
   final docs=((json['response'] as Map?)?['docs'] as List?)??[];
   final found=<Map<String,dynamic>>[];
   for(final raw in docs){
    if(raw is! Map)continue;
    final id=(raw['identifier']??'').toString();if(id.isEmpty)continue;
    final license=(raw['licenseurl']??'').toString().toLowerCase();if(!license.contains('publicdomain'))continue;
    try{
     final mr=await http.get(Uri.https('archive.org','/metadata/'+id)).timeout(const Duration(seconds:15));
     if(mr.statusCode!=200)continue;
     final md=jsonDecode(utf8.decode(mr.bodyBytes)) as Map<String,dynamic>;
     final files=(md['files'] as List?)??[];
     final playable=files.whereType<Map>().where((x){
      final n=(x['name']??'').toString().toLowerCase(),fmt=(x['format']??'').toString().toLowerCase();
      final size=int.tryParse((x['size']??'0').toString())??0;
      return n.endsWith('.mp4')&&!n.contains('_thumb')&&size>1000000&&(fmt.contains('mpeg4')||fmt.contains('h.264')||fmt.contains('mp4'));
     }).toList();
     if(playable.isEmpty)continue;
     playable.sort((a,b)=>(int.tryParse((b['size']??'0').toString())??0).compareTo(int.tryParse((a['size']??'0').toString())??0));
     final filename=(playable.first['name']??'').toString();
     final subs=files.whereType<Map>().where((x){final n=(x['name']??'').toString().toLowerCase();return(n.endsWith('.srt')||n.endsWith('.vtt'))&&(n.contains('arab')||n.contains('ara')||n.contains('ar_'));}).toList();
     final mediaUrl='https://archive.org/download/'+id+'/'+Uri.encodeComponent(filename);
     final check=await http.head(Uri.parse(mediaUrl)).timeout(const Duration(seconds:12));
     final contentType=(check.headers['content-type']??'').toLowerCase();
     if(check.statusCode<200||check.statusCode>=400||(!contentType.contains('video')&&!contentType.contains('octet-stream')))continue;
     String subUrl='';
     for(final sub in subs){final subName=(sub['name']??'').toString();if(subName.isEmpty)continue;final candidate='https://archive.org/download/'+id+'/'+Uri.encodeComponent(subName);try{final sr=await http.get(Uri.parse(candidate)).timeout(const Duration(seconds:10));if(sr.statusCode>=200&&sr.statusCode<300&&RegExp(r'[\u0600-\u06FF]').hasMatch(utf8.decode(sr.bodyBytes,allowMalformed:true))){subUrl=candidate;break;}}catch(_){}}
     found.add({'title':(raw['title']??id).toString(),'year':(raw['year']??'').toString(),'url':mediaUrl,'poster':'https://archive.org/services/img/'+id,'arabicSub':subUrl.isNotEmpty,'subtitleUrl':subUrl});
    }catch(e){debugPrint('Skipped item: '+e.toString());}
   }
   if(mounted)setState(()=>rows=more?[...rows,...found]:found);
  }catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> unlockAdult()async{
  final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('تصنيف +18'),content:const Text('للبالغين فقط. هل تؤكد أن عمرك 18 سنة أو أكثر؟'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('رجوع')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('أؤكد 18+'))]));
  if(ok==true&&mounted)setState(()=>adultUnlocked=true);
 }
 Widget adultList()=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:FirebaseFirestore.instance.collection(_col).where('status',isEqualTo:'published').where('ageRating',isEqualTo:'18+').limit(60).snapshots(),builder:(c,s){
  if(!s.hasData)return const Center(child:CircularProgressIndicator());
  final docs=s.data!.docs;
  if(docs.isEmpty)return const Center(child:Text('لا توجد أعمال مصنفة +18 حالياً.'));
  return GridView.builder(itemCount:docs.length,gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:2,childAspectRatio:.68),itemBuilder:(c,i){final d=docs[i],x=d.data(),p=(x['posterUrl']??'').toString();return Card(child:ListTile(title:Text((x['title']??'').toString()),subtitle:const Text('18+'),onTap:()=>_details(c,d)));});
 });
 @override Widget build(BuildContext c)=>Directionality(textDirection:TextDirection.rtl,child:Column(children:[
  Padding(padding:const EdgeInsets.all(8),child:TextField(controller:search,onSubmitted:(_)=>load(),decoration:const InputDecoration(hintText:'ابحث عن فيلم أو رسوم أو مسلسل',prefixIcon:Icon(Icons.search)))),
  SizedBox(height:44,child:ListView(scrollDirection:Axis.horizontal,children:[...categories.map((x)=>ChoiceChip(label:Text(x),selected:category==x,onSelected:(_){setState(()=>category=x);load();})),ChoiceChip(label:const Text('+18'),selected:category=='+18',onSelected:(_){setState(()=>category='+18');unlockAdult();})])),
  if(category=='+18')Expanded(child:adultUnlocked?adultList():const Center(child:Text('أكد العمر لفتح القسم.')))
  else ...[
   const Padding(padding:EdgeInsets.all(7),child:Text('أعمال مجانية مرشحة ببيانات ترخيص الملكية العامة؛ راجع ترخيص كل عمل لأن بيانات الرفع قد لا تكون دقيقة. تُحمّل الترجمة العربية داخل المشغّل عند توفرها.',style:TextStyle(fontSize:11,color:Colors.grey))),
   if(busy)const LinearProgressIndicator(),
   if(error!=null)Text('تعذر التحميل: '+error!),
    Expanded(
     child: rows.isEmpty && !busy
      ? const Center(child: Text('لا توجد نتائج قابلة للتشغيل بهذا التصنيف.'))
      : GridView.builder(
       padding: const EdgeInsets.all(8),
       itemCount: rows.length,
       gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: .68,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
       ),
       itemBuilder: (c, i) {
        final x = rows[i];
        return Card(
         clipBehavior: Clip.antiAlias,
         child: InkWell(
          onTap: () => Navigator.push(
           c,
           MaterialPageRoute(
            builder: (_) => CinemaPlayerV68(
             url: x['url'].toString(),
             title: x['title'].toString(),
             subtitleUrl: (x['subtitleUrl']??'').toString(),
            ),
           ),
          ),
          child: Column(
           children: [
            Expanded(
             child: Image.network(
              x['poster'].toString(),
              fit: BoxFit.cover,
              width: double.infinity,
              errorBuilder: (_, __, ___) => _fallback(),
             ),
            ),
            Padding(
             padding: const EdgeInsets.all(7),
             child: Column(
              children: [
               Text(x['title'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
               Text(x['year'].toString(), style: const TextStyle(fontSize: 10)),
               Text(
                x['arabicSub'] == true
                 ? 'ترجمة عربية متوفرة'
                 : 'الترجمة العربية غير مؤكدة',
                style: const TextStyle(fontSize: 10),
               ),
              ],
             ),
            ),
           ],
          ),
         ),
        );
       },
      ),
    ),
   if(!busy)TextButton.icon(onPressed:()=>load(more:true),icon:const Icon(Icons.expand_more),label:const Text('تحميل المزيد'))
  ]
 ]));
},caseSensitive:false).hasMatch(path)
     || RegExp(r'/episode[s]?/[^/]+/?
  }
  final anchor=RegExp(r'<a\b[^>]*href=["\x27]([^"\x27]+)["\x27][^>]*>([\s\S]*?)</a>',caseSensitive:false);
  for(final m in anchor.allMatches(html)){addEpisode(m.group(1)!,m.group(2)??'');}
  final markdownLinks=RegExp(r'\[([^\]]+)\]\((https?://[^)\s]+)\)',caseSensitive:false);
  for(final m in markdownLinks.allMatches(html)){addEpisode(m.group(2)!,m.group(1)??'');}
  final plainLinks=RegExp(r'https?://[^\s"<>]+(?:watch|play)\.php\?[^\s"<>]*vid=[^\s"<>]+',caseSensitive:false);
  for(final m in plainLinks.allMatches(html)){addEpisode(m.group(0)!,'');}
  foundEpisodes.sort((a,b){
   int number(Map<String,String> e){final m=RegExp(r'(?:الحلقة|episode|ep)\s*([0-9]+)',caseSensitive:false).firstMatch(e['title']??'');return int.tryParse(m?.group(1)??'')??99999;}
   return number(a).compareTo(number(b));
  });
  return {'title':foundTitle,'description':foundDescription,'poster':foundPoster,'episodes':foundEpisodes};
 }
 bool _useResult(Map<String,dynamic> r,String via){
  final t=(r['title']??'').toString().trim(),e=(r['episodes'] as List).cast<Map<String,String>>(),p=(r['poster']??'').toString();
  if(t.isEmpty&&e.isEmpty&&p.isEmpty)return false;
  setState((){title=t.isEmpty?'عمل من الموقع':t;description=(r['description']??'').toString();poster=p;episodes=e;method=via;error=null;});
  return true;
 }
 Future<void> _readDirect(Uri page) async {
  final response=await http.get(page,headers:{
   'User-Agent':'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36',
   'Accept':'text/html,application/xhtml+xml'
  }).timeout(const Duration(seconds:18));
  if(response.statusCode<200||response.statusCode>=300)throw Exception('رفض الموقع الطلب برمز HTTP '+response.statusCode.toString());
  final result=_parse(page,utf8.decode(response.bodyBytes,allowMalformed:true));
  if(!_useResult(result,'الاتصال المباشر'))throw Exception('وصلنا للموقع لكن لم نجد بيانات قابلة للاستيراد.');
 }
 Future<bool> _validateAndStart() async {
  FocusScope.of(context).unfocus();
  final parsed=Uri.tryParse(url.text.trim());
  if(parsed==null||!{'http','https'}.contains(parsed.scheme)||parsed.host.isEmpty||parsed.userInfo.isNotEmpty){
   setState(()=>error='أدخل رابط صفحة صحيحاً يبدأ بـ HTTP أو HTTPS.');return false;
  }
  setState((){busy=true;error=null;title=null;description=null;poster=null;episodes=[];method=null;});
  return true;
 }
 Future<void> testDirect() async {
  if(!await _validateAndStart())return;
  try{await _readDirect(Uri.parse(url.text.trim()));}
  catch(e){if(mounted)setState(()=>error='فشل الاتصال المباشر: '+e.toString().replaceFirst('Exception: ',''));}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> testReader() async {
  if(!await _validateAndStart())return;
  try{
   final page=Uri.parse(url.text.trim());
   final target='https://r.jina.ai/http://'+page.host+page.path+(page.hasQuery?'?'+page.query:'');
   final response=await http.get(Uri.parse(target),headers:{'Accept':'text/plain','User-Agent':'LoveVerse mobile importer'}).timeout(const Duration(seconds:25));
   if(response.statusCode<200||response.statusCode>=300)throw Exception('قارئ الصفحة رجع HTTP '+response.statusCode.toString());
   final result=_parse(page,utf8.decode(response.bodyBytes,allowMalformed:true));
   if(!_useResult(result,'قارئ الصفحات العام'))throw Exception('القارئ لم يرجع بيانات كافية. جرّب لصق محتوى الصفحة.');
  }catch(e){if(mounted)setState(()=>error='تعذرت طريقة قارئ الصفحة: '+e.toString().replaceFirst('Exception: ',''));}
  finally{if(mounted)setState(()=>busy=false);}
 }

 Future<void> importBatchPages() async {
  FocusScope.of(context).unfocus();
  final rawBulk=bulkUrls.text;
  final extracted=RegExp(r"""https?://[^\s"'<>),]+""",caseSensitive:false)
      .allMatches(rawBulk).map((m)=>m.group(0)!.trim()).where((x)=>x.isNotEmpty).toList();
  final lines=(extracted.isNotEmpty?extracted:rawBulk.split(RegExp(r'[\r\n,;]+')))
      .map((x)=>x.trim()).where((x)=>x.isNotEmpty).toList();
  if(lines.isEmpty){setState(()=>error='الصق روابط الأعمال؛ كل رابط بسطر مستقل.');return;}
  if(lines.length>30){setState(()=>error='الحد الأقصى 30 رابطاً في الدفعة الواحدة.');return;}
  final pages=<Uri>[];
  for(final line in lines){
   final u=Uri.tryParse(line);
   if(u==null||!{'http','https'}.contains(u.scheme)||u.host.isEmpty||u.userInfo.isNotEmpty){setState(()=>error='يوجد رابط غير صالح: $line');return;}
   if(!pages.any((p)=>p.toString()==u.toString()))pages.add(u);
  }
  setState(()=>busy=true);
  var saved=0,skipped=0;
  final problems=<String>[];
  try{
   for(final page in pages){
    try{
     String html='';
     try{
      final r=await http.get(page,headers:{'User-Agent':'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36','Accept':'text/html,application/xhtml+xml'}).timeout(const Duration(seconds:15));
      if(r.statusCode>=200&&r.statusCode<300)html=utf8.decode(r.bodyBytes,allowMalformed:true);
     }catch(_){}
     if(html.isEmpty){
      final target='https://r.jina.ai/http://'+page.host+page.path+(page.hasQuery?'?'+page.query:'');
      final r=await http.get(Uri.parse(target),headers:{'Accept':'text/plain'}).timeout(const Duration(seconds:20));
      if(r.statusCode<200||r.statusCode>=300)throw Exception('تعذر جلب الصفحة');
      html=utf8.decode(r.bodyBytes,allowMalformed:true);
     }
     final data=_parse(page,html),workTitle=(data['title']??'').toString().trim();
     if(workTitle.isEmpty)throw Exception('لم يظهر عنوان');
     final id=_externalId(page),ref=FirebaseFirestore.instance.collection('cinemaCatalog').doc('external_'+page.host.replaceAll('.','_')+'_'+id);
     final exists=await ref.get(),episodeRows=(data['episodes'] as List).cast<Map<String,String>>();
     final isSeries=RegExp(r'الحلقة|episode|الموسم|season',caseSensitive:false).hasMatch(workTitle)||episodeRows.isNotEmpty;
     final uid=FirebaseAuth.instance.currentUser?.uid;
     if(uid==null)throw Exception('انتهت جلسة الدخول');
     await ref.set({
      'title':workTitle.replaceAll(RegExp(r'\s*[-|]\s*(?:مشاهدة|تحميل).*$'),'').trim(),'originalTitle':workTitle,
      'type':isSeries?'مسلسل':'فيلم','year':'','posterUrl':(data['poster']??'').toString(),
      'backdropUrl':(data['poster']??'').toString(),'description':(data['description']??'').toString(),
      'sourceUrl':'','sourceName':'','sourceType':'','ageRating':'عام','status':'published','releaseDate':'',
      'createdBy':uid,'externalSource':page.host,'externalPageUrl':page.toString(),'externalId':id,
      'importMethod':'استيراد دفعة','episodeCount':episodeRows.length,'updatedAt':FieldValue.serverTimestamp(),
      if(!exists.exists)'createdAt':FieldValue.serverTimestamp()
     },SetOptions(merge:true));
     for(var i=0;i<episodeRows.length;i++){
      final ep=episodeRows[i],eid=ep['id']!;
      final episodeRef=ref.collection('episodes').doc('mycima_'+eid);
        await episodeRef.set({
       'title':ep['title'],'season':1,'episode':i+1,'externalPageUrl':ep['url'],'externalId':eid,
       'updatedAt':FieldValue.serverTimestamp(),if(!oldEpisode.exists)'createdAt':FieldValue.serverTimestamp()
      },SetOptions(merge:true));
     }
     if(exists.exists)skipped++;else saved++;
    }catch(e){problems.add(page.toString()+' — '+e.toString().replaceFirst('Exception: ',''));}
   }
   if(mounted)setState(()=>error='اكتملت الدفعة: أُضيف '+saved.toString()+' عمل، وحُدّث/تكرر '+skipped.toString()+'، وفشل '+problems.length.toString()+'.\n'+problems.take(4).join('\n'));
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('اكتمل الاستيراد: '+saved.toString()+' جديد • '+skipped.toString()+' مكرر/محدّث • '+problems.length.toString()+' فشل')));
  }finally{if(mounted)setState(()=>busy=false);}
 }

 void parsePasted() {
  FocusScope.of(context).unfocus();
  final page=Uri.tryParse(url.text.trim());
  if(page==null||!{'http','https'}.contains(page.scheme)||page.host.isEmpty||page.userInfo.isNotEmpty){setState(()=>error='أدخل رابط صفحة HTTP أو HTTPS صالحاً من أي موقع.');return;}
  if(pasted.text.trim().isEmpty){setState(()=>error='الصق نص الصفحة أو HTML أولاً.');return;}
  final result=_parse(page,pasted.text);
  if(!_useResult(result,'المحتوى الملصوق'))setState(()=>error='لم أجد عنواناً أو صورة أو روابط حلقات. الصق HTML الصفحة أو نص قارئ الصفحة.');
 }
 void addManualEpisodes(){
  final page=Uri.tryParse(url.text.trim());
  if(page==null||!{'http','https'}.contains(page.scheme)||page.host.isEmpty){setState(()=>error='أدخل رابط صفحة HTTP أو HTTPS أولاً.');return;}
  var added=0;
  for(final line in manualEpisodes.text.split(RegExp(r'[\r\n]+'))){
   final value=line.trim();if(value.isEmpty)continue;
   final parts=value.split('|'),link=parts.last.trim(),u=Uri.tryParse(link);
   if(u==null||u.host.isEmpty||!{'http','https'}.contains(u.scheme))continue;
   final id=_externalId(u);if(episodes.any((e)=>e['id']==id))continue;
   episodes.add({'id':id,'title':parts.length>1?parts.first.trim():'حلقة '+(episodes.length+1).toString(),'url':link});added++;
  }
  setState(()=>error=added>0?'تمت إضافة $added رابط حلقة يدوياً.':'لم أجد روابط حلقات واضحة في الأسطر؛ اكتب اسم الحلقة ثم | ثم رابط صفحتها.');
 }
 Future<void> importToLibrary() async {
  if(title==null||title!.trim().isEmpty){setState(()=>error='افحص الرابط بإحدى الطرق أولاً.');return;}
  final uid=FirebaseAuth.instance.currentUser?.uid;
  if(uid==null){setState(()=>error='سجّل الدخول بحساب المؤسس قبل الاستيراد.');return;}
  final page=Uri.parse(url.text.trim()),id=_externalId(Uri.parse(url.text.trim()));
  if(id.isEmpty){setState(()=>error='تعذر استخراج معرّف الصفحة.');return;}
  setState(()=>saving=true);
  try{
   final parent=FirebaseFirestore.instance.collection('cinemaCatalog').doc('external_'+page.host.replaceAll('.','_')+'_'+id);
   final oldParent=await parent.get();
   final batch=FirebaseFirestore.instance.batch();
   final kind=RegExp(r'الحلقة|episode|الموسم|season',caseSensitive:false).hasMatch(title!)||episodes.isNotEmpty?'مسلسل':'فيلم';
   final cleanTitle=title!.replaceAll(RegExp(r'\s*[-|]\s*(?:مشاهدة|تحميل).*$'),'').trim();
   batch.set(parent,{
    'title':cleanTitle,'originalTitle':title,'type':kind,'year':'',
    'posterUrl':poster??'','backdropUrl':poster??'','description':description??'',
    'sourceUrl':'','sourceName':'','sourceType':'',
    'ageRating':'عام','status':'published','releaseDate':'',
    'externalSource':page.host,'externalPageUrl':page.toString(),'externalId':id,
    'importMethod':method??'manual','episodeCount':episodes.length,
    'updatedAt':FieldValue.serverTimestamp(),
    if(!oldParent.exists)'createdBy':uid,
    if(!oldParent.exists)'createdAt':FieldValue.serverTimestamp()
   },SetOptions(merge:true));
   for(var i=0;i<episodes.length;i++){
    final ep=episodes[i],eid=ep['id']!;
    final seasonMatch=RegExp(r'(?:الموسم|season)\s*([0-9]+)',caseSensitive:false).firstMatch(ep['title']??'');
    final episodeMatch=RegExp(r'(?:الحلقة|episode|ep)\s*([0-9]+)',caseSensitive:false).firstMatch(ep['title']??'');
    final episodeRef=parent.collection('episodes').doc('mycima_'+eid);
    final oldEpisode=await episodeRef.get();
    batch.set(episodeRef,{
     'title':ep['title'],'season':int.tryParse(seasonMatch?.group(1)??'')??1,
     'episode':int.tryParse(episodeMatch?.group(1)??'')??i+1,
     'externalPageUrl':ep['url'],'externalId':eid,'updatedAt':FieldValue.serverTimestamp()
    },SetOptions(merge:true));
   }
   await batch.commit();
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تم حفظ بيانات العمل و'+episodes.length.toString()+' صفحة حلقة. صفحات الحلقات ليست روابط تشغيل مباشرة.')));
  }catch(e){if(mounted)setState(()=>error='تعذر الحفظ في Firestore: '+e.toString());}
  finally{if(mounted)setState(()=>saving=false);}
 }
 @override void dispose(){url.dispose();pasted.dispose();manualEpisodes.dispose();bulkUrls.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(
  appBar:AppBar(title:const Text('استيراد من مواقع الأفلام والمسلسلات')),
  body:ListView(padding:const EdgeInsets.all(16),children:[
   const Text('استيراد للهاتف فقط من مواقع متعددة: جرّب الاتصال المباشر أو قارئ الصفحة أو لصق HTML/النص. يعتمد نجاح استخراج البيانات على بنية الموقع وإتاحته؛ لا نتجاوز الحماية ولا نعتبر صفحة السيرفر رابط فيديو.',style:TextStyle(color:Colors.white70)),
   const SizedBox(height:12),
   TextField(controller:url,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'رابط صفحة الفيلم أو المسلسل أو الحلقة')),
   const SizedBox(height:10),
   Wrap(spacing:8,runSpacing:8,children:[
    FilledButton.icon(onPressed:busy||saving?null:testDirect,icon:const Icon(Icons.public),label:const Text('استيراد مباشر')),
    OutlinedButton.icon(onPressed:busy||saving?null:testReader,icon:const Icon(Icons.travel_explore),label:const Text('طريقة القارئ')),
   ]),
   if(busy||saving)const Padding(padding:EdgeInsets.all(12),child:LinearProgressIndicator()),
   if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:const TextStyle(color:Colors.orangeAccent))),
   const Divider(height:28),
   const Text('الطريقة الثالثة: الصق محتوى الصفحة',style:TextStyle(fontWeight:FontWeight.bold)),
   TextField(controller:pasted,minLines:3,maxLines:7,decoration:const InputDecoration(hintText:'الصق HTML الصفحة أو النص الذي يعرضه قارئ الصفحة')),
   Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:busy||saving?null:parsePasted,icon:const Icon(Icons.content_paste_search),label:const Text('تحليل المحتوى الملصوق'))),
   const Divider(height:28),
   const Text('إضافة روابط الحلقات يدوياً كخطة احتياط',style:TextStyle(fontWeight:FontWeight.bold)),
   const Text('كل سطر: اسم الحلقة | رابط صفحة الحلقة من أي موقع'),
   TextField(controller:manualEpisodes,minLines:2,maxLines:5,decoration:const InputDecoration(hintText:'الحلقة 1 | https://vid.mycima.cc/watch.php?vid=...')),
   Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:addManualEpisodes,icon:const Icon(Icons.playlist_add),label:const Text('إضافة الروابط إلى القائمة'))),
   const Divider(height:28),
   const Text('استيراد جماعي من مواقع متعددة — حتى 30 رابطاً دفعة واحدة',style:TextStyle(fontWeight:FontWeight.bold)),
   const Text('الصق روابط مباشرة أو قائمة CSV/JSON تحتوي روابط صفحات، حتى لو كانت ضمن نص. سيحاول الاتصال المباشر ثم قارئ الصفحة، ويتخطى الروابط المكررة.'),
   TextField(controller:bulkUrls,minLines:3,maxLines:7,keyboardType:TextInputType.multiline,decoration:const InputDecoration(hintText:'https://vid.mycima.cc/play.php?vid=...\nhttps://vid.mycima.cc/watch.php?vid=...')),
   Align(alignment:Alignment.centerLeft,child:FilledButton.tonalIcon(onPressed:busy||saving?null:importBatchPages,icon:const Icon(Icons.playlist_add_check),label:const Text('استيراد كل الروابط'))),
   if(title!=null)...[
    const Divider(height:24),
    Text(title!,style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    if(poster!=null&&poster!.startsWith('http'))Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Image.network(poster!,height:180,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const SizedBox.shrink())),
    if(description!=null&&description!.isNotEmpty)Text(description!),
    Text('طريقة الجلب: '+(method??'—')+' • صفحات الحلقات: '+episodes.length.toString()),
    if(episodes.isEmpty)const Text('لم يتم اكتشاف حلقات بعد. يمكنك إضافة روابطها في الحقل الاحتياطي.'),
    ...episodes.map((e)=>ListTile(dense:true,leading:const Icon(Icons.link),title:Text(e['title']!),subtitle:Text(e['url']!,maxLines:1,overflow:TextOverflow.ellipsis))),
    const SizedBox(height:12),
    FilledButton.icon(onPressed:saving?null:importToLibrary,icon:const Icon(Icons.download_done),label:Text(saving?'جارٍ الحفظ...':'حفظ العمل والحلقات في المكتبة'))
   ]
  ])
 ));
}
class _OpenCatalog extends StatefulWidget {
 const _OpenCatalog();
 @override State<_OpenCatalog> createState()=>_OpenCatalogState();
}
class _OpenCatalogState extends State<_OpenCatalog> {
 final search=TextEditingController();
 String category='الأكثر مشاهدة';
 bool busy=false,adultUnlocked=false;
 String? error;
 List<Map<String,dynamic>> rows=[];
 int page=1;
 static const categories=['الأكثر مشاهدة','أفلام كلاسيكية','رسوم وأنمي','وثائقيات','أفلام قصيرة','مسلسلات','أفلام عربية'];
 @override void initState(){super.initState();load();}
 @override void dispose(){search.dispose();super.dispose();}
 String get query {
  final term=search.text.trim();
  String q='mediatype:movies AND licenseurl:*publicdomain*';
  if(category=='أفلام كلاسيكية')q+=' AND collection:feature_films';
  if(category=='رسوم وأنمي')q+=' AND (subject:animation OR subject:cartoon OR subject:anime)';
  if(category=='وثائقيات')q+=' AND (subject:documentary OR subject:history OR subject:science)';
  if(category=='أفلام قصيرة')q+=' AND (subject:short OR runtime:[0 TO 1800])';
  if(category=='مسلسلات')q+=' AND collection:classic_tv';
  if(category=='أفلام عربية')q+=' AND (language:Arabic OR subject:Arabic)';
  if(term.isNotEmpty)q+=' AND "'+term.replaceAll('"','')+'"';
  return q;
 }
 Future<void> load({bool more=false}) async {
  if(busy)return;
  setState((){busy=true;error=null;});
  if(!more){page=1;rows=[];}else{page++;}
  try{
   final uri=Uri.https('archive.org','/advancedsearch.php',{'q':query,'fl[]':'identifier,title,year,licenseurl','rows':'35','page':page.toString(),'output':'json','sort[]':'downloads desc'});
   final res=await http.get(uri).timeout(const Duration(seconds:25));
   if(res.statusCode!=200)throw Exception('Archive unavailable: '+res.statusCode.toString());
   final json=jsonDecode(utf8.decode(res.bodyBytes)) as Map<String,dynamic>;
   final docs=((json['response'] as Map?)?['docs'] as List?)??[];
   final found=<Map<String,dynamic>>[];
   for(final raw in docs){
    if(raw is! Map)continue;
    final id=(raw['identifier']??'').toString();if(id.isEmpty)continue;
    final license=(raw['licenseurl']??'').toString().toLowerCase();if(!license.contains('publicdomain'))continue;
    try{
     final mr=await http.get(Uri.https('archive.org','/metadata/'+id)).timeout(const Duration(seconds:15));
     if(mr.statusCode!=200)continue;
     final md=jsonDecode(utf8.decode(mr.bodyBytes)) as Map<String,dynamic>;
     final files=(md['files'] as List?)??[];
     final playable=files.whereType<Map>().where((x){
      final n=(x['name']??'').toString().toLowerCase(),fmt=(x['format']??'').toString().toLowerCase();
      final size=int.tryParse((x['size']??'0').toString())??0;
      return n.endsWith('.mp4')&&!n.contains('_thumb')&&size>1000000&&(fmt.contains('mpeg4')||fmt.contains('h.264')||fmt.contains('mp4'));
     }).toList();
     if(playable.isEmpty)continue;
     playable.sort((a,b)=>(int.tryParse((b['size']??'0').toString())??0).compareTo(int.tryParse((a['size']??'0').toString())??0));
     final filename=(playable.first['name']??'').toString();
     final subs=files.whereType<Map>().where((x){final n=(x['name']??'').toString().toLowerCase();return(n.endsWith('.srt')||n.endsWith('.vtt'))&&(n.contains('arab')||n.contains('ara')||n.contains('ar_'));}).toList();
     final mediaUrl='https://archive.org/download/'+id+'/'+Uri.encodeComponent(filename);
     final check=await http.head(Uri.parse(mediaUrl)).timeout(const Duration(seconds:12));
     final contentType=(check.headers['content-type']??'').toLowerCase();
     if(check.statusCode<200||check.statusCode>=400||(!contentType.contains('video')&&!contentType.contains('octet-stream')))continue;
     String subUrl='';
     for(final sub in subs){final subName=(sub['name']??'').toString();if(subName.isEmpty)continue;final candidate='https://archive.org/download/'+id+'/'+Uri.encodeComponent(subName);try{final sr=await http.get(Uri.parse(candidate)).timeout(const Duration(seconds:10));if(sr.statusCode>=200&&sr.statusCode<300&&RegExp(r'[\u0600-\u06FF]').hasMatch(utf8.decode(sr.bodyBytes,allowMalformed:true))){subUrl=candidate;break;}}catch(_){}}
     found.add({'title':(raw['title']??id).toString(),'year':(raw['year']??'').toString(),'url':mediaUrl,'poster':'https://archive.org/services/img/'+id,'arabicSub':subUrl.isNotEmpty,'subtitleUrl':subUrl});
    }catch(e){debugPrint('Skipped item: '+e.toString());}
   }
   if(mounted)setState(()=>rows=more?[...rows,...found]:found);
  }catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> unlockAdult()async{
  final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('تصنيف +18'),content:const Text('للبالغين فقط. هل تؤكد أن عمرك 18 سنة أو أكثر؟'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('رجوع')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('أؤكد 18+'))]));
  if(ok==true&&mounted)setState(()=>adultUnlocked=true);
 }
 Widget adultList()=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:FirebaseFirestore.instance.collection(_col).where('status',isEqualTo:'published').where('ageRating',isEqualTo:'18+').limit(60).snapshots(),builder:(c,s){
  if(!s.hasData)return const Center(child:CircularProgressIndicator());
  final docs=s.data!.docs;
  if(docs.isEmpty)return const Center(child:Text('لا توجد أعمال مصنفة +18 حالياً.'));
  return GridView.builder(itemCount:docs.length,gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:2,childAspectRatio:.68),itemBuilder:(c,i){final d=docs[i],x=d.data(),p=(x['posterUrl']??'').toString();return Card(child:ListTile(title:Text((x['title']??'').toString()),subtitle:const Text('18+'),onTap:()=>_details(c,d)));});
 });
 @override Widget build(BuildContext c)=>Directionality(textDirection:TextDirection.rtl,child:Column(children:[
  Padding(padding:const EdgeInsets.all(8),child:TextField(controller:search,onSubmitted:(_)=>load(),decoration:const InputDecoration(hintText:'ابحث عن فيلم أو رسوم أو مسلسل',prefixIcon:Icon(Icons.search)))),
  SizedBox(height:44,child:ListView(scrollDirection:Axis.horizontal,children:[...categories.map((x)=>ChoiceChip(label:Text(x),selected:category==x,onSelected:(_){setState(()=>category=x);load();})),ChoiceChip(label:const Text('+18'),selected:category=='+18',onSelected:(_){setState(()=>category='+18');unlockAdult();})])),
  if(category=='+18')Expanded(child:adultUnlocked?adultList():const Center(child:Text('أكد العمر لفتح القسم.')))
  else ...[
   const Padding(padding:EdgeInsets.all(7),child:Text('أعمال مجانية مرشحة ببيانات ترخيص الملكية العامة؛ راجع ترخيص كل عمل لأن بيانات الرفع قد لا تكون دقيقة. تُحمّل الترجمة العربية داخل المشغّل عند توفرها.',style:TextStyle(fontSize:11,color:Colors.grey))),
   if(busy)const LinearProgressIndicator(),
   if(error!=null)Text('تعذر التحميل: '+error!),
    Expanded(
     child: rows.isEmpty && !busy
      ? const Center(child: Text('لا توجد نتائج قابلة للتشغيل بهذا التصنيف.'))
      : GridView.builder(
       padding: const EdgeInsets.all(8),
       itemCount: rows.length,
       gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: .68,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
       ),
       itemBuilder: (c, i) {
        final x = rows[i];
        return Card(
         clipBehavior: Clip.antiAlias,
         child: InkWell(
          onTap: () => Navigator.push(
           c,
           MaterialPageRoute(
            builder: (_) => CinemaPlayerV68(
             url: x['url'].toString(),
             title: x['title'].toString(),
             subtitleUrl: (x['subtitleUrl']??'').toString(),
            ),
           ),
          ),
          child: Column(
           children: [
            Expanded(
             child: Image.network(
              x['poster'].toString(),
              fit: BoxFit.cover,
              width: double.infinity,
              errorBuilder: (_, __, ___) => _fallback(),
             ),
            ),
            Padding(
             padding: const EdgeInsets.all(7),
             child: Column(
              children: [
               Text(x['title'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
               Text(x['year'].toString(), style: const TextStyle(fontSize: 10)),
               Text(
                x['arabicSub'] == true
                 ? 'ترجمة عربية متوفرة'
                 : 'الترجمة العربية غير مؤكدة',
                style: const TextStyle(fontSize: 10),
               ),
              ],
             ),
            ),
           ],
          ),
         ),
        );
       },
      ),
    ),
   if(!busy)TextButton.icon(onPressed:()=>load(more:true),icon:const Icon(Icons.expand_more),label:const Text('تحميل المزيد'))
  ]
 ]));
},caseSensitive:false).hasMatch(path);
   if(!isEpisodePage)return;
   if(parsed.queryParameters.containsKey('vid')&&parsed.queryParameters['vid']!.trim().isEmpty)return;
   final id=_externalId(parsed);
   if(foundEpisodes.any((e)=>e['id']==id))return;
   final text=label.trim().isEmpty?'حلقة '+(foundEpisodes.length+1).toString():_clean(label);
   foundEpisodes.add({'id':id,'title':text,'url':absolute});
  }
  final anchor=RegExp(r'<a\b[^>]*href=["\x27]([^"\x27]+)["\x27][^>]*>([\s\S]*?)</a>',caseSensitive:false);
  for(final m in anchor.allMatches(html)){addEpisode(m.group(1)!,m.group(2)??'');}
  final markdownLinks=RegExp(r'\[([^\]]+)\]\((https?://[^)\s]+)\)',caseSensitive:false);
  for(final m in markdownLinks.allMatches(html)){addEpisode(m.group(2)!,m.group(1)??'');}
  final plainLinks=RegExp(r'https?://[^\s"<>]+(?:watch|play)\.php\?[^\s"<>]*vid=[^\s"<>]+',caseSensitive:false);
  for(final m in plainLinks.allMatches(html)){addEpisode(m.group(0)!,'');}
  foundEpisodes.sort((a,b){
   int number(Map<String,String> e){final m=RegExp(r'(?:الحلقة|episode|ep)\s*([0-9]+)',caseSensitive:false).firstMatch(e['title']??'');return int.tryParse(m?.group(1)??'')??99999;}
   return number(a).compareTo(number(b));
  });
  return {'title':foundTitle,'description':foundDescription,'poster':foundPoster,'episodes':foundEpisodes};
 }
 bool _useResult(Map<String,dynamic> r,String via){
  final t=(r['title']??'').toString().trim(),e=(r['episodes'] as List).cast<Map<String,String>>(),p=(r['poster']??'').toString();
  if(t.isEmpty&&e.isEmpty&&p.isEmpty)return false;
  setState((){title=t.isEmpty?'عمل من الموقع':t;description=(r['description']??'').toString();poster=p;episodes=e;method=via;error=null;});
  return true;
 }
 Future<void> _readDirect(Uri page) async {
  final response=await http.get(page,headers:{
   'User-Agent':'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36',
   'Accept':'text/html,application/xhtml+xml'
  }).timeout(const Duration(seconds:18));
  if(response.statusCode<200||response.statusCode>=300)throw Exception('رفض الموقع الطلب برمز HTTP '+response.statusCode.toString());
  final result=_parse(page,utf8.decode(response.bodyBytes,allowMalformed:true));
  if(!_useResult(result,'الاتصال المباشر'))throw Exception('وصلنا للموقع لكن لم نجد بيانات قابلة للاستيراد.');
 }
 Future<bool> _validateAndStart() async {
  FocusScope.of(context).unfocus();
  final parsed=Uri.tryParse(url.text.trim());
  if(parsed==null||!{'http','https'}.contains(parsed.scheme)||parsed.host.isEmpty||parsed.userInfo.isNotEmpty){
   setState(()=>error='أدخل رابط صفحة صحيحاً يبدأ بـ HTTP أو HTTPS.');return false;
  }
  setState((){busy=true;error=null;title=null;description=null;poster=null;episodes=[];method=null;});
  return true;
 }
 Future<void> testDirect() async {
  if(!await _validateAndStart())return;
  try{await _readDirect(Uri.parse(url.text.trim()));}
  catch(e){if(mounted)setState(()=>error='فشل الاتصال المباشر: '+e.toString().replaceFirst('Exception: ',''));}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> testReader() async {
  if(!await _validateAndStart())return;
  try{
   final page=Uri.parse(url.text.trim());
   final target='https://r.jina.ai/http://'+page.host+page.path+(page.hasQuery?'?'+page.query:'');
   final response=await http.get(Uri.parse(target),headers:{'Accept':'text/plain','User-Agent':'LoveVerse mobile importer'}).timeout(const Duration(seconds:25));
   if(response.statusCode<200||response.statusCode>=300)throw Exception('قارئ الصفحة رجع HTTP '+response.statusCode.toString());
   final result=_parse(page,utf8.decode(response.bodyBytes,allowMalformed:true));
   if(!_useResult(result,'قارئ الصفحات العام'))throw Exception('القارئ لم يرجع بيانات كافية. جرّب لصق محتوى الصفحة.');
  }catch(e){if(mounted)setState(()=>error='تعذرت طريقة قارئ الصفحة: '+e.toString().replaceFirst('Exception: ',''));}
  finally{if(mounted)setState(()=>busy=false);}
 }

 Future<void> importBatchPages() async {
  FocusScope.of(context).unfocus();
  final rawBulk=bulkUrls.text;
  final extracted=RegExp(r"""https?://[^\s"'<>),]+""",caseSensitive:false)
      .allMatches(rawBulk).map((m)=>m.group(0)!.trim()).where((x)=>x.isNotEmpty).toList();
  final lines=(extracted.isNotEmpty?extracted:rawBulk.split(RegExp(r'[\r\n,;]+')))
      .map((x)=>x.trim()).where((x)=>x.isNotEmpty).toList();
  if(lines.isEmpty){setState(()=>error='الصق روابط الأعمال؛ كل رابط بسطر مستقل.');return;}
  if(lines.length>30){setState(()=>error='الحد الأقصى 30 رابطاً في الدفعة الواحدة.');return;}
  final pages=<Uri>[];
  for(final line in lines){
   final u=Uri.tryParse(line);
   if(u==null||!{'http','https'}.contains(u.scheme)||u.host.isEmpty||u.userInfo.isNotEmpty){setState(()=>error='يوجد رابط غير صالح: $line');return;}
   if(!pages.any((p)=>p.toString()==u.toString()))pages.add(u);
  }
  setState(()=>busy=true);
  var saved=0,skipped=0;
  final problems=<String>[];
  try{
   for(final page in pages){
    try{
     String html='';
     try{
      final r=await http.get(page,headers:{'User-Agent':'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36','Accept':'text/html,application/xhtml+xml'}).timeout(const Duration(seconds:15));
      if(r.statusCode>=200&&r.statusCode<300)html=utf8.decode(r.bodyBytes,allowMalformed:true);
     }catch(_){}
     if(html.isEmpty){
      final target='https://r.jina.ai/http://'+page.host+page.path+(page.hasQuery?'?'+page.query:'');
      final r=await http.get(Uri.parse(target),headers:{'Accept':'text/plain'}).timeout(const Duration(seconds:20));
      if(r.statusCode<200||r.statusCode>=300)throw Exception('تعذر جلب الصفحة');
      html=utf8.decode(r.bodyBytes,allowMalformed:true);
     }
     final data=_parse(page,html),workTitle=(data['title']??'').toString().trim();
     if(workTitle.isEmpty)throw Exception('لم يظهر عنوان');
     final id=_externalId(page),ref=FirebaseFirestore.instance.collection('cinemaCatalog').doc('external_'+page.host.replaceAll('.','_')+'_'+id);
     final exists=await ref.get(),episodeRows=(data['episodes'] as List).cast<Map<String,String>>();
     final isSeries=RegExp(r'الحلقة|episode|الموسم|season',caseSensitive:false).hasMatch(workTitle)||episodeRows.isNotEmpty;
     final uid=FirebaseAuth.instance.currentUser?.uid;
     if(uid==null)throw Exception('انتهت جلسة الدخول');
     await ref.set({
      'title':workTitle.replaceAll(RegExp(r'\s*[-|]\s*(?:مشاهدة|تحميل).*$'),'').trim(),'originalTitle':workTitle,
      'type':isSeries?'مسلسل':'فيلم','year':'','posterUrl':(data['poster']??'').toString(),
      'backdropUrl':(data['poster']??'').toString(),'description':(data['description']??'').toString(),
      'sourceUrl':'','sourceName':'','sourceType':'','ageRating':'عام','status':'published','releaseDate':'',
      'createdBy':uid,'externalSource':page.host,'externalPageUrl':page.toString(),'externalId':id,
      'importMethod':'استيراد دفعة','episodeCount':episodeRows.length,'updatedAt':FieldValue.serverTimestamp(),
      if(!exists.exists)'createdAt':FieldValue.serverTimestamp()
     },SetOptions(merge:true));
     for(var i=0;i<episodeRows.length;i++){
      final ep=episodeRows[i],eid=ep['id']!;
      final episodeRef=ref.collection('episodes').doc('mycima_'+eid);
        await episodeRef.set({
       'title':ep['title'],'season':1,'episode':i+1,'externalPageUrl':ep['url'],'externalId':eid,
       'updatedAt':FieldValue.serverTimestamp(),if(!oldEpisode.exists)'createdAt':FieldValue.serverTimestamp()
      },SetOptions(merge:true));
     }
     if(exists.exists)skipped++;else saved++;
    }catch(e){problems.add(page.toString()+' — '+e.toString().replaceFirst('Exception: ',''));}
   }
   if(mounted)setState(()=>error='اكتملت الدفعة: أُضيف '+saved.toString()+' عمل، وحُدّث/تكرر '+skipped.toString()+'، وفشل '+problems.length.toString()+'.\n'+problems.take(4).join('\n'));
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('اكتمل الاستيراد: '+saved.toString()+' جديد • '+skipped.toString()+' مكرر/محدّث • '+problems.length.toString()+' فشل')));
  }finally{if(mounted)setState(()=>busy=false);}
 }

 void parsePasted() {
  FocusScope.of(context).unfocus();
  final page=Uri.tryParse(url.text.trim());
  if(page==null||!{'http','https'}.contains(page.scheme)||page.host.isEmpty||page.userInfo.isNotEmpty){setState(()=>error='أدخل رابط صفحة HTTP أو HTTPS صالحاً من أي موقع.');return;}
  if(pasted.text.trim().isEmpty){setState(()=>error='الصق نص الصفحة أو HTML أولاً.');return;}
  final result=_parse(page,pasted.text);
  if(!_useResult(result,'المحتوى الملصوق'))setState(()=>error='لم أجد عنواناً أو صورة أو روابط حلقات. الصق HTML الصفحة أو نص قارئ الصفحة.');
 }
 void addManualEpisodes(){
  final page=Uri.tryParse(url.text.trim());
  if(page==null||!{'http','https'}.contains(page.scheme)||page.host.isEmpty){setState(()=>error='أدخل رابط صفحة HTTP أو HTTPS أولاً.');return;}
  var added=0;
  for(final line in manualEpisodes.text.split(RegExp(r'[\r\n]+'))){
   final value=line.trim();if(value.isEmpty)continue;
   final parts=value.split('|'),link=parts.last.trim(),u=Uri.tryParse(link);
   if(u==null||u.host.isEmpty||!{'http','https'}.contains(u.scheme))continue;
   final id=_externalId(u);if(episodes.any((e)=>e['id']==id))continue;
   episodes.add({'id':id,'title':parts.length>1?parts.first.trim():'حلقة '+(episodes.length+1).toString(),'url':link});added++;
  }
  setState(()=>error=added>0?'تمت إضافة $added رابط حلقة يدوياً.':'لم أجد روابط حلقات واضحة في الأسطر؛ اكتب اسم الحلقة ثم | ثم رابط صفحتها.');
 }
 Future<void> importToLibrary() async {
  if(title==null||title!.trim().isEmpty){setState(()=>error='افحص الرابط بإحدى الطرق أولاً.');return;}
  final uid=FirebaseAuth.instance.currentUser?.uid;
  if(uid==null){setState(()=>error='سجّل الدخول بحساب المؤسس قبل الاستيراد.');return;}
  final page=Uri.parse(url.text.trim()),id=_externalId(Uri.parse(url.text.trim()));
  if(id.isEmpty){setState(()=>error='تعذر استخراج معرّف الصفحة.');return;}
  setState(()=>saving=true);
  try{
   final parent=FirebaseFirestore.instance.collection('cinemaCatalog').doc('external_'+page.host.replaceAll('.','_')+'_'+id);
   final oldParent=await parent.get();
   final batch=FirebaseFirestore.instance.batch();
   final kind=RegExp(r'الحلقة|episode|الموسم|season',caseSensitive:false).hasMatch(title!)||episodes.isNotEmpty?'مسلسل':'فيلم';
   final cleanTitle=title!.replaceAll(RegExp(r'\s*[-|]\s*(?:مشاهدة|تحميل).*$'),'').trim();
   batch.set(parent,{
    'title':cleanTitle,'originalTitle':title,'type':kind,'year':'',
    'posterUrl':poster??'','backdropUrl':poster??'','description':description??'',
    'sourceUrl':'','sourceName':'','sourceType':'',
    'ageRating':'عام','status':'published','releaseDate':'',
    'externalSource':page.host,'externalPageUrl':page.toString(),'externalId':id,
    'importMethod':method??'manual','episodeCount':episodes.length,
    'updatedAt':FieldValue.serverTimestamp(),
    if(!oldParent.exists)'createdBy':uid,
    if(!oldParent.exists)'createdAt':FieldValue.serverTimestamp()
   },SetOptions(merge:true));
   for(var i=0;i<episodes.length;i++){
    final ep=episodes[i],eid=ep['id']!;
    final seasonMatch=RegExp(r'(?:الموسم|season)\s*([0-9]+)',caseSensitive:false).firstMatch(ep['title']??'');
    final episodeMatch=RegExp(r'(?:الحلقة|episode|ep)\s*([0-9]+)',caseSensitive:false).firstMatch(ep['title']??'');
    final episodeRef=parent.collection('episodes').doc('mycima_'+eid);
    final oldEpisode=await episodeRef.get();
    batch.set(episodeRef,{
     'title':ep['title'],'season':int.tryParse(seasonMatch?.group(1)??'')??1,
     'episode':int.tryParse(episodeMatch?.group(1)??'')??i+1,
     'externalPageUrl':ep['url'],'externalId':eid,'updatedAt':FieldValue.serverTimestamp()
    },SetOptions(merge:true));
   }
   await batch.commit();
   if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('تم حفظ بيانات العمل و'+episodes.length.toString()+' صفحة حلقة. صفحات الحلقات ليست روابط تشغيل مباشرة.')));
  }catch(e){if(mounted)setState(()=>error='تعذر الحفظ في Firestore: '+e.toString());}
  finally{if(mounted)setState(()=>saving=false);}
 }
 @override void dispose(){url.dispose();pasted.dispose();manualEpisodes.dispose();bulkUrls.dispose();super.dispose();}
 @override Widget build(BuildContext context)=>Directionality(textDirection:TextDirection.rtl,child:Scaffold(
  appBar:AppBar(title:const Text('استيراد من مواقع الأفلام والمسلسلات')),
  body:ListView(padding:const EdgeInsets.all(16),children:[
   const Text('استيراد للهاتف فقط من مواقع متعددة: جرّب الاتصال المباشر أو قارئ الصفحة أو لصق HTML/النص. يعتمد نجاح استخراج البيانات على بنية الموقع وإتاحته؛ لا نتجاوز الحماية ولا نعتبر صفحة السيرفر رابط فيديو.',style:TextStyle(color:Colors.white70)),
   const SizedBox(height:12),
   TextField(controller:url,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'رابط صفحة الفيلم أو المسلسل أو الحلقة')),
   const SizedBox(height:10),
   Wrap(spacing:8,runSpacing:8,children:[
    FilledButton.icon(onPressed:busy||saving?null:testDirect,icon:const Icon(Icons.public),label:const Text('استيراد مباشر')),
    OutlinedButton.icon(onPressed:busy||saving?null:testReader,icon:const Icon(Icons.travel_explore),label:const Text('طريقة القارئ')),
   ]),
   if(busy||saving)const Padding(padding:EdgeInsets.all(12),child:LinearProgressIndicator()),
   if(error!=null)Padding(padding:const EdgeInsets.only(top:12),child:Text(error!,style:const TextStyle(color:Colors.orangeAccent))),
   const Divider(height:28),
   const Text('الطريقة الثالثة: الصق محتوى الصفحة',style:TextStyle(fontWeight:FontWeight.bold)),
   TextField(controller:pasted,minLines:3,maxLines:7,decoration:const InputDecoration(hintText:'الصق HTML الصفحة أو النص الذي يعرضه قارئ الصفحة')),
   Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:busy||saving?null:parsePasted,icon:const Icon(Icons.content_paste_search),label:const Text('تحليل المحتوى الملصوق'))),
   const Divider(height:28),
   const Text('إضافة روابط الحلقات يدوياً كخطة احتياط',style:TextStyle(fontWeight:FontWeight.bold)),
   const Text('كل سطر: اسم الحلقة | رابط صفحة الحلقة من أي موقع'),
   TextField(controller:manualEpisodes,minLines:2,maxLines:5,decoration:const InputDecoration(hintText:'الحلقة 1 | https://vid.mycima.cc/watch.php?vid=...')),
   Align(alignment:Alignment.centerLeft,child:TextButton.icon(onPressed:addManualEpisodes,icon:const Icon(Icons.playlist_add),label:const Text('إضافة الروابط إلى القائمة'))),
   const Divider(height:28),
   const Text('استيراد جماعي من مواقع متعددة — حتى 30 رابطاً دفعة واحدة',style:TextStyle(fontWeight:FontWeight.bold)),
   const Text('الصق روابط مباشرة أو قائمة CSV/JSON تحتوي روابط صفحات، حتى لو كانت ضمن نص. سيحاول الاتصال المباشر ثم قارئ الصفحة، ويتخطى الروابط المكررة.'),
   TextField(controller:bulkUrls,minLines:3,maxLines:7,keyboardType:TextInputType.multiline,decoration:const InputDecoration(hintText:'https://vid.mycima.cc/play.php?vid=...\nhttps://vid.mycima.cc/watch.php?vid=...')),
   Align(alignment:Alignment.centerLeft,child:FilledButton.tonalIcon(onPressed:busy||saving?null:importBatchPages,icon:const Icon(Icons.playlist_add_check),label:const Text('استيراد كل الروابط'))),
   if(title!=null)...[
    const Divider(height:24),
    Text(title!,style:const TextStyle(fontSize:19,fontWeight:FontWeight.bold)),
    if(poster!=null&&poster!.startsWith('http'))Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Image.network(poster!,height:180,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const SizedBox.shrink())),
    if(description!=null&&description!.isNotEmpty)Text(description!),
    Text('طريقة الجلب: '+(method??'—')+' • صفحات الحلقات: '+episodes.length.toString()),
    if(episodes.isEmpty)const Text('لم يتم اكتشاف حلقات بعد. يمكنك إضافة روابطها في الحقل الاحتياطي.'),
    ...episodes.map((e)=>ListTile(dense:true,leading:const Icon(Icons.link),title:Text(e['title']!),subtitle:Text(e['url']!,maxLines:1,overflow:TextOverflow.ellipsis))),
    const SizedBox(height:12),
    FilledButton.icon(onPressed:saving?null:importToLibrary,icon:const Icon(Icons.download_done),label:Text(saving?'جارٍ الحفظ...':'حفظ العمل والحلقات في المكتبة'))
   ]
  ])
 ));
}
class _OpenCatalog extends StatefulWidget {
 const _OpenCatalog();
 @override State<_OpenCatalog> createState()=>_OpenCatalogState();
}
class _OpenCatalogState extends State<_OpenCatalog> {
 final search=TextEditingController();
 String category='الأكثر مشاهدة';
 bool busy=false,adultUnlocked=false;
 String? error;
 List<Map<String,dynamic>> rows=[];
 int page=1;
 static const categories=['الأكثر مشاهدة','أفلام كلاسيكية','رسوم وأنمي','وثائقيات','أفلام قصيرة','مسلسلات','أفلام عربية'];
 @override void initState(){super.initState();load();}
 @override void dispose(){search.dispose();super.dispose();}
 String get query {
  final term=search.text.trim();
  String q='mediatype:movies AND licenseurl:*publicdomain*';
  if(category=='أفلام كلاسيكية')q+=' AND collection:feature_films';
  if(category=='رسوم وأنمي')q+=' AND (subject:animation OR subject:cartoon OR subject:anime)';
  if(category=='وثائقيات')q+=' AND (subject:documentary OR subject:history OR subject:science)';
  if(category=='أفلام قصيرة')q+=' AND (subject:short OR runtime:[0 TO 1800])';
  if(category=='مسلسلات')q+=' AND collection:classic_tv';
  if(category=='أفلام عربية')q+=' AND (language:Arabic OR subject:Arabic)';
  if(term.isNotEmpty)q+=' AND "'+term.replaceAll('"','')+'"';
  return q;
 }
 Future<void> load({bool more=false}) async {
  if(busy)return;
  setState((){busy=true;error=null;});
  if(!more){page=1;rows=[];}else{page++;}
  try{
   final uri=Uri.https('archive.org','/advancedsearch.php',{'q':query,'fl[]':'identifier,title,year,licenseurl','rows':'35','page':page.toString(),'output':'json','sort[]':'downloads desc'});
   final res=await http.get(uri).timeout(const Duration(seconds:25));
   if(res.statusCode!=200)throw Exception('Archive unavailable: '+res.statusCode.toString());
   final json=jsonDecode(utf8.decode(res.bodyBytes)) as Map<String,dynamic>;
   final docs=((json['response'] as Map?)?['docs'] as List?)??[];
   final found=<Map<String,dynamic>>[];
   for(final raw in docs){
    if(raw is! Map)continue;
    final id=(raw['identifier']??'').toString();if(id.isEmpty)continue;
    final license=(raw['licenseurl']??'').toString().toLowerCase();if(!license.contains('publicdomain'))continue;
    try{
     final mr=await http.get(Uri.https('archive.org','/metadata/'+id)).timeout(const Duration(seconds:15));
     if(mr.statusCode!=200)continue;
     final md=jsonDecode(utf8.decode(mr.bodyBytes)) as Map<String,dynamic>;
     final files=(md['files'] as List?)??[];
     final playable=files.whereType<Map>().where((x){
      final n=(x['name']??'').toString().toLowerCase(),fmt=(x['format']??'').toString().toLowerCase();
      final size=int.tryParse((x['size']??'0').toString())??0;
      return n.endsWith('.mp4')&&!n.contains('_thumb')&&size>1000000&&(fmt.contains('mpeg4')||fmt.contains('h.264')||fmt.contains('mp4'));
     }).toList();
     if(playable.isEmpty)continue;
     playable.sort((a,b)=>(int.tryParse((b['size']??'0').toString())??0).compareTo(int.tryParse((a['size']??'0').toString())??0));
     final filename=(playable.first['name']??'').toString();
     final subs=files.whereType<Map>().where((x){final n=(x['name']??'').toString().toLowerCase();return(n.endsWith('.srt')||n.endsWith('.vtt'))&&(n.contains('arab')||n.contains('ara')||n.contains('ar_'));}).toList();
     final mediaUrl='https://archive.org/download/'+id+'/'+Uri.encodeComponent(filename);
     final check=await http.head(Uri.parse(mediaUrl)).timeout(const Duration(seconds:12));
     final contentType=(check.headers['content-type']??'').toLowerCase();
     if(check.statusCode<200||check.statusCode>=400||(!contentType.contains('video')&&!contentType.contains('octet-stream')))continue;
     String subUrl='';
     for(final sub in subs){final subName=(sub['name']??'').toString();if(subName.isEmpty)continue;final candidate='https://archive.org/download/'+id+'/'+Uri.encodeComponent(subName);try{final sr=await http.get(Uri.parse(candidate)).timeout(const Duration(seconds:10));if(sr.statusCode>=200&&sr.statusCode<300&&RegExp(r'[\u0600-\u06FF]').hasMatch(utf8.decode(sr.bodyBytes,allowMalformed:true))){subUrl=candidate;break;}}catch(_){}}
     found.add({'title':(raw['title']??id).toString(),'year':(raw['year']??'').toString(),'url':mediaUrl,'poster':'https://archive.org/services/img/'+id,'arabicSub':subUrl.isNotEmpty,'subtitleUrl':subUrl});
    }catch(e){debugPrint('Skipped item: '+e.toString());}
   }
   if(mounted)setState(()=>rows=more?[...rows,...found]:found);
  }catch(e){if(mounted)setState(()=>error=e.toString());}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> unlockAdult()async{
  final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('تصنيف +18'),content:const Text('للبالغين فقط. هل تؤكد أن عمرك 18 سنة أو أكثر؟'),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:const Text('رجوع')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('أؤكد 18+'))]));
  if(ok==true&&mounted)setState(()=>adultUnlocked=true);
 }
 Widget adultList()=>StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream:FirebaseFirestore.instance.collection(_col).where('status',isEqualTo:'published').where('ageRating',isEqualTo:'18+').limit(60).snapshots(),builder:(c,s){
  if(!s.hasData)return const Center(child:CircularProgressIndicator());
  final docs=s.data!.docs;
  if(docs.isEmpty)return const Center(child:Text('لا توجد أعمال مصنفة +18 حالياً.'));
  return GridView.builder(itemCount:docs.length,gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:2,childAspectRatio:.68),itemBuilder:(c,i){final d=docs[i],x=d.data(),p=(x['posterUrl']??'').toString();return Card(child:ListTile(title:Text((x['title']??'').toString()),subtitle:const Text('18+'),onTap:()=>_details(c,d)));});
 });
 @override Widget build(BuildContext c)=>Directionality(textDirection:TextDirection.rtl,child:Column(children:[
  Padding(padding:const EdgeInsets.all(8),child:TextField(controller:search,onSubmitted:(_)=>load(),decoration:const InputDecoration(hintText:'ابحث عن فيلم أو رسوم أو مسلسل',prefixIcon:Icon(Icons.search)))),
  SizedBox(height:44,child:ListView(scrollDirection:Axis.horizontal,children:[...categories.map((x)=>ChoiceChip(label:Text(x),selected:category==x,onSelected:(_){setState(()=>category=x);load();})),ChoiceChip(label:const Text('+18'),selected:category=='+18',onSelected:(_){setState(()=>category='+18');unlockAdult();})])),
  if(category=='+18')Expanded(child:adultUnlocked?adultList():const Center(child:Text('أكد العمر لفتح القسم.')))
  else ...[
   const Padding(padding:EdgeInsets.all(7),child:Text('أعمال مجانية مرشحة ببيانات ترخيص الملكية العامة؛ راجع ترخيص كل عمل لأن بيانات الرفع قد لا تكون دقيقة. تُحمّل الترجمة العربية داخل المشغّل عند توفرها.',style:TextStyle(fontSize:11,color:Colors.grey))),
   if(busy)const LinearProgressIndicator(),
   if(error!=null)Text('تعذر التحميل: '+error!),
    Expanded(
     child: rows.isEmpty && !busy
      ? const Center(child: Text('لا توجد نتائج قابلة للتشغيل بهذا التصنيف.'))
      : GridView.builder(
       padding: const EdgeInsets.all(8),
       itemCount: rows.length,
       gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: .68,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
       ),
       itemBuilder: (c, i) {
        final x = rows[i];
        return Card(
         clipBehavior: Clip.antiAlias,
         child: InkWell(
          onTap: () => Navigator.push(
           c,
           MaterialPageRoute(
            builder: (_) => CinemaPlayerV68(
             url: x['url'].toString(),
             title: x['title'].toString(),
             subtitleUrl: (x['subtitleUrl']??'').toString(),
            ),
           ),
          ),
          child: Column(
           children: [
            Expanded(
             child: Image.network(
              x['poster'].toString(),
              fit: BoxFit.cover,
              width: double.infinity,
              errorBuilder: (_, __, ___) => _fallback(),
             ),
            ),
            Padding(
             padding: const EdgeInsets.all(7),
             child: Column(
              children: [
               Text(x['title'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
               Text(x['year'].toString(), style: const TextStyle(fontSize: 10)),
               Text(
                x['arabicSub'] == true
                 ? 'ترجمة عربية متوفرة'
                 : 'الترجمة العربية غير مؤكدة',
                style: const TextStyle(fontSize: 10),
               ),
              ],
             ),
            ),
           ],
          ),
         ),
        );
       },
      ),
    ),
   if(!busy)TextButton.icon(onPressed:()=>load(more:true),icon:const Icon(Icons.expand_more),label:const Text('تحميل المزيد'))
  ]
 ]));
}