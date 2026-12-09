// lib/config/constants.dart
const String APP_NAME = 'Active Class';
const String APP_VERSION = '1.0.0';

// Colors
const String PRIMARY_COLOR = '0xFF1976D2';
const String ACCENT_COLOR = '0xFFFFC107';
const String BACKGROUND_COLOR = '0xFFF5F5F5';
const String SURFACE_COLOR = '0xFFFFFFFF';
const String TEXT_PRIMARY = '0xFF212121';
const String TEXT_SECONDARY = '0xFF757575';
const String ERROR_COLOR = '0xFFD32F2F';
const String SUCCESS_COLOR = '0xFF388E3C';

// Font Sizes
const double FONT_SIZE_SMALL = 12.0;
const double FONT_SIZE_NORMAL = 14.0;
const double FONT_SIZE_MEDIUM = 16.0;
const double FONT_SIZE_LARGE = 18.0;
const double FONT_SIZE_XLARGE = 20.0;
const double FONT_SIZE_TITLE = 24.0;

// Padding & Margins
const double PADDING_SMALL = 12.0;
const double PADDING_NORMAL = 20.0;
const double PADDING_LARGE = 28.0;

// Spacing
const double SPACING_SMALL = 6.0;
const double SPACING_NORMAL = 12.0;
const double SPACING_MEDIUM = 16.0;
const double SPACING_LARGE = 20.0;
const double SPACING_XLARGE = 28.0;

// Border Radius
const double BORDER_RADIUS_SMALL = 8.0;
const double BORDER_RADIUS_NORMAL = 12.0;
const double BORDER_RADIUS_LARGE = 16.0;

// Database
const String DATABASE_NAME = 'active_class.db';
const int DATABASE_VERSION = 48;

// Table Names
const String TABLE_GROUPS = 'groups';
const String TABLE_STUDENTS = 'students';
const String TABLE_ATTENDANCE = 'attendance';
const String TABLE_PAYMENTS = 'payments';
const String TABLE_REPORT_LOGS  = 'report_logs';
const String TABLE_EXAMS        = 'exams';
const String TABLE_EXAM_GROUPS  = 'exam_groups';
const String TABLE_EXAM_GRADES  = 'exam_grades';
// spec 016 — امتحان إلكتروني: أسئلة الامتحان وتسليمات الطلاب (محلية فقط،
// خارج مزامنة الفريق في v1).
const String TABLE_EXAM_QUESTIONS   = 'exam_questions';
const String TABLE_EXAM_SUBMISSIONS = 'exam_submissions';
// إعدادات التطبيق (اسم المعلم، العملة، ...) كجدول key/value — عشان
// تتضمن تلقائيًا في أي نسخة احتياطية (اللي بتنسخ ملف قاعدة البيانات فقط).
const String TABLE_APP_SETTINGS = 'app_settings';
const String COL_SETTING_KEY   = 'key';
const String COL_SETTING_VALUE = 'value';

// Column Names - Exams
const String COL_EXAM_ID            = 'id';
const String COL_EXAM_NAME          = 'name';
const String COL_EXAM_DATE          = 'date';
const String COL_EXAM_MAX_GRADE     = 'max_grade';
const String COL_EXAM_PASSING_GRADE = 'passing_grade';
const String COL_EXAM_CREATED_AT    = 'created_at';
// spec 013 — الشهر اللي يُحسب له الامتحان في التقارير الشهرية (نص "YYYY-M").
// null → بديله شهر تاريخ الامتحان (توافق خلفي).
const String COL_EXAM_REPORT_MONTH  = 'report_month';
// spec 016 — أعمدة الامتحان الإلكتروني على جدول exams (null/0 للامتحان الورقي).
const String COL_EXAM_IS_ONLINE      = 'is_online';       // INTEGER 0/1
const String COL_EXAM_ONLINE_STATUS  = 'online_status';   // draft|published|stopped|removed
const String COL_EXAM_OPENS_AT       = 'opens_at';        // ISO-8601 UTC
const String COL_EXAM_CLOSES_AT      = 'closes_at';       // ISO-8601 UTC
const String COL_EXAM_DURATION_MIN   = 'duration_minutes';// INTEGER

