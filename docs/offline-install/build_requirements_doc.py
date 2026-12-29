#!/usr/bin/env python3
"""Builds CyberLMS-Offline-Requirements-AR.docx (Arabic, RTL) from the facts of deploy/Install-CyberLMS.ps1.
Usage: python3 docs/offline-install/build_requirements_doc.py [--font "Noto Sans Arabic"] [--out path.docx]
Keep it in step with deploy/install.settings.sample.psd1 and docs/OFFLINE_INSTALL.md."""
import argparse, datetime
from docx import Document
from docx.shared import Pt, RGBColor, Cm
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.oxml.ns import qn
from docx.oxml import OxmlElement

ap = argparse.ArgumentParser()
ap.add_argument('--font', default='Arial')
ap.add_argument('--out', default='docs/offline-install/CyberLMS-Offline-Requirements-AR.docx')
args = ap.parse_args()
FONT = args.font
NAVY = RGBColor(0x1F, 0x3A, 0x5F)

doc = Document()
sec = doc.sections[0]
sec.page_width, sec.page_height = Cm(21), Cm(29.7)
for m in ('left_margin', 'right_margin'): setattr(sec, m, Cm(2))
sec.top_margin = sec.bottom_margin = Cm(1.8)
sec._sectPr.append(OxmlElement('w:bidi'))


def font_run(run, size=10.5, bold=False, color=None, mono=False):
    run.font.size = Pt(size); run.font.bold = bold
    if mono: run.text = '\u200e' + run.text + '\u200e'   # LRM: keep paths like prereqs\ and .pfx in left-to-right order
    f = 'Consolas' if mono else FONT
    run.font.name = f
    rpr = run._element.get_or_add_rPr()
    rf = rpr.find(qn('w:rFonts'))
    if rf is None: rf = OxmlElement('w:rFonts'); rpr.insert(0, rf)
    for a in ('w:ascii', 'w:hAnsi', 'w:cs', 'w:eastAsia'): rf.set(qn(a), f)
    for tag in ('w:szCs',):
        e = OxmlElement(tag); e.set(qn('w:val'), str(int(size * 2))); rpr.append(e)
    if bold: rpr.append(OxmlElement('w:bCs'))
    if not mono: rpr.append(OxmlElement('w:rtl'))
    if color: run.font.color.rgb = color


def rtl(p, align=WD_ALIGN_PARAGRAPH.RIGHT):
    ppr = p._p.get_or_add_pPr(); b = OxmlElement('w:bidi'); ppr.insert(0, b)
    p.alignment = align
    p.paragraph_format.space_after = Pt(4)
    return p


def para(text, size=10.5, bold=False, color=None):
    """text may contain `code` spans (rendered LTR in Consolas)"""
    p = rtl(doc.add_paragraph())
    parts = text.split('`')
    for i, t in enumerate(parts):
        if t: font_run(p.add_run(t), size, bold, color, mono=(i % 2 == 1))
    return p


def heading(text, level=1):
    size = {0: 20, 1: 15, 2: 12.5}[level]
    p = rtl(doc.add_paragraph())
    p.paragraph_format.space_before = Pt(14 if level == 1 else 8); p.paragraph_format.keep_with_next = True
    font_run(p.add_run(text), size, True, NAVY)
    if level == 1:
        pbdr = OxmlElement('w:pBdr'); bt = OxmlElement('w:bottom')
        for k, v in (('w:val', 'single'), ('w:sz', '6'), ('w:space', '1'), ('w:color', '1F3A5F')): bt.set(qn(k), v)
        pbdr.append(bt); p._p.get_or_add_pPr().append(pbdr)
    return p


def bullets(items):
    for it in items:
        p = para('•  ' + it)
        p.paragraph_format.right_indent = Cm(0.5)


def shade(cell, hexcolor):
    tcpr = cell._tc.get_or_add_tcPr(); s = OxmlElement('w:shd')
    s.set(qn('w:val'), 'clear'); s.set(qn('w:color'), 'auto'); s.set(qn('w:fill'), hexcolor); tcpr.append(s)


