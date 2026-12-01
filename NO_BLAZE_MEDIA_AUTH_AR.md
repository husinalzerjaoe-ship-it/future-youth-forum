# V66 — إصلاح رفع الصور والفيديو والريلز وصورة الحساب

## نتيجة مراجعة النسخ

- V27: قواعد Firestore أقدم، مع قواعد Storage محدودة.
- V52: أضاف نظام مقاطع الملتقى والقصص.
- V63 وV64: توسعت قواعد Firestore لتشمل المجتمع والغرف والوسائط.
- V66: يحتفظ بتغطية V63/V64 ويضيف مسار نشر مخصصاً للقواعد.

## السبب المهم الذي ظهر في الكود

التطبيق لا يرفع الصور والفيديو إلى Firebase Storage. الملف `lib/media_upload_service.dart` يرفعها إلى Supabase Storage داخل bucket اسمه `forum-media`، باستخدام Firebase ID token للتحقق من هوية المستخدم.

لذلك:
- نشر `firestore.rules` وحده لا يفتح صلاحية رفع الملفات.
- ملف `storage.rules` الخاص بـ Firebase لا يتحكم بملفات bucket الموجود في Supabase.
- يجب تطبيق SQL الموجود في `supabase_public_chat_storage.sql` داخل مشروع Supabase نفسه.
- يجب أن يكون Firebase مفعّلاً ضمن Supabase Authentication → Third-Party Auth للمشروع `futureyouth-69f8a`.

## مسارات الوسائط التي تغطيها سياسة V66

- صورة الملف الشخصي: `profiles/{uid}/...`
- صور وفيديو المنشورات: `posts/{uid}/...`
- الريلز/مقاطع الملتقى: `stories/{uid}/...`
- الدردشة العامة: `public-chat/{uid}/...`
- الدردشة الخاصة: `private-chat/{uid}/...`
- الدردشة الإقليمية: `regional-chat/{roomId}/{uid}/...`
- الرسائل الصوتية: `voice-messages/{uid}/...`
- غرف المشاهدة: `watch-rooms/{uid}/...`
- الملفات المشتركة: `shared-files/{uid}/...`
- خلفيات الدردشة: `chat-backgrounds/{uid}/...`
- خلفيات الأنمي: `anime-wallpapers/{uid}/...`
- الموسيقى: `music/{uid}/...`

تتحقق السياسة من Firebase issuer وaudience وUID، وتسمح بالكتابة داخل مجلد صاحب الحساب فقط. القراءة العامة مقتصرة على bucket الوسائط العام حتى تعمل روابط الصور والفيديو المنشورة.

## خطوات التفعيل المطلوبة مرة واحدة في Supabase

1. افتح مشروع Supabase المستخدم من التطبيق.
2. افتح SQL Editor.
3. الصق وشغّل الملف `supabase_public_chat_storage.sql` كاملاً.
4. افتح Authentication → Third-Party Auth وتأكد من تفعيل Firebase للمشروع `futureyouth-69f8a`.
5. سجّل الخروج والدخول في التطبيق، ثم اختبر رفع صورة ملف شخصي، صورة منشور، فيديو منشور، وريلز.

## حدود الحجم

الكود يسمح عادةً برفع ملفات حتى 50MB، بينما مسار TUS لغرف المشاهدة يطلب حتى 4GB. حد المشروع وخطة Supabase الفعلية يتقدمان على حد bucket؛ الخطة المجانية قد تفرض سقفاً أقل، لذلك لا يعني وجود 4GB في SQL أن الخطة المجانية تقبل فيديو بهذا الحجم.

## ما تم نشره وما لم يتم

- تم نشر قواعد Firestore عبر GitHub Actions بعد نجاح اختبارات المحاكي.
- نشر Firestore لا ينفّذ SQL في Supabase تلقائياً.
- لا أستطيع تأكيد تفعيل سياسة Supabase الحية من GitHub وحده؛ يجب تشغيل SQL أعلاه في لوحة Supabase.