// Column Names - Exam Questions (spec 016)
const String COL_EQ_ID            = 'id';
const String COL_EQ_EXAM_ID       = 'exam_id';
const String COL_EQ_POSITION      = 'position';
const String COL_EQ_TYPE          = 'type';          // true_false | mcq
const String COL_EQ_TEXT          = 'text';
const String COL_EQ_OPTIONS       = 'options';       // JSON list<String>
const String COL_EQ_CORRECT_INDEX = 'correct_index';
const String COL_EQ_POINTS        = 'points';
const String COL_EQ_IMAGE_URL     = 'image_url';    // spec 019 — صورة السؤال (اختياري)
const String COL_EQ_EXPLANATION   = 'explanation'; // spec 023 — شرح الإجابة (اختياري، محلي فقط، مش في toCloudMap)
const String COL_EQ_EXPLANATION_IMAGE_URL = 'explanation_image_url'; // spec 043 — محلي فقط زي EXPLANATION
const String COL_EQ_OPTION_IMAGE_URLS     = 'option_image_urls';     // spec 043 — JSON، في toCloudMap
const String COL_EQ_CREATED_AT    = 'created_at';

// Column Names - Exam Submissions (spec 016)
const String COL_ES_ID             = 'id';
const String COL_ES_EXAM_ID        = 'exam_id';
const String COL_ES_STUDENT_ID     = 'student_id';
const String COL_ES_STARTED_AT     = 'started_at';
const String COL_ES_SUBMITTED_AT   = 'submitted_at';
const String COL_ES_ANSWERS_JSON   = 'answers_json';
const String COL_ES_AUTO_SCORE     = 'auto_score';
const String COL_ES_FINAL_GRADE    = 'final_grade';
const String COL_ES_STATUS         = 'status';       // pending | approved | not_submitted
const String COL_ES_AUTO_SUBMITTED = 'auto_submitted';
const String COL_ES_PULLED_AT      = 'pulled_at';

// Column Names - Exam Groups
const String COL_EG_ID       = 'id';
const String COL_EG_EXAM_ID  = 'exam_id';
const String COL_EG_GROUP_ID = 'group_id';

// Column Names - Exam Grades
const String COL_GRADE_ID         = 'id';
const String COL_GRADE_EXAM_ID    = 'exam_id';
const String COL_GRADE_STUDENT_ID = 'student_id';
const String COL_GRADE_VALUE      = 'grade';
const String COL_GRADE_NOTES      = 'notes';
const String COL_GRADE_IS_ABSENT  = 'is_absent';
const String COL_GRADE_CREATED_AT = 'created_at';

// Column Names - Groups
const String COL_GROUP_ID = 'id';
const String COL_GROUP_NAME = 'name';
const String COL_GROUP_CODE = 'code'; // optional unique code
const String COL_GROUP_PRICE = 'price'; // optional fee per group
const String COL_GROUP_COLOR = 'color'; // avatar color (int)
const String COL_GROUP_ICON = 'icon'; // icon name
const String COL_GROUP_SCHEDULE = 'schedule'; // optional text/json schedule
const String COL_GROUP_CREATED_AT = 'created_at';
const String COL_GROUP_PRICING_TYPE = 'pricing_type'; // monthly / per_session
// رابط جروب واتساب المجموعة (اختياري، مُزامَن) — v40.
const String COL_GROUP_WHATSAPP_LINK = 'whatsapp_link';
// اسم السنتر اللي المجموعة تابعة له (اختياري، مُزامَن) — v44. تنظيم وفلترة بس.
const String COL_GROUP_CENTER = 'center';
// spec 059 — يوم نزول المديونية الخاص بالمجموعة (1..28، null = زي الإعدادات
// العامة) — v46، مُزامَن.
const String COL_GROUP_BILLING_DAY = 'billing_day';
// spec 060 — باقة الحصص: عدد حصص الباقة وتاريخ بدايتها (للمجموعات من نوع package) — v47.
const String COL_GROUP_PACKAGE_SESSIONS = 'package_sessions';
const String COL_GROUP_PACKAGE_START = 'package_start_date';