def table(headers, rows, widths=None):
    t = doc.add_table(rows=1, cols=len(headers)); t.style = 'Table Grid'; t.alignment = WD_TABLE_ALIGNMENT.CENTER
    t._tbl.tblPr.append(OxmlElement('w:bidiVisual'))
    for i, h in enumerate(headers):
        c = t.rows[0].cells[i]; c.text = ''; shade(c, 'DCE6F1')
        p = rtl(c.paragraphs[0]); parts = h.split('`')
        for j, x in enumerate(parts):
            if x: font_run(p.add_run(x), 9.5, True, mono=(j % 2 == 1))
    for r in rows:
        cells = t.add_row().cells
        for i, v in enumerate(r):
            cells[i].text = ''; p = rtl(cells[i].paragraphs[0]); parts = str(v).split('`')
            for j, x in enumerate(parts):
                if x: font_run(p.add_run(x), 9, False, mono=(j % 2 == 1))
    # repeat header row on each page
    trpr = t.rows[0]._tr.get_or_add_trPr(); th = OxmlElement('w:tblHeader'); th.set(qn('w:val'), 'true'); trpr.append(th)
    if widths:
        for row in t.rows:
            for i, w in enumerate(widths): row.cells[i].width = Cm(w)
    doc.add_paragraph()
    return t


# ---------------------------------------------------------------- cover
p = rtl(doc.add_paragraph(), WD_ALIGN_PARAGRAPH.CENTER); p.paragraph_format.space_before = Pt(60)
font_run(p.add_run('منصة التوعية بالأمن السيبراني (CyberLMS)'), 22, True, NAVY)
p = rtl(doc.add_paragraph(), WD_ALIGN_PARAGRAPH.CENTER)
font_run(p.add_run('متطلبات التنزيل على خادم Windows في بيئة محلية معزولة عن الإنترنت'), 16, True)
p = rtl(doc.add_paragraph(), WD_ALIGN_PARAGRAPH.CENTER)
font_run(p.add_run('مطابقة لحزمة التثبيت الموحدة (Install-CyberLMS)'), 13)
p = rtl(doc.add_paragraph(), WD_ALIGN_PARAGRAPH.CENTER); p.paragraph_format.space_before = Pt(30)
font_run(p.add_run('موجهة إلى: فرق البنية التحتية والخوادم، الشبكات، الشهادات، Active Directory، قواعد البيانات، البريد، الأمن السيبراني، والتشغيل'), 11)
p = rtl(doc.add_paragraph(), WD_ALIGN_PARAGRAPH.CENTER)
font_run(p.add_run(f'الإصدار 1.0 — {datetime.date(2026, 12, 29).isoformat()} — مسودة للمراجعة المستقلة'), 10.5)
p = rtl(doc.add_paragraph(), WD_ALIGN_PARAGRAPH.CENTER); p.paragraph_format.space_before = Pt(40)
font_run(p.add_run('تصنيف الوثيقة: داخلي. لا تحتوي هذه الوثيقة على أي كلمة مرور أو سر، ولا يجوز إضافتها إليها.'), 10, True, RGBColor(0x9C, 0x27, 0x27))
doc.add_page_break()

# ---------------------------------------------------------------- 1
heading('1. الغرض وطريقة الاستخدام')
para('تحدد هذه الوثيقة كل ما يلزم تجهيزه قبل يوم التثبيت لكي يعمل مثبّت المنصة الموحد دون توقف. المثبّت حزمة واحدة تُنسخ إلى الخادم وتُشغَّل بأمر واحد، ولا تحتاج إلى أي اتصال بالإنترنت أثناء التثبيت أو التشغيل؛ المنصة لا تستدعي أي خدمة سحابية أو CDN.')
para('كل بند في هذه الوثيقة يقابله إعداد في ملف الإعدادات `install.settings.psd1` أو فحص آلي يجريه المثبّت في خطوته الأولى. إذا نقص شيء يتوقف المثبّت قبل أن يغيّر أي شيء على الخادم ويعرض قائمة بكل المشكلات دفعة واحدة.')
para('طريقة الاستخدام: يملأ كل فريق القسم الخاص به، ثم تُجمع القيم في جدول القيم المطلوبة (القسم 11)، ويُجهَّز الملف `install.settings.psd1` منها. كلمات المرور لا تُكتب في الوثيقة ولا في الملف؛ تُدخل يوم التثبيت مباشرة في نوافذ إدخال مخفية.', bold=False)

heading('2. ملخص الحل')
table(['البند', 'الوصف'], [
    ['الخادم', 'Windows Server 2019 أو أحدث (يُفضّل 2022/2025)، فيزيائي أو آلة افتراضية'],
    ['خادم الويب', 'IIS مع ASP.NET Core 10 Hosting Bundle (تشغيل داخل العملية InProcess)'],
    ['قاعدة البيانات', 'PostgreSQL 16 أو أحدث (17/18 مقبولة): على نفس الخادم أو على خادم قواعد بيانات قائم'],
    ['الدخول', 'Active Directory (دخول Windows تلقائي) أو حسابات محلية في المنصة أو الاثنان معًا'],
    ['الاتصال', 'HTTPS فقط على المنفذ 443 بشهادة من الجهة المصدِّرة الداخلية (Internal CA)؛ المنفذ 80 يحوّل إلى HTTPS'],
    ['النسخ الاحتياطي', 'مهمة مجدولة ليلية تعمل بحساب SYSTEM ودور قراءة فقط في قاعدة البيانات، ونسخة أولى فور التثبيت'],
    ['التثبيت', 'Install-CyberLMS.cmd (تشغيل كمسؤول) — 12 خطوة آلية، قابلة لإعادة التشغيل بأمان'],
    ['التحديث لاحقًا', 'Install-CyberLMS.cmd -Update — نسخة احتياطية أولًا ثم استبدال الملفات مع الإبقاء على الإعدادات والبيانات'],
], [4, 13])

