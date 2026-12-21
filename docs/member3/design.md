# كيف يصل البلاغ إلى الموظف؟

## Q113 | Gemini

يستخدم رصد نموذجًا مستضافًا عبر [محوّل Gemini](../../backend/ai/gemini_service.py). يختار الخادم النموذج وتعليمات التصنيف، ويحتفظ بمفتاح الخدمة. النسخة الافتراضية v1، وv2 مرشّحة للتقييم المنفصل. توجّه [التعليمات](../../backend/ai/prompts.py) النموذج للتمييز بين سطح المركبات وممر المشاة والامتناع عند غموض الصورة. لا تكفي رؤية كلب لإثبات ملكيته أو خطورته.

1. يتحقق [مسار التحليل](../../backend/ai/routes.py) من جلسة مواطن نشط وصورة JPEG أو PNG أو WebP بحد أقصى 5 MiB. ينظّف الصورة ويعيد ترميزها. قد تبقى تفاصيل مرئية حساسة، لذا نستخدم صورًا مصرحًا بها فقط.
2. يحجز الخادم حصة قبل إرسال الصورة. [حدود التطبيق](../../backend/ai/firestore_quota.py) هي 3 طلبات في دقيقة و20 خلال 24 ساعة وفاصل 30 ثانية للحساب. هذه إعدادات التطبيق. تُراجع تكلفة المزوّد وحصته بشكل مستقل.
3. يجري المحوّل محاولة واحدة بمهلة HTTP مقدارها 20 ثانية. يتحقق [المخطط](../../backend/ai/schemas.py) من نوع الفئة والشدة والثقة ضمن 0–1. عند عطل المزوّد لا يوجد تنبؤ صالح.
4. تُعاد نتيجة محدودة ومرجع مدته 600 ثانية مرتبط بالحساب وبصمة الصورة الأصلية. يلزم عند التكامل التحقق من المرجع واستهلاكه مرة واحدة مع حفظ البلاغ. لا يعتمد الخادم على تنبؤ يرسله العميل كنص حر.

## Q114 | الأولوية

| المدخلات | القرار حسب [السياسة](../../backend/ai/priority_rules.py) |
|---|---|
| صورة مجهولة الفئة أو ثقة أقل من 0.70 | اختيار يدوي، دون اقتراح أولوية |
| فئة معلومة وثقة 0.70 فأعلى وشدة مجهولة | عرض الفئة دون اقتراح أولوية |
| فئة معلومة وثقة 0.70 فأعلى وشدة معلومة | اقتراح نفس مستوى الشدة مع بقاء القرار للموظف |

في تعليمات v2 يعني الضرر الموضعي مع اتساع المرور مستوى منخفضًا، والعائق الجزئي متوسطًا، والعائق شبه الكامل أو الخطر المرئي الواضح مرتفعًا. مثالًا، ثقة 0.96 مع شدة منخفضة تنتج اقتراحًا منخفضًا. لا تعني الثقة احتمال الخطر. قيمة medium الابتدائية في [إنشاء البلاغ](../../backend/reports/routes.py) قيمة افتراضية منفصلة عن اقتراح النموذج.

## Q115 | المسافة

تستخدم [دالة القرب](../../backend/reports/proximity.py) المسافة العظمى الدائرية بين نقطتين على كرة نصف قطرها R = 6,371,008.8 م. بعد تحويل خط العرض φ والطول λ إلى راديان نحسب

```text
a = sin²(Δφ/2) + cos(φ₁) cos(φ₂) sin²(Δλ/2)
d = 2 R asin(√clamp(a, 0, 1))
```

تُقارن المسافة بالمتر قبل التقريب. عند نطاق 500 م تتأهل 500.00 وتُستبعد 500.01 حتى لو تطابق النص المعروض. هامش الحساب العددي 10⁻⁸ متر. إذا كانت المسافة 497 م ودقتا النقطتين 2 و3 م يتجاوز مجموعها 500، فتُعلَّم المطابقة بأنها غير مؤكدة. لا تزيد الدقة نصف القطر.

يعالج الحساب البلاغات المقبولة وأماكن المستلم المفعّلة فقط. يستعمل زوج الإحداثيات الرسمي الصالح وإلا يعود إلى الزوج الأصلي. عند التداخل يفوز الأقرب ثم معرّف المكان عند التعادل. تعيد الدالة مطابقة واحدة لكل بلاغ في الاستدعاء. منع إعادة الإرسال بعد إعادة التشغيل يتطلب سجلًا دائمًا للمستلم والبلاغ ونوع الإشعار. هذه مسافة مباشرة وليست مسار قيادة.

## Q116 | بنية التحليل

الأسهم المتصلة تمثّل وحدات مطبّقة في الفرع. الأسهم المتقطعة تتطلب الربط المشترك. وجود وحدة برمجية لا يثبت نشرها.

```mermaid
flowchart TD
    App["Flutter · camera and category"] -.-> API["POST /ai/predict"]
    API --> Auth["Firebase · active citizen"]
    Auth --> Clean["Validate and sanitize image"]
    Clean --> Budget["Reserve quota"]
    Budget --> Adapter["Server adapter"]
    Adapter --> Model["Gemini"]
    Model --> Schema["Validate response"]
    Schema --> Rules["Priority rules"]
    Rules --> Ref["Issue reference"]
    Ref -.-> App
    App --> Submit["POST /reports/"]
    Ref -.-> Submit
    Submit --> Media["Cloudinary"]
    Submit --> Data["Firestore · reports"]
    Data --> Staff["Employee review"]
```

## Q117 | التسلسل المستهدف عند التكامل

في نسخة cc34cc1 يسجّل [الخادم الرئيسي](../../backend/main.py) مسار البلاغات والخريطة. مسار التحليل ليس مسجّلًا فيه. [تأكيد التصنيف](../../lib/features/complaints/screens/category_confirmation_screen.dart) يدوي وحفظ البلاغ لا يستهلك مرجع التنبؤ بعد. يصف المخطط التالي ما يجب التحقق منه بعد الربط.

```mermaid
sequenceDiagram
    actor C as Citizen
    participant F as Flutter
    participant B as FastAPI
    participant G as Gemini
    participant S as Storage
    C->>F: Capture photo and refresh fixed GPS
    F->>B: Token and original image
    B->>B: Authorize, validate image and reserve quota
    alt Allowed request
        B->>G: Sanitized photo and prompt
        alt Valid prediction
            G-->>B: Category, confidence and severity
            B->>S: Store expiring reference
            B-->>F: Suggestion or manual flag and reference
        else Timeout or invalid output
            B-->>F: Safe error and manual choice
        end
    else Quota reached
        B-->>F: 429 and manual choice
    end
    C->>F: Confirm or change category
    F->>B: Token, photo, GPS, selection and optional reference
    B->>B: Check ownership, image and location
    alt Valid submission
        B->>S: Upload authorized photo
        B->>S: Create report and consume reference if present
        S-->>B: Committed report ID
        B-->>F: Pending and awaiting review
        F-->>C: Show tracking entry
    else Invalid reference or failed upload
        B-->>F: No success confirmation
        F-->>C: Explain recovery options
    end
```

يجمع Storage خدمتين للاختصار. رفع Cloudinary خطوة مستقلة عن معاملة Firestore. عند فشل الحفظ بعد الرفع يجب التحقق من نتيجة الكتابة قبل تنظيف أي ملف يتيم أو تكرار الطلب.