// Column Names - Students
const String COL_STUDENT_ID = 'id';
const String COL_STUDENT_NAME = 'name';
const String COL_STUDENT_CODE = 'code';
const String COL_STUDENT_GROUP_ID = 'group_id';
const String COL_STUDENT_PRICE = 'price';
const String COL_STUDENT_QR_PATH = 'qr_path';
const String COL_STUDENT_SIBLING_ID = 'sibling_id'; // قديم — راجع specs/007-three-sibling-support
const String COL_STUDENT_SIBLINGS_TOTAL = 'siblings_total';
const String COL_STUDENT_SIBLING_GROUP_ID = 'sibling_group_id';
// UUID ثابت مشترك بين كل أعضاء مجموعة الإخوة — مش زي sibling_group_id
// (رقم محلي = أصغر id، بلا معنى عبر الأجهزة). ده اللي بيتزامن فعليًا
// (راجع sync_engine.dart) عشان وضع الفريق يعرف يربط الإخوة صح عند كل
// عضو، بدل ما الربط يفضل محلي بس على الجهاز اللي عمله.
const String COL_STUDENT_SIBLING_GROUP_UUID = 'sibling_group_uuid';
// عدد أعضاء مجموعة الإخوة وقت آخر قرار واعي (ربط أولي، أو تأكيد/تعديل
// بعد خروج عضو) — spec 035. القاسم الفعلي في حساب المديونية بيستخدم
// الرقم ده، مش العدد الحي الحالي، عشان خروج عضو ميقفزش بمديونية
// الباقيين صامتًا قبل ما المدرّس ياخد قرار واعي.
const String COL_STUDENT_SIBLING_GROUP_COMMITTED_COUNT = 'sibling_group_committed_count';
// أول شهر اتحسب فيه سعر الإخوة (أول يوم في الشهر). null = على كل الشهور
// (السلوك القديم). الشهور قبله بتتحسب بسعر الطالب الفردي.
const String COL_STUDENT_SIBLINGS_FROM = 'siblings_from';
const String COL_STUDENT_CREATED_AT = 'created_at';
const String COL_STUDENT_ATTENDANCE_START = 'attendance_start';
const String COL_STUDENT_GUARDIAN_PHONE = 'guardian_phone';
// رقم الطالب نفسه (اختياري، مُزامَن) — v40: لرسائل واتساب للطالب.
const String COL_STUDENT_STUDENT_PHONE = 'student_phone';
const String COL_STUDENT_GUARDIAN_WHATSAPP = 'guardian_whatsapp'; // spec 033
const String COL_STUDENT_GROUP_SINCE = 'group_since'; // spec 060 — تاريخ الانضمام للمجموعة الحالية
const String COL_STUDENT_BIRTH_DATE = 'birth_date';
const String COL_STUDENT_EXEMPT_PERCENT = 'exempt_percent';
const String COL_STUDENT_EXEMPT_REASON  = 'exempt_reason';
const String COL_STUDENT_IS_ARCHIVED    = 'is_archived';
const String COL_STUDENT_ARCHIVED_AT    = 'archived_at';

// Exemption preset reasons
const List<String> EXEMPT_PRESET_REASONS = [
  'يتيم',
  'مكفول',
  'إعفاء مؤسسي',
  'ظروف اجتماعية',
  'أخ / أخت لطالب',
  'أخرى',
];

// Column Names - Attendance
const String COL_ATTENDANCE_ID = 'id';
const String COL_ATTENDANCE_STUDENT_ID = 'student_id';
const String COL_ATTENDANCE_DATE = 'date';
const String COL_ATTENDANCE_STATUS = 'status';
const String COL_ATTENDANCE_NOTES = 'notes';
const String COL_ATTENDANCE_CREATED_AT = 'created_at';
// spec 040 — تفاعل الطالب (إيموجي بسيط) على نفس سجل الحضور.
const String COL_ATTENDANCE_INTERACTION = 'interaction';
const String COL_ATTENDANCE_RECITATION   = 'recitation';   // spec 048 — 0..max أو NULL، و-1 = حضر وما سمّعش
const String COL_ATTENDANCE_RECITATION_MAX = 'recitation_max'; // الدرجة العظمى وقت التسجيل (NULL = 10)
const String STUDENT_INTERACTION_ACTIVE = 'نشيط';
const String STUDENT_INTERACTION_NEUTRAL = 'عادي';
const String STUDENT_INTERACTION_DISENGAGED = 'غير متفاعل';

// Column Names - Homework (تسجيل حالة الواجب بس — النص نفسه بيفضل في
// الكشكول الورقي، هنا بس بنسجّل عمل/محضرش لكل طالب في كل تاريخ)
const String TABLE_HOMEWORK = 'homework';
const String COL_HOMEWORK_ID = 'id';
const String COL_HOMEWORK_STUDENT_ID = 'student_id';
const String COL_HOMEWORK_DATE = 'date';
const String COL_HOMEWORK_STATUS = 'status';
const String COL_HOMEWORK_CREATED_AT = 'created_at';
const String HOMEWORK_DONE = 'عمل';
const String HOMEWORK_NOT_DONE = 'لم يعمل';
// حالة تالتة: الواجب اتحلّ ناقص. (spec 010 — القيم القديمة عمل/لم يعمل
// تفضل صالحة في القاعدة وتُطبَّع عند العرض.)
const String HOMEWORK_PARTIAL = 'ناقص';