# ---------------------------------------------------------------- 3
heading('3. فريق البنية التحتية والخوادم')
heading('3.1 مواصفات الخادم', 2)
table(['البند', 'المطلوب', 'ماذا يفعل المثبّت'], [
    ['نظام التشغيل', 'Windows Server 2019 (build 17763) أو أحدث، بآخر التحديثات الأمنية', 'يتوقف إن كان أقدم'],
    ['المعالج', '4 vCPU (موصى به)', 'تحذير إن كان معالجًا واحدًا'],
    ['الذاكرة', '8 GB، و16 GB إذا كانت قاعدة البيانات على نفس الخادم', 'تحذير إن كانت أقل من 4 GB'],
    ['التخزين', 'قرص للنظام + قرص للبيانات (D:) + موقع للنسخ الاحتياطية (E: أو مشاركة)، 40 GB حرة على قرص البيانات', 'يتوقف إن كانت المساحة أقل من 5 GB، وتحذير تحت 20 GB'],
    ['الحساب', 'حساب مسؤول محلي على الخادم لتشغيل المثبّت', 'يتوقف إن لم يُشغَّل كمسؤول'],
    ['الانضمام للنطاق', 'مطلوب إذا كان الدخول بـ Windows أو Both', 'يتوقف إن لم يكن الخادم في نطاق'],
    ['إعادة التشغيل', 'إعادة تشغيل الخادم قبل يوم التثبيت إن كانت هناك إعادة تشغيل معلّقة', 'تحذير'],
    ['ملفات IIS', 'إذا كانت صورة الخادم بلا ملفات IIS: توفير ISO الخاص بنفس إصدار Windows (المجلد `\\sources\\sxs`)', 'يستخدم IisFeatureSource'],
    ['الساعة والمنطقة الزمنية', 'مزامنة الوقت مع النطاق (مهم لـ Kerberos والشهادات)', '—'],
], [3.2, 8.3, 5.5])
heading('3.2 الملفات التي تُحضَر إلى الخادم', 2)
para('تُنزَّل الملفات التالية مرة واحدة على جهاز متصل بالإنترنت، ويُسجَّل لكل ملف بصمة SHA-256، ثم تُنقل إلى الخادم بالوسيلة المعتمدة لديكم:')
table(['الملف', 'المصدر', 'يوضع في', 'ملاحظات'], [
    ['حزمة المنصة `cyberlms-<date>-<commit>.zip`', 'فريق التطوير', '`C:\\Deploy\\`', 'تُطابق بصمتها مع البصمة المعلنة، والمثبّت يتحقق من `SHA256SUMS.txt` بنفسه'],
    ['`dotnet-hosting-10.0.x-win.exe`', 'موقع Microsoft الرسمي dotnet.microsoft.com (ASP.NET Core Runtime 10 — Hosting Bundle)', '`prereqs\\`', 'المثبّت يرفضه إن لم يكن موقّعًا من Microsoft'],
    ['`postgresql-16.x-windows-x64.exe`', 'موقع EnterpriseDB الرسمي (المرتبط من postgresql.org)', '`prereqs\\`', 'مطلوب لوضع Local، أو إذا لم تكن أدوات psql/pg_dump موجودة على الخادم. يُرفض إن لم يكن موقّعًا من EnterpriseDB'],
    ['ملف الشهادة (`.pfx`)', 'فريق الشهادات (القسم 5)', '`C:\\Deploy\\certs\\`', 'كلمة مروره تُسلَّم منفصلة وتُدخل يوم التثبيت'],
    ['ISO لنظام Windows (اختياري)', 'مكتبة البرمجيات لديكم', 'يُركَّب كقرص', 'فقط إذا لم تكن ملفات IIS متوفرة في الصورة'],
], [4.3, 5, 2.7, 5])
para('لا يلزم تثبيت .NET SDK أو Node.js أو Visual Studio أو أي أداة تطوير على الخادم.')

# ---------------------------------------------------------------- 4
heading('4. فريق الشبكات و DNS')
table(['البند', 'المطلوب'], [
    ['اسم المنصة', 'اسم كامل واحد يكتبه المستخدمون، مثل `lms.company.local` (إعداد `HostName`). يجب أن يكون اسم DNS صحيحًا (أحرف صغيرة وأرقام وشرطات ونقاط)'],
    ['سجل DNS', 'سجل A (وليس CNAME، لتسهيل Kerberos) يشير إلى عنوان IP الخاص بالخادم'],
    ['الجدار الناري — داخل', 'السماح بالمنفذ 443 (HTTPS) والمنفذ 80 (للتحويل فقط) من شبكات المستخدمين إلى الخادم'],
    ['الجدار الناري — خارج', 'لا يلزم أي اتصال خارجي للإنترنت. إذا كانت قاعدة البيانات على خادم آخر: من خادم الويب إلى خادم قاعدة البيانات على المنفذ 5432. إذا فُعّل البريد: إلى خادم SMTP على المنفذ المتفق عليه'],
    ['المنافذ على الخادم', 'يجب ألا يستخدم أي برنامج آخر المنفذين 80 و443 على الخادم (المثبّت يتوقف إن وجد برنامجًا آخر)'],
    ['PostgreSQL المحلي', 'في وضع Local تستمع قاعدة البيانات على localhost فقط؛ لا يُفتح المنفذ 5432 في الجدار الناري'],
], [4, 13])

# ---------------------------------------------------------------- 5
heading('5. فريق الشهادات (PKI)')
table(['البند', 'المطلوب'], [
    ['الجهة المصدرة', 'الجهة المصدرة الداخلية للمنشأة (Internal CA) الموثوقة لدى أجهزة المستخدمين عبر سياسة المجموعة'],
    ['الاسم', 'يجب أن يتضمن حقل SAN اسم المنصة `HostName` بالضبط (أو شهادة wildcard تغطيه)'],
    ['الاستخدام', 'Server Authentication، مفتاح RSA 2048 أو أعلى'],
    ['الصيغة', 'ملف `.pfx` يتضمن المفتاح الخاص وسلسلة الشهادات، محمي بكلمة مرور تُسلَّم بقناة منفصلة. بديل: شهادة مثبتة مسبقًا في `LocalMachine\\My` مع بصمتها (Thumbprint)'],
    ['الصلاحية', 'سنة على الأقل يُفضّل. المثبّت يتوقف إن كانت منتهية أو بلا مفتاح خاص أو لا تتضمن الاسم، وفحص ما بعد التثبيت يُنبّه إن بقي أقل من 30 يومًا'],
    ['الشهادة الذاتية', 'غير مسموحة في بيئة الإنتاج؛ مسموحة فقط مع `Profile = Evaluation` على آلة اختبار'],
    ['التجديد', 'تحديد مسؤول ومذكّر قبل انتهاء الصلاحية بشهر؛ التجديد يكون باستيراد الشهادة الجديدة وتحديث ربط الموقع في IIS'],
], [3.5, 13.5])
para('ملاحظة: يُستورد المفتاح الخاص على الخادم بوضع غير قابل للتصدير.')

# ---------------------------------------------------------------- 6
heading('6. فريق Active Directory')
para('ينطبق هذا القسم إذا كان `AuthMode = Windows` (الموصى به) أو `Both`. في `Local` لا يلزم Active Directory.')
table(['البند', 'المطلوب', 'الإعداد'], [
    ['النطاق', 'الاسم المختصر للنطاق (NetBIOS) المسموح له بالدخول، مثل CORP. يمكن ذكر أكثر من نطاق', '`AllowedDomains`'],
    ['أول مسؤول للمنصة', 'حساب نطاق واحد بصيغة DOMAIN\\user يصبح مسؤول المنصة الأول. أي مستخدم نطاق آخر يدخل كموظف فقط، ولا يصبح مسؤولًا تلقائيًا', '`FirstAdmin`'],
    ['SPN لـ Kerberos', 'تسجيل `setspn -S HTTP/<HostName> <ServerName>` (حيث ServerName اسم الخادم) (يطبع المثبّت الأمر بالقيم الصحيحة). بدونه يعمل الدخول بـ NTLM', '—'],
    ['سياسة المجموعة (GPO)', 'إضافة `https://<HostName>` إلى منطقة Local Intranet في المتصفحات لكي يتم الدخول تلقائيًا دون نافذة كلمة مرور، ونشر شهادة الجهة المصدرة الداخلية كجهة موثوقة', '—'],
    ['الاختبار من الخادم نفسه', 'يضيف المثبّت اسم المنصة إلى `BackConnectionHostNames` (الخيار الضيق الموثّق من Microsoft، وليس تعطيل فحص Loopback بالكامل)', 'تلقائي'],
], [3.5, 10.5, 3])
para('المنصة لا تخزّن كلمات مرور Active Directory ولا تطلبها؛ الدخول يتم عبر Windows Authentication في IIS.')