// Column Names - Payments
const String COL_PAYMENT_ID = 'id';
const String COL_PAYMENT_STUDENT_ID = 'student_id';
const String COL_PAYMENT_DATE = 'date';
const String COL_PAYMENT_AMOUNT = 'amount';
const String COL_PAYMENT_NOTE = 'note';
const String COL_PAYMENT_CREATED_AT = 'created_at';
// نوع الدفعة (v41): collection = تحصيل فعلي، write_off = إسقاط مديونية. null في
// الصفوف القديمة/من أجهزة قديمة → بيتشتق من الملاحظة (Payment.kind).
const String COL_PAYMENT_KIND = 'kind';

// Column Names - Report Logs
const String COL_REPORT_ID = 'id';
const String COL_REPORT_STUDENT_ID = 'student_id';
const String COL_REPORT_MONTH_START = 'month_start';
const String COL_REPORT_SENT_AT = 'sent_at';

// Attendance Status
const String ATTENDANCE_PRESENT = 'حاضر';
const String ATTENDANCE_ABSENT = 'غائب';
// حالة تالتة: الطالب حضر بس بعد بداية الحصة. (spec 011 — تُحتسب حضورًا في
// النسبة والفوترة بالحصة، وتُعرض مميّزة. القيم القديمة حاضر/غائب تفضل صالحة.)
const String ATTENDANCE_LATE = 'متأخر';

// app_settings key — مهلة السماح (بالدقايق) بعد بداية الحصة قبل ما مسح الـQR
// يسجّل الطالب "متأخر" تلقائيًا. افتراضي 15. (spec 011)
const String SETTING_LATE_GRACE_MINUTES = 'late_grace_minutes';
// app_settings key — تفعيل/تعطيل حساب "متأخر" تلقائيًا عند مسح الـQR.
// افتراضيًا مفعّل؛ لو معطّل الـQR يسجّل "حاضر" دايمًا. (spec 011)
const String SETTING_QR_AUTO_LATE_ENABLED = 'qr_auto_late_enabled';
// spec 046 — الغياب التلقائي بعد انتهاء الحصة (كلها محلية، غير مُزامنة).
// إظهار/إخفاء أدوات الحصة في ورقة حضور اليوم: الواجب، التسميع (spec 048)،
// والتفاعل (spec 040). محلية، افتراضيًا ظاهرة.
// بوابة أولياء الأمور: الدخول بالكود فقط (بدون آخر 4 أرقام). محلي، افتراضيًا مقفول.
const String SETTING_PORTAL_CODE_ONLY = 'parent_portal_code_only';
// الدرجة العظمى لتسميع الحصة (افتراضيًا 10). محلي.
const String SETTING_RECITATION_MAX = 'recitation_max';
const String SETTING_SHOW_HOMEWORK = 'show_homework';
const String SETTING_SHOW_RECITATION = 'show_recitation';
const String SETTING_SHOW_INTERACTION = 'show_interaction';
const String SETTING_ALLOW_GUEST_STUDENTS = 'allow_guest_students'; // محلي، مطفي افتراضيًا
const String SETTING_AUTO_ABSENT_ENABLED = 'auto_absent_enabled';
const String SETTING_AUTO_ABSENT_GRACE_MINUTES = 'auto_absent_grace_minutes';
const String SETTING_AUTO_ABSENT_ENABLED_AT = 'auto_absent_enabled_at';
const String SETTING_AUTO_ABSENT_PROCESSED = 'auto_absent_processed';
// app_settings key — إظهار تنبيه "متأخر في الدفع" جنب اسم الطالب في
// شاشات الحضور. افتراضيًا مفعّل. محلي، غير مُزامن. (spec 029)
const String SETTING_ATTENDANCE_OVERDUE_WARNING = 'attendance_overdue_warning';
// كارت "محتاجين متابعة" العريض في الرئيسية — محلي، افتراضي مخفي.
const String SETTING_HOME_AT_RISK_CARD = 'home_at_risk_card';

// spec 056 — واتساب تلقائي (محلية؛ النسخة المرجعية للتفعيل على السيرفر في wa_teacher_settings)
const String SETTING_WA_AUTO_ENABLED = 'wa_auto_enabled';
const String SETTING_WA_AUTO_ABSENCE = 'wa_auto_absence';
const String SETTING_WA_AUTO_LATE = 'wa_auto_late';
const String SETTING_WA_AUTO_RECEIPT = 'wa_auto_receipt';
const String SETTING_WA_AUTO_EXAM = 'wa_auto_exam'; // spec 061
const String SETTING_WA_AUTO_LATE_LAST_RUN = 'wa_auto_late_last_run';

// تطبيق واتساب اللي بتتبعت منه الرسايل اليدوية: default / ask / whatsapp / business
const String SETTING_WA_APP = 'wa_app';
// app_settings key — تفعيل دعم جهاز قارئ باركود خارجي (HID) في شاشتَي
// الحضور والدفع. افتراضيًا معطّل — المدرّس يفعّله من الإعدادات. محلي
// لكل جهاز، غير مُزامن. (spec 027)
const String SETTING_HARDWARE_SCANNER_ENABLED = 'hardware_scanner_enabled';

// app_settings keys — نظام تحصيل الاشتراك الشهري (spec 012).
// billing_arrears: false=مقدّم (الافتراضي، الشهر مستحق من أول يومه)،
//   true=مؤخّر (الشهر الجاري ما يتحسبش لحد ما يخلص).
// prorate_first_month: false=شهر كامل دايمًا (الافتراضي)،
//   true=شهر انضمام الطالب يُحسب نسبيًا بأيامه المشمولة.
const String SETTING_BILLING_ARREARS = 'billing_arrears';
// spec 045 — يوم نزول المديونية (1..28)، الافتراضي 1 = من أول الشهر.
const String SETTING_BILLING_DAY = 'billing_day';
const String SETTING_PRORATE_FIRST_MONTH = 'prorate_first_month';

// Route Names
const String ROUTE_SPLASH = '/splash';
const String ROUTE_HOME = '/';
const String ROUTE_GROUPS = '/groups';
const String ROUTE_STUDENTS = '/students';
const String ROUTE_ATTENDANCE = '/attendance';
const String ROUTE_RECITATION = '/recitation';
const String ROUTE_HELP = '/help';
const String ROUTE_HELP_TOPIC = '/help/topic';
const String ROUTE_PAYMENTS = '/payments';
const String ROUTE_QR_SCANNER_ATTENDANCE = '/qr_scanner_attendance';
const String ROUTE_QR_SCANNER_PAYMENT = '/qr_scanner_payment';
const String ROUTE_REPORTS = '/reports';
const String ROUTE_SETTINGS = '/settings';
const String ROUTE_NOTIFICATION_SETTINGS = '/notification_settings';
const String ROUTE_STUDENT_DETAILS = '/student_details';
const String ROUTE_GROUP_DETAILS = '/group_details';
const String ROUTE_ADD_STUDENT = '/add_student';
const String ROUTE_ARCHIVED_STUDENTS = '/archived_students';
const String ROUTE_QR_GALLERY = '/qr_gallery';
const String ROUTE_PAYMENTS_REPORT = '/payments_report';
const String ROUTE_ACTIVATION   = '/activation';
const String ROUTE_PLANS        = '/plans';
const String ROUTE_EXAMS               = '/exams';
const String ROUTE_EXAM_GRADES         = '/exam_grades';
const String ROUTE_LEADERBOARD         = '/leaderboard';
const String ROUTE_STUDENT_EXAM_HISTORY = '/student_exam_history';
const String ROUTE_SCHEDULE            = '/schedule';
const String ROUTE_BOOKINGS            = '/bookings';
const String ROUTE_PARENT_PORTAL       = '/parent_portal';
const String ROUTE_PARENT_PORTAL_STUDENTS = '/parent_portal/students';
const String ROUTE_BOOKING_SETTINGS    = '/booking_settings';
const String ROUTE_LOGIN               = '/login';
const String ROUTE_REGISTER            = '/register';
const String ROUTE_ACCOUNT             = '/account';
const String ROUTE_TEAM_MODE           = '/team_mode';
const String ROUTE_TEAM_JOIN           = '/team_join';
const String ROUTE_TEAM_MEMBERS        = '/team_members';
// spec 021 — طلاب محتاجين متابعة (إنذار مبكّر). مسجّلة كـ GetPage (مش
// Get.to مباشر) عشان NotificationService يقدر يفتحها بالاسم عند الضغط
// على الإشعار الأسبوعي من غير مرجع لـwidget builder.
const String ROUTE_AT_RISK_STUDENTS    = '/at_risk_students';
const String ROUTE_QUESTION_BANK       = '/question_bank';
const String ROUTE_BOOKLETS            = '/booklets';
const String ROUTE_SIBLINGS            = '/siblings';
const String ROUTE_BOOKLET_DETAILS     = '/booklet_details';