# ---------------------------------------------------------------- 7
heading('7. فريق قواعد البيانات')
para('يختار الفريق أحد ثلاثة أوضاع (إعداد `DatabaseMode`):')
table(['الوضع', 'متى يُختار', 'ما المطلوب من فريق قواعد البيانات'], [
    ['Local', 'خادم واحد يضم المنصة وقاعدة البيانات', 'لا شيء مسبقًا. المثبّت يثبّت PostgreSQL بصمت من `prereqs\\`، ويستمع على localhost فقط، ويطلب يوم التثبيت كلمة مرور جديدة لحساب postgres. تُحفظ لدى فريق قواعد البيانات'],
    ['Remote', 'خادم PostgreSQL مركزي قائم، ويمكن للـ DBA إدخال كلمة مرور حساب بصلاحيات superuser (أو ما يعادلها) أثناء التثبيت', 'حساب DBA (`DbAdminUser`) يدخله الـ DBA بنفسه وقت التثبيت ولا يُخزَّن. السماح بالاتصال من خادم الويب في pg_hba.conf مع scram-sha-256، ويُفضّل `DbSslMode = Require` أو `VerifyFull`'],
    ['Prepared', 'سياسة الـ DBA لا تسمح بإعطاء حساب superuser للتثبيت', 'يشغّل الـ DBA السكربتات `sql\\01` إلى `sql\\04` من الحزمة (موضحة في `docs\\POSTGRESQL.md`)، ثم يسلّم كلمة مرور `cyberlms_app` فقط. المثبّت يتحقق من الاتصال وعدد التحديثات (migrations) دون أي تعديل في القاعدة'],
], [2.3, 5.2, 9.5])
heading('7.1 الأدوار التي تُنشأ (مبدأ أقل صلاحية)', 2)
table(['الدور', 'الاستخدام', 'الصلاحيات'], [
    ['`cyberlms_owner`', 'مالك الهيكل؛ يُستخدم في التثبيت والتحديث فقط', 'يملك الجداول. ليس superuser ولا يُنشئ قواعد أو أدوار. كلمة مروره تُولَّد وتُعرض مرة واحدة في نهاية التثبيت لتسليمها للـ DBA'],
    ['`cyberlms_app`', 'هوية المنصة أثناء التشغيل', 'قراءة وكتابة البيانات فقط، لا يغيّر الهيكل، وسجل التدقيق (AuditLogs) إضافة وقراءة فقط. كلمة مروره تُولَّد وتُكتب فقط في ملف الإعدادات المحمي'],
    ['`cyberlms_backup`', 'النسخ الاحتياطي الليلي', 'قراءة فقط (`pg_read_all_data`). كلمة مروره في ملف pgpass الخاص بحساب SYSTEM فقط'],
], [3.2, 4.8, 9])
para('لا تستخدم المنصة حساب postgres أو أي superuser في التشغيل. إعداد `AutoMigrate` مطفأ في الإنتاج؛ تحديثات الهيكل تتم بواسطة المثبّت أو الـ DBA فقط.')

# ---------------------------------------------------------------- 8
heading('8. فريق البريد الإلكتروني (اختياري)')
para('مطلوب فقط إذا أردتم إرسال التنبيهات بالبريد (`SmtpEnabled = $true`). المنصة تعمل بالكامل دون بريد.')
table(['البند', 'المطلوب', 'الإعداد'], [
    ['خادم البريد', 'اسم خادم SMTP الداخلي والمنفذ (25 أو 587 أو 465)', '`SmtpHost`, `SmtpPort`'],
    ['التشفير', 'Auto أو None أو StartTls أو Ssl', '`SmtpSecurity`'],
    ['المرسل', 'عنوان المرسل واسمه الظاهر، مثل lms@company.local', '`SmtpSender`, `SmtpSenderName`'],
    ['المصادقة', 'إما السماح بالترحيل (relay) من عنوان خادم المنصة دون مصادقة، أو حساب خدمة مخصص. كلمة مروره تُدخل يوم التثبيت ولا تُسجَّل في أي سجل', '`SmtpUsername`'],
], [3, 10, 4])