// Standalone login system (self-hosted Supabase) — app_settings keys
const String SETTING_HAS_LOGGED_IN_BEFORE = 'auth_has_logged_in_before';

// spec 037 — نسخ احتياطي سحابي (Google Drive شخصي لكل مدرّس)
const String SETTING_CLOUD_BACKUP_LINKED_EMAIL = 'cloud_backup_linked_email';
const String SETTING_CLOUD_BACKUP_LAST_ATTEMPT_AT = 'cloud_backup_last_attempt_at';
const String SETTING_CLOUD_BACKUP_PENDING_RETRIES = 'cloud_backup_pending_retries';

// spec 038 — إسقاط المديونية المتراكمة: ملاحظة ثابتة تُميّز صف الدفعة
// كإسقاط دفتري (مش تحصيل فعلي) — التطابق النصي التام هو المصدر الوحيد
// للتمييز، بدون عمود جديد في جدول payments (راجع research.md #1).
const String kDebtWriteOffNote = 'إسقاط مديونية';
// spec 060 — إسقاط الفرق لما المدرّس يعتمد سعر مخفّض لطالب دخل في نص باقة حصص.
const String kPackageProrateNote = 'تخفيض باقة';

// "وضع الفريق" — أعمدة المزامنة المضافة على groups/students/attendance/payments،
// وجدول الطابور المحلي (sync_outbox) اللي بيتفرّغ لسيرفر Supabase.
const String COL_SYNC_UPDATED_AT = 'updated_at';
const String COL_SYNC_REMOTE_ID = 'remote_id';

const String TABLE_SYNC_OUTBOX = 'sync_outbox';
const String COL_OUTBOX_ID = 'id';
const String COL_OUTBOX_TABLE = 'table_name';
const String COL_OUTBOX_ROW_ID = 'row_id';
const String COL_OUTBOX_OP = 'op'; // insert | update | delete
const String COL_OUTBOX_PAYLOAD = 'payload'; // JSON، null لو delete
const String COL_OUTBOX_CREATED_AT = 'created_at';
const String COL_OUTBOX_SYNCED = 'synced'; // 0/1

// app_settings key — حالة وضع الفريق (مفعّل/لأ) محفوظة محليًا عشان
// نعرف نستعيدها بصمت عند فتح التطبيق من غير ما نجبر أي حد يمر بيها.
const String SETTING_TEAM_MODE_ENABLED = 'team_mode_enabled';
const String SETTING_TEAM_ID = 'team_mode_team_id';
// دور الجهاز آخر مرة كان فيها وضع الفريق مفعّل (مالك/مساعد) — محفوظ
// عشان disable() يقدر يعرف يمسح بيانات المساعد المتزامنة محليًا حتى
// لو اتنادى قبل ما isOwner/teamId يتملّوا في الذاكرة للجلسة الحالية.
const String SETTING_TEAM_IS_OWNER = 'team_mode_is_owner';

// spec 044 — حالة إضافة البوابة عند المدرس، كما وصلت جهاز المساعد (استعادة
// أوفلاين). الكتابة منها بتتم من TeamModeService فقط.
const String SETTING_TEAM_PORTAL_SLUG = 'team_portal_slug';
const String SETTING_TEAM_PORTAL_ENABLED = 'team_portal_enabled';
const String SETTING_TEAM_PORTAL_EXPIRES_AT = 'team_portal_expires_at';
const String SETTING_TEAM_CAN_MANAGE_ONLINE_EXAMS =
    'team_can_manage_online_exams';

// app_settings key — تفعيل/تعطيل إرسال تقرير واتساب تلقائي لأولياء
// الأمور بعد اكتمال تسجيل حضور المجموعة (افتراضيًا معطّل).
const String SETTING_REPORT_ON_COMPLETION_ENABLED =
    'attendance_report_on_completion_enabled';

// app_settings key — spec 018: آخر قالب شهادة تقدير اختاره المدرس
// ('classic' | 'modern' | 'simple'). بيتذكّره التطبيق بين المرات.
const String SETTING_CERT_TEMPLATE = 'cert_template';

// المدة الافتراضية للحصة (بالدقايق) لما جدول المجموعة يحدد ميعاد
// البداية بس من غير مدة صريحة — بتُستخدم لحساب وقت نهاية الحصة
// وبالتالي العداد التنازلي.
const int DEFAULT_SESSION_MINUTES = 60;

// ─────────────────────────────────────────────────────────────────
//  spec 021 — طلاب محتاجين متابعة (إنذار مبكّر). الرصد نفسه قراءة/
//  تجميع فوق جداول موجودة (حضور/واجب/درجات/مدفوعات) — الجدول ده
//  الوحيد الجديد، لواقعة "تمّت المتابعة" بس. متزامَن عبر الفريق
//  بنفس آلية outbox الموجودة (زي TABLE_HOMEWORK/TABLE_PAYMENTS).
// ─────────────────────────────────────────────────────────────────
const String TABLE_STUDENT_FOLLOW_UPS = 'student_follow_ups';

// مصاريف المعلم (v42) — محلية على الجهاز فقط (غير مُزامَنة).
const String TABLE_EXPENSES = 'expenses';
const String COL_EXP_ID = 'id';
const String COL_EXP_DATE = 'date';
const String COL_EXP_AMOUNT = 'amount';
const String COL_EXP_CATEGORY = 'category';
const String COL_EXP_NOTE = 'note';
const String ROUTE_EXPENSES = '/expenses';
const String ROUTE_INCOME = '/income';
const String ROUTE_DEBTS = '/debts';
const String ROUTE_BULK_SEND = '/bulk_send';

// رسائل واتساب المحفوظة (v40) — محلية للمعلم فقط (غير مُزامَنة).
const String TABLE_MESSAGE_TEMPLATES = 'message_templates';
const String COL_MT_ID = 'id';
const String COL_MT_TITLE = 'title';
const String COL_MT_BODY = 'body';
const String COL_MT_CATEGORY = 'category';
const String COL_MT_LEVELS = 'levels'; // JSON array
const String COL_MT_SORT = 'sort_order';

// إعداد: السماح بإرسال رسائل واتساب للطالب نفسه (مش ولي الأمر بس). محلي،
// مطفي افتراضيًا.
const String SETTING_STUDENT_WHATSAPP_ENABLED = 'student_whatsapp_enabled';
const String COL_SFU_ID              = 'id';
const String COL_SFU_STUDENT_ID      = 'student_id';
const String COL_SFU_REASON_TYPES    = 'reason_types';    // JSON list<String>
const String COL_SFU_ACKNOWLEDGED_AT = 'acknowledged_at'; // ISO-8601
const String COL_SFU_NOTE            = 'note';             // اختياري

// ─────────────────────────────────────────────────────────────────
//  spec 025 — بنك الأسئلة: أسئلة قابلة لإعادة الاستخدام، مستقلة عن أي
//  امتحان. متزامن عبر الفريق (القناة الممتدة). نفس محتوى exam_questions
//  + subject + tags.
// ─────────────────────────────────────────────────────────────────
const String TABLE_BANK_QUESTIONS = 'bank_questions';
const String COL_BQ_ID            = 'id';
const String COL_BQ_TYPE          = 'type';           // true_false | mcq
const String COL_BQ_TEXT          = 'text';
const String COL_BQ_OPTIONS       = 'options';        // JSON list<String>
const String COL_BQ_CORRECT_INDEX = 'correct_index';
const String COL_BQ_POINTS        = 'points';
const String COL_BQ_IMAGE_URL     = 'image_url';
const String COL_BQ_EXPLANATION   = 'explanation';
const String COL_BQ_EXPLANATION_IMAGE_URL = 'explanation_image_url'; // spec 043
const String COL_BQ_OPTION_IMAGE_URLS     = 'option_image_urls';     // spec 043
const String COL_BQ_SUBJECT       = 'subject';        // مادة/موضوع (حر)
const String COL_BQ_TAGS          = 'tags';           // JSON list<String>
const String COL_BQ_CREATED_AT    = 'created_at';