# ---------------------------------------------------------------- 9
heading('9. فريق الأمن السيبراني')
bullets([
    'لا تُكتب أي كلمة مرور في ملف الإعدادات أو في هذه الوثيقة أو في سطر أوامر. كل الأسرار تُدخل في نوافذ مخفية أو تُولَّد آليًا. تحقق الاختبار من عدم ظهور أي كلمة مرور في السجلات أو المخرجات أو النسخ الاحتياطية.',
    'سلامة الحزمة: يتحقق المثبّت من بصمات `SHA256SUMS.txt`، ومن التوقيع الرقمي (Authenticode) لمثبّتات Microsoft وEnterpriseDB، ويرفض غير الموقّع.',
    'سياسة التنفيذ: يُشغَّل المثبّت بـ ExecutionPolicy Bypass للعملية فقط. إذا كانت سياسة المجموعة تفرض AllSigned، فيجب توقيع السكربتات بشهادة توقيع الكود الخاصة بالمنشأة قبل التثبيت.',
    'الصلاحيات على الملفات: مجلد التطبيق للقراءة فقط لحساب IIS. ملف الإعدادات مقيّد بـ SYSTEM والمسؤولين وقراءة لحساب التطبيق، ويُضبط ذلك قبل كتابة أي سر. مجلدا النسخ الاحتياطية والأدوات مقيّدان بـ SYSTEM والمسؤولين فقط.',
    'التطبيق يعمل بهوية ApplicationPoolIdentity منخفضة الصلاحية، وبـ HTTPS إلزامي مع HSTS ورؤوس الأمان (CSP وX-Frame-Options وnosniff وReferrer-Policy)، ويرفض أسماء المضيف غير المعرّفة.',
    'الحساب المحلي الأول (في Local/Both) يُجبر على تغيير كلمة المرور عند أول دخول. مستخدمو النطاق لا يصبحون مسؤولين تلقائيًا.',
    'مفاتيح حماية البيانات (Data Protection) محمية بـ DPAPI على مستوى الجهاز.',
    'مراجع الضوابط التنظيمية داخل المحتوى تظهر لمسؤول النظام فقط كدليل عند إضافة المحتوى، ولا تظهر للمستخدمين.',
])

# ---------------------------------------------------------------- 10
heading('10. فريق التشغيل والنسخ الاحتياطي')
bullets([
    'المهمة المجدولة `CyberLMS Nightly Backup` تُنشأ آليًا (حساب SYSTEM، وقت `BackupTime`، الاحتفاظ `BackupKeepDays` يومًا)، وتؤخذ نسخة أولى فور انتهاء التثبيت.',
    'كل نسخة تحتوي: تفريغ قاعدة البيانات (يُتحقق من قابليته للقراءة)، والملفات المرفوعة، ونسخة من الإعدادات، وملف بصمات. النسخة الفاشلة يُعاد تسميتها بـ -FAILED حتى لا تُعتبر سليمة.',
    'المطلوب من الفريق: نسخ مجلد النسخ الاحتياطية خارج الخادم دوريًا، ومراقبة نتيجة المهمة المجدولة (رمز خروج غير صفري = فشل)، واختبار استرجاع دوري على آلة اختبار وفق `docs\\BACKUP_RESTORE.md`.',
    'التحديث: نسخ الحزمة الجديدة ثم `Install-CyberLMS.cmd -Update`. يأخذ نسخة احتياطية أولًا، ويعرض صفحة صيانة، ويحافظ على الإعدادات والبيانات.',
    'السجلات: سجل التثبيت في `C:\\ProgramData\\CyberLMS\\install\\`، وسجلات المنصة في `LogPath`.',
])