// app_settings keys — تفعيل/عتبة كل إشارة رصد + مدة التهدئة. غياب أي
// مفتاح منهم = القيمة الافتراضية المكتوبة جنبه (يشتغل من غير أي ضبط).
const String SETTING_ATRISK_ABSENCE_ENABLED    = 'atrisk_absence_enabled';    // true
const String SETTING_ATRISK_ABSENCE_THRESHOLD  = 'atrisk_absence_threshold';  // 2 (K حصص متتالية)
const String SETTING_ATRISK_HOMEWORK_ENABLED   = 'atrisk_homework_enabled';   // true
const String SETTING_ATRISK_HOMEWORK_M         = 'atrisk_homework_m';         // 3
const String SETTING_ATRISK_HOMEWORK_W         = 'atrisk_homework_w';         // 5
const String SETTING_ATRISK_GRADE_ENABLED      = 'atrisk_grade_enabled';      // true
const String SETTING_ATRISK_GRADE_DROP_POINTS  = 'atrisk_grade_drop_points';  // 15 (نقطة مئوية)
// ملحوظة: إشارة "تأخّر الدفع" تعيد استخدام SETTING_LATE_GRACE_MINUTES؟ لأ —
// تستخدم SettingsController.paymentGraceDays الموجود بالفعل (مفتاحه
// المنفصل مُعرَّف في مكانه)، مش مفتاح atrisk_payment_threshold جديد —
// عشان "متأخّر" يفضل له تعريف واحد في التطبيق كله (راجع data-model.md).
const String SETTING_ATRISK_PAYMENT_ENABLED    = 'atrisk_payment_enabled';    // true
const String SETTING_ATRISK_COOLDOWN_DAYS      = 'atrisk_cooldown_days';      // 7
const String SETTING_ATRISK_NOTIF_ENABLED = 'atrisk_weekly_notif_enabled';    // true
const String SETTING_ATRISK_NOTIF_DAY     = 'atrisk_weekly_notif_day';        // 'الأحد'
const String SETTING_ATRISK_NOTIF_HOUR    = 'atrisk_weekly_notif_hour';       // 9
const String SETTING_ATRISK_NOTIF_MINUTE  = 'atrisk_weekly_notif_minute';     // 0

// ─────────────────────────────────────────────────────────────────
//  spec 032 — إلغاء حصة اليوم وتعويضها. جدول جديد واحد، متزامن عبر
//  الفريق (القناة الأساسية). مفتاح منطقي (group_id, date). النوع:
//  cancelled = مفيش حصة، makeup/extra = فيه حصة زيادة. الفوترة من
//  صفوف الحضور زي ما هي — صفر تغيير في PricingHelper.
// ─────────────────────────────────────────────────────────────────
// spec 047 — سجل أرشفة/استعادة الطالب (جدول متزامن، للقراءة فقط).
const String TABLE_STUDENT_ARCHIVE_EVENTS = 'student_archive_events';
const String COL_SAE_ID         = 'id';
const String COL_SAE_STUDENT_ID = 'student_id';
const String COL_SAE_TYPE       = 'type';       // archived | restored
const String COL_SAE_EVENT_AT   = 'event_at';   // ISO-8601

const String TABLE_SESSION_OVERRIDES  = 'session_overrides';
const String COL_SO_ID                = 'id';
const String COL_SO_GROUP_ID          = 'group_id';
const String COL_SO_DATE              = 'date';             // 'YYYY-MM-DD'
const String COL_SO_TYPE              = 'type';             // cancelled | makeup | extra
const String COL_SO_COMPENSATES_DATE  = 'compensates_date'; // 'YYYY-MM-DD' — للـmakeup
const String COL_SO_NOTE              = 'note';             // اختياري
const String COL_SO_SESSION_TIME      = 'session_time';     // 'HH:mm' اختياري (v31)
const String COL_SO_CREATED_AT        = 'created_at';       // ISO-8601

// spec 041 — الملازم/الكتب (4 جداول متزامنة، القناة الممتدة)
const String TABLE_BOOKLETS           = 'booklets';
const String COL_BK_ID                = 'id';
const String COL_BK_NAME              = 'name';
const String COL_BK_PRICE             = 'price';
const String COL_BK_CREATED_AT        = 'created_at';

const String TABLE_BOOKLET_GROUPS     = 'booklet_groups';
const String COL_BG_ID                = 'id';
const String COL_BG_BOOKLET_ID        = 'booklet_id';
const String COL_BG_GROUP_ID          = 'group_id';

const String TABLE_BOOKLET_RECORDS    = 'booklet_records';
const String COL_BR_ID                = 'id';
const String COL_BR_BOOKLET_ID        = 'booklet_id';
const String COL_BR_STUDENT_ID        = 'student_id';
const String COL_BR_DELIVERED         = 'delivered';
const String COL_BR_DELIVERED_AT      = 'delivered_at';
const String COL_BR_EXCLUDED          = 'excluded';

const String TABLE_BOOKLET_PAYMENTS   = 'booklet_payments';
const String COL_BP_ID                = 'id';
const String COL_BP_BOOKLET_ID        = 'booklet_id';
const String COL_BP_STUDENT_ID        = 'student_id';
const String COL_BP_AMOUNT            = 'amount';
const String COL_BP_DATE              = 'date';