# ---------------------------------------------------------------- 11
heading('11. جدول القيم المطلوبة (تُنقل إلى install.settings.psd1)')
para('القيم الافتراضية هي ما في الملف النموذجي `install.settings.sample.psd1`. يُملأ عمود «القيمة المعتمدة» قبل يوم التثبيت.')
rows = [
    ['`Profile`', 'Production (الإنتاج) أو Evaluation (آلة اختبار فقط)', 'Production', 'مالك المشروع', ''],
    ['`HostName`', 'اسم المنصة الكامل', 'lms.company.local', 'الشبكات', ''],
    ['`AuthMode`', 'Windows أو Local أو Both', 'Windows', 'AD / الأمن', ''],
    ['`AllowedDomains`', 'النطاقات المسموح لها (NetBIOS)', "@('CORP')", 'AD', ''],
    ['`FirstAdmin`', 'أول مسؤول نطاق DOMAIN\\user', 'CORP\\first.admin', 'AD / مالك المشروع', ''],
    ['`LocalAdminUser`', 'اسم المسؤول المحلي الأول (Local/Both)', 'admin', 'مالك المشروع', ''],
    ['`CertificateSource`', 'Pfx أو Thumbprint أو SelfSigned (للاختبار فقط)', 'Pfx', 'الشهادات', ''],
    ['`PfxPath` / `CertThumbprint`', 'مسار ملف الشهادة أو بصمتها', 'C:\\Deploy\\certs\\lms.company.local.pfx', 'الشهادات', ''],
    ['`AppPath`', 'مجلد التطبيق', 'C:\\inetpub\\cyberlms', 'الخوادم', ''],
    ['`StoragePath`', 'مجلد الملفات المرفوعة (خارج مجلد التطبيق)', 'D:\\AppData\\CyberLMS\\Uploads', 'الخوادم', ''],
    ['`LogPath`', 'مجلد السجلات (خارج مجلد التطبيق)', 'D:\\AppData\\CyberLMS\\Logs', 'الخوادم', ''],
    ['`BackupPath`', 'مجلد النسخ الاحتياطية', 'E:\\Backups\\CyberLMS', 'التشغيل', ''],
    ['`ToolsPath`', 'مجلد أدوات الصيانة على الخادم', 'C:\\ProgramData\\CyberLMS\\Tools', 'الخوادم', ''],
    ['`DatabaseMode`', 'Local أو Remote أو Prepared', 'Local', 'قواعد البيانات', ''],
    ['`DbHost` / `DbPort`', 'خادم قاعدة البيانات والمنفذ', 'localhost / 5432', 'قواعد البيانات', ''],
    ['`DbSslMode`', 'Disable (Local) أو Require/VerifyFull (Remote)', 'Disable', 'قواعد البيانات', ''],
    ['`DbAdminUser`', 'حساب الإدارة وقت التثبيت (Local/Remote)', 'postgres', 'قواعد البيانات', ''],
    ['`PgInstallDir` / `PgDataDir`', 'مسار تثبيت PostgreSQL وبياناته (Local)', 'C:\\Program Files\\PostgreSQL\\16 / D:\\PostgreSQL\\16\\data', 'قواعد البيانات', ''],
    ['`PgBin`', 'مسار أدوات PostgreSQL (يُترك فارغًا للاكتشاف)', 'فارغ', 'قواعد البيانات', ''],
    ['`StarterPack`', 'تثبيت المحتوى المبدئي: 12 درسًا بتقييماتها و4 قوالب سياسات (مسودات)', '$true', 'مالك المشروع', ''],
    ['`SmtpEnabled` + `Smtp*`', 'تفعيل البريد وإعداداته الستة (القسم 8)', '$false', 'البريد', ''],
    ['`ScheduleBackup` / `BackupTime` / `BackupKeepDays`', 'النسخ الليلي ووقته ومدة الاحتفاظ', '$true / 02:00 / 30', 'التشغيل', ''],
    ['`DisplayTimeZone`', 'المنطقة الزمنية لعرض الأوقات', 'Arab Standard Time', 'مالك المشروع', ''],
    ['`IisFeatureSource`', 'مسار ملفات IIS من ISO إن لزم', 'فارغ (مثال D:\\sources\\sxs)', 'الخوادم', ''],
]
rows = [[r[0], r[1], ('`' + r[2] + '`') if r[2].isascii() else r[2], r[3], r[4]] for r in rows]
table(['الإعداد', 'الوصف', 'القيمة الافتراضية', 'الفريق المسؤول', 'القيمة المعتمدة'], rows, [3.6, 5.2, 3.8, 2.3, 2.1])

# ---------------------------------------------------------------- 12
heading('12. الأسرار التي تُدخل يوم التثبيت (لا تُكتب في أي ملف)')
table(['السر', 'متى يُطلب', 'من يُدخله', 'أين يُحفظ بعد التثبيت'], [
    ['كلمة مرور مسؤول PostgreSQL', 'Local (تُختار جديدة) أو Remote (حساب DBA)', 'الـ DBA', 'Local: هي كلمة مرور postgres. لا تُخزّن لدى المنصة'],
    ['كلمة مرور `cyberlms_owner`', 'Local/Remote — Enter لتوليدها', 'الـ DBA أو توليد آلي', 'تُعرض مرة واحدة على الشاشة فقط (لا تُسجّل) وتُسلَّم للـ DBA'],
    ['كلمة مرور `cyberlms_app`', 'تُولَّد آليًا (Prepared: يُدخلها الـ DBA)', '—', 'ملف الإعدادات المحمي فقط'],
    ['كلمة مرور ملف PFX', 'CertificateSource = Pfx', 'فريق الشهادات', 'لا تُخزّن'],
    ['كلمة مرور المسؤول المحلي الأول', 'Local/Both', 'مالك المشروع', 'مُشفّرة (hash) في قاعدة البيانات، ويُجبر على تغييرها عند أول دخول'],
    ['كلمة مرور حساب البريد', 'إذا كان SmtpUsername غير فارغ', 'فريق البريد', 'ملف الإعدادات المحمي فقط'],
], [4, 4.5, 3, 5.5])

# ---------------------------------------------------------------- 13
heading('13. يوم التثبيت')
bullets([
    'فك ضغط الحزمة إلى `C:\\Deploy\\`، ووضع المثبّتات في `prereqs\\` والشهادة في `certs\\`.',
    'نسخ `install.settings.sample.psd1` إلى `install.settings.psd1` وتعبئته من جدول القسم 11.',
    'النقر بالزر الأيمن على `Install-CyberLMS.cmd` ثم «Run as administrator»، وإدخال الأسرار عند طلبها.',
    'الخطوات الآلية: (1) الفحص المسبق (2) مزايا IIS (3) Hosting Bundle (4) PostgreSQL (5) قاعدة البيانات والأدوار والتحقق (6) الشهادة (7) المجلدات والصلاحيات (8) ملف الإعدادات (9) موقع IIS (10) تشغيل أولي وأول مسؤول والمحتوى المبدئي (11) تشغيل الموقع والتحقق الآلي (12) النسخ الاحتياطي الليلي ونسخة أولى.',
    'إذا توقف المثبّت: يذكر السبب بوضوح. بعد معالجته يُعاد تشغيل نفس الأمر، فيتحقق من الخطوات المنجزة دون تكرارها.',
    'في النهاية يعرض ملخصًا وملاحظات (مثل أمر SPN)، ورابط المنصة، وكلمة مرور `cyberlms_owner` مرة واحدة.',
    'بعد التثبيت: الدخول بحساب المسؤول الأول، ومراجعة المحتوى المبدئي (مسودات) واعتماده، وتنفيذ قائمة القبول في `docs\\PRODUCTION_ACCEPTANCE.md`.',
])

# ---------------------------------------------------------------- 14
heading('14. ما تم اختباره وما يلزم اختباره على بيئتكم')
para('اختُبر المثبّت بتثبيت كامل من الحزمة النهائية على خادم Windows افتراضي (محاكاة): PostgreSQL 16 حقيقية، والتطبيق الحقيقي، وشهادة حقيقية من جهة مصدرة داخلية، وصلاحيات ملفات حقيقية لحساب تشغيل محدود، ومتصفح حقيقي. أما مكونات Windows الخاصة (IIS ومخزن الشهادات والسجل وicacls وTask Scheduler والتوقيع الرقمي) فقد حوكيت بسلوكها الفعلي. النتيجة: 49 فحصًا ناجحًا من 49 (في ثلاث مرات تشغيل متتالية)، منها:')
bullets([
    'رفض الدخول بـ Windows على خادم خارج النطاق، ورفض الإعدادات الخاطئة والمثبّت غير الموقّع، دون تغيير أي شيء.',
    'تثبيت كامل ناجح: أدوار غير مميزة، و27 فحصًا بعد التثبيت ناجحة، ونسخة احتياطية قابلة للاسترجاع لا تُكتب فوق نسخة أخرى ولو أُخذتا في نفس الثانية، وعدم ظهور أي كلمة مرور في أي سجل.',
    'إعادة التشغيل دون تغيير، والتوقف السليم مع كلمة مرور خاطئة دون التأثير على الموقع العامل، والتحديث مع نسخة احتياطية مسبقة، ووضع القاعدة المجهزة مسبقًا (Prepared).',
    'اختبارات القبول في المتصفح على الموقع الناتج: التصيد التفاعلي 31/31، والاستخدام المقبول 22/22، والحساب والهوية 22/22، و17 صفحة دون أخطاء ودون أي طلب خارجي.',
])
para('يلزم التحقق منه على آلة اختبار حقيقية قبل الإنتاج (Profile = Evaluation ثم المراجعة المستقلة):', bold=True)
bullets([
    'تشغيل IIS الحقيقي ووحدة ASP.NET Core Module.',
    'الدخول بـ Windows وKerberos وSPN على نطاقكم الفعلي.',
    'أسماء خيارات مثبّت EnterpriseDB في الإصدار الذي ستنزلونه.',
    'التوقيع الرقمي الحقيقي للمثبّتات التي نزّلتموها.',
    'سياسة AllSigned إن كانت مفروضة.',
    'تشغيل السكربتات بـ Windows PowerShell 5.1؛ فُحصت توافقيتها آليًا ولم تُشغَّل عليه.',
])

doc.save(args.out)
print('written', args.out)
