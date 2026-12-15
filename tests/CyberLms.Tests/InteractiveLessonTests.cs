using System.Net;
using CyberLms.Web.Domain;
using CyberLms.Web.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using static CyberLms.Tests.HttpExt;

namespace CyberLms.Tests;

/// <summary>
/// WAEI interactive experience for AWT-002: the same content item (id, audience, assessment, reports) rendered as an interactive
/// lesson; the standard reader stays available with ?mode=text; viewing records nothing; the lesson's final button starts the
/// official assessment through the normal flow, and the training result never reaches the server.
/// </summary>
public class InteractiveLessonTests(TestApp app) : IClassFixture<TestApp>
{
    private const string NewAdminPass = "Admin#NewPass99";
    private const string UserPass = "Employee#Pass123";
    private static readonly SemaphoreSlim Gate = new(1, 1);

    private async Task<HttpClient> LoginAsync(string user, string pass, string? newPass = null)
    {
        var c = app.NewClient();
        (await c.PostForm("/Account/Login", "/Account/Login", [F("Username", user), F("Password", pass)])).EnsureRedirect();
        var home = await c.GetAsync("/");
        if (home.StatusCode == HttpStatusCode.Redirect && home.Headers.Location!.ToString().Contains("ChangePassword"))
            (await c.PostForm("/Account/ChangePassword", "/Account/ChangePassword", [F("Current", pass), F("New", newPass!), F("Confirm", newPass!)])).EnsureRedirect();
        return c;
    }

    private async Task<HttpClient> AdminAsync()
    {
        try { return await LoginAsync("admin", NewAdminPass, NewAdminPass); } catch (Exception) { }
        return await LoginAsync("admin", TestApp.AdminPass, NewAdminPass);
    }

    private async Task<(int Phishing, int Other, int AssessmentId)> Pack()
    {
        await Gate.WaitAsync();
        try { await StarterContentPack.InstallAsync(app.Services, NullLogger.Instance); }
        finally { Gate.Release(); }
        return await app.Db(async d =>
        {
            var rows = await d.SystemSettings.Where(s => s.Key.StartsWith(StarterContentPack.ItemPrefix)).ToListAsync();
            int Id(string code) => int.Parse(rows.Single(r => r.Value!.Contains($"\"Code\":\"{code}\"")).Key[StarterContentPack.ItemPrefix.Length..]);
            var phishing = Id("AWT-002");
            return (phishing, Id("AWT-004"), await d.Assessments.Where(a => a.ContentId == phishing).Select(a => a.Id).SingleAsync());
        });
    }

    private async Task<(HttpClient Client, int UserId)> Employee()
    {
        var admin = await AdminAsync();
        var name = "lab." + Guid.NewGuid().ToString("N")[..8];
        (await admin.PostForm("/Admin/Users/Create", "/Admin/Users/Create", [F("Username", name), F("DisplayName", "موظف " + name), F("AuthSource", "Local"), F("Password", UserPass), F("IsActive", "true")])).EnsureRedirect();
        var c = await LoginAsync(name, UserPass, "Lab#NewPass123");
        return (c, await app.Db(d => d.Users.Where(u => u.Username == name).Select(u => u.Id).SingleAsync()));
    }

    [Fact]
    public void Only_the_phishing_item_has_an_interactive_experience()
    {
        Assert.Equal("Phishing", InteractiveLessons.ExperienceFor("AWT-002"));
        Assert.Equal("AcceptableUse", InteractiveLessons.ExperienceFor("AWT-001"));
        Assert.Equal("AccountIdentity", InteractiveLessons.ExperienceFor("AWT-003"));
        Assert.Null(InteractiveLessons.ExperienceFor("AWT-004"));
        Assert.Null(InteractiveLessons.ExperienceFor(null));
    }

    [Fact]
    public async Task The_phishing_item_renders_the_experience_and_text_mode_keeps_the_standard_reader()
    {
        var (phishing, other, asm) = await Pack();
        var (emp, uid) = await Employee();

        var page = await emp.GetStringAsync($"/Content/Details/{phishing}");
        Assert.Contains("data-wl ", page);
        foreach (var n in Enumerable.Range(1, 5)) Assert.Contains($"data-wl-stage=\"{n}\"", page);
        Assert.Contains("/img/waei/phishing/employee-desk.jpg", page);
        Assert.Contains("/js/waei-lab.js", page);
        Assert.Contains($"action=\"/Assessments/Start/{asm}\"", page);                 // the official assessment, normal flow
        Assert.Contains("إنهاء المادة والانتقال إلى التقييم", page);
        Assert.Contains($"waei-lab:v1:{uid}:{phishing}:", page);                        // training progress is per user + content version
        Assert.DoesNotContain("<script>", page);                                         // CSP: no inline script
        Assert.DoesNotMatch("(src|href)=\"(https?:)?//", page);                          // no external resource (on-premises)
        Assert.DoesNotContain("data-q-submit", page);                                    // the assessment is not embedded in the lesson
        Assert.DoesNotContain("1-10-3-1", page);                                         // control references are for administrators only
        Assert.DoesNotContain("التعامل الآمن مع خدمات البريد الإلكتروني خصوصاً", page);

        var text = await emp.GetStringAsync($"/Content/Details/{phishing}?mode=text");
        Assert.DoesNotContain("data-wl ", text);
        Assert.Contains("doc-body", text);
        Assert.Contains($"/Assessments/Start/{asm}", text);

        var std = await emp.GetStringAsync($"/Content/Details/{other}");                // other items are unchanged
        Assert.DoesNotContain("data-wl ", std);
        Assert.Contains("doc-body", std);

        // viewing the lesson records nothing
        Assert.Equal(0, await app.Db(d => d.AssessmentAttempts.CountAsync(a => a.UserId == uid)));
        Assert.Equal(0, await app.Db(d => d.ContentCompletions.CountAsync(a => a.UserId == uid)));
        Assert.Equal(0, await app.Db(d => d.UserAcknowledgments.CountAsync(a => a.UserId == uid)));
    }

    [Fact]
    public async Task The_final_button_starts_the_official_assessment_and_reflects_its_result()
    {
        var (phishing, _, asm) = await Pack();
        var (emp, uid) = await Employee();

        var start = await emp.PostForm($"/Content/Details/{phishing}", $"/Assessments/Start/{asm}", []);
        Assert.Equal(HttpStatusCode.Redirect, start.StatusCode);
        var take = start.Headers.Location!.ToString();
        Assert.Contains("/Assessments/Take/", take);
        Assert.Contains("data-q-submit", await emp.GetStringAsync(take));
        Assert.Contains("إكمال التقييم", await emp.GetStringAsync($"/Content/Details/{phishing}"));   // in progress: continue

        // pass it: the lesson now links to the result instead of starting again
        var attemptId = int.Parse(take.Split('/').Last());
        var qs = await app.Db(d => d.Questions.Include(q => q.Options).Where(q => q.AssessmentId == asm).ToListAsync());
        (await emp.PostForm(take, $"/Assessments/Submit/{attemptId}", qs.Select(q => F($"q_{q.Id}", q.Options.Single(o => o.IsCorrect).Id.ToString())).ToList())).EnsureRedirect();
        var done = await app.Db(d => d.AssessmentAttempts.SingleAsync(a => a.Id == attemptId));
        Assert.True(done.Passed); Assert.Equal(100m, done.Percentage);
        var after = await emp.GetStringAsync($"/Content/Details/{phishing}");
        Assert.Contains("عرض نتيجتك في التقييم", after);
        Assert.Contains($"/Assessments/Result/{attemptId}", after);
        Assert.DoesNotContain($"action=\"/Assessments/Start/{asm}\"", after);

        // the result is in the normal report
        var admin = await AdminAsync();
        Assert.Contains("lab.", await admin.GetStringAsync($"/Admin/Reports/Assessments?assessmentId={asm}&status=Passed"));
    }

    [Fact]
    public async Task A_required_reading_acknowledgment_is_recorded_from_the_lesson_and_unlocks_the_assessment()
    {
        var (phishing, _, asm) = await Pack();
        var (emp, uid) = await Employee();
        await app.Db(async d => { await d.Contents.Where(c => c.Id == phishing).ExecuteUpdateAsync(u => u.SetProperty(c => c.RequiresAcknowledgment, true).SetProperty(c => c.AcknowledgmentText, "أقر بأنني اطلعت وتعلمت.")); return 0; });
        try
        {
            var page = await emp.GetStringAsync($"/Content/Details/{phishing}");
            Assert.Contains("wl-ack-form", page); Assert.Contains("أقر بأنني اطلعت وتعلمت.", page);
            Assert.Contains($"action=\"/Content/Acknowledge/{phishing}\"", page);
            Assert.DoesNotContain($"action=\"/Assessments/Start/{asm}\"", page);          // waits for the acknowledgment
            (await emp.PostForm($"/Content/Details/{phishing}", $"/Content/Acknowledge/{phishing}", [])).EnsureRedirect();
            Assert.Equal(1, await app.Db(d => d.UserAcknowledgments.CountAsync(a => a.UserId == uid && a.ContentId == phishing)));
            var after = await emp.GetStringAsync($"/Content/Details/{phishing}");
            Assert.Contains("تم تسجيل إقرارك بنجاح", after);
            Assert.Contains($"action=\"/Assessments/Start/{asm}\"", after);
        }
        finally
        {
            await app.Db(async d => { await d.Contents.Where(c => c.Id == phishing).ExecuteUpdateAsync(u => u.SetProperty(c => c.RequiresAcknowledgment, false)); return 0; });
        }
    }

    private Task<int> ContentOf(string code) => app.Db(async d =>
    {
        var rows = await d.SystemSettings.Where(s => s.Key.StartsWith(StarterContentPack.ItemPrefix)).ToListAsync();
        return int.Parse(rows.Single(r => r.Value!.Contains($"\"Code\":\"{code}\"")).Key[StarterContentPack.ItemPrefix.Length..]);
    });

    [Fact]
    public async Task The_acceptable_use_item_is_a_day_of_decisions_ending_with_a_signed_charter()
    {
        await Pack();
        var aup = await ContentOf("AWT-001");
        var asm = await app.Db(d => d.Assessments.Where(a => a.ContentId == aup).Select(a => a.Id).SingleAsync());
        var (emp, uid) = await Employee();

        var page = await emp.GetStringAsync($"/Content/Details/{aup}");
        Assert.Contains("data-wl-component=\"day\"", page);
        foreach (var n in Enumerable.Range(1, 6)) Assert.Contains($"data-wl-moment=\"{n}\"", page);
        Assert.Contains("data-wl-component=\"charter\"", page);
        Assert.Contains("ميثاق الاستخدام الآمن لأصول الجهة", page);
        Assert.DoesNotContain("2-1-3", page); Assert.DoesNotContain("سياسة الاستخدام المقبول للأصول المعلوماتية", page);   // admin-only references
        Assert.Contains($"action=\"/Assessments/Start/{asm}\"", page);
        Assert.DoesNotContain("data-wl ", await emp.GetStringAsync($"/Content/Details/{aup}?mode=text"));

        // signing the charter is the item's acknowledgment (recorded, reported) and unlocks the assessment
        await app.Db(async d => { await d.Contents.Where(c => c.Id == aup).ExecuteUpdateAsync(u => u.SetProperty(c => c.RequiresAcknowledgment, true).SetProperty(c => c.AcknowledgmentText, "أقر وألتزم بالميثاق.")); return 0; });
        try
        {
            var unsigned = await emp.GetStringAsync($"/Content/Details/{aup}");
            Assert.Contains("توقيع الميثاق", unsigned); Assert.Contains("أوقّع الميثاق", unsigned);
            Assert.DoesNotContain($"action=\"/Assessments/Start/{asm}\"", unsigned);
            (await emp.PostForm($"/Content/Details/{aup}", $"/Content/Acknowledge/{aup}", [])).EnsureRedirect();
            Assert.Equal(1, await app.Db(d => d.UserAcknowledgments.CountAsync(a => a.UserId == uid && a.ContentId == aup)));
            Assert.Contains($"action=\"/Assessments/Start/{asm}\"", await emp.GetStringAsync($"/Content/Details/{aup}"));
        }
        finally
        {
            await app.Db(async d => { await d.Contents.Where(c => c.Id == aup).ExecuteUpdateAsync(u => u.SetProperty(c => c.RequiresAcknowledgment, false)); return 0; });
        }
    }

    [Fact]
    public async Task The_account_item_is_a_day_on_the_phone_ending_with_a_confirmed_protection_card()
    {
        await Pack();
        var acc = await ContentOf("AWT-003");
        var asm = await app.Db(d => d.Assessments.Where(a => a.ContentId == acc).Select(a => a.Id).SingleAsync());
        var (emp, uid) = await Employee();
        var page = await emp.GetStringAsync($"/Content/Details/{acc}");
        Assert.Contains("data-wl-rule-target=\"بطاقتك\"", page);
        foreach (var n in Enumerable.Range(1, 6)) Assert.Contains($"data-wl-moment=\"{n}\"", page);
        Assert.Contains("class=\"wl-phone\"", page);
        Assert.Contains("بطاقة حماية حسابي", page);
        Assert.DoesNotContain("2-2-3", page);                                            // admin-only references
        Assert.Contains($"action=\"/Assessments/Start/{asm}\"", page);
        await app.Db(async d => { await d.Contents.Where(c => c.Id == acc).ExecuteUpdateAsync(u => u.SetProperty(c => c.RequiresAcknowledgment, true).SetProperty(c => c.AcknowledgmentText, "أؤكد التزامي.")); return 0; });
        try
        {
            var unsigned = await emp.GetStringAsync($"/Content/Details/{acc}");
            Assert.Contains("تأكيد بطاقتك", unsigned); Assert.DoesNotContain($"action=\"/Assessments/Start/{asm}\"", unsigned);
            (await emp.PostForm($"/Content/Details/{acc}", $"/Content/Acknowledge/{acc}", [])).EnsureRedirect();
            Assert.Equal(1, await app.Db(d => d.UserAcknowledgments.CountAsync(a => a.UserId == uid && a.ContentId == acc)));
            Assert.Contains($"action=\"/Assessments/Start/{asm}\"", await emp.GetStringAsync($"/Content/Details/{acc}"));
        }
        finally
        {
            await app.Db(async d => { await d.Contents.Where(c => c.Id == acc).ExecuteUpdateAsync(u => u.SetProperty(c => c.RequiresAcknowledgment, false)); return 0; });
        }
    }

    [Fact]
    public async Task Administrators_see_the_official_control_wording_when_editing_starter_content()
    {
        await Pack();
        var admin = await AdminAsync();
        var aup = await admin.GetStringAsync($"/Admin/Authoring/Basics/{await ContentOf("AWT-001")}");
        Assert.Contains("دليل المرجع التنظيمي", aup);
        Assert.Contains("يجب تحديد وتوثيق واعتماد ونشر سياسة الاستخدام المقبول للأصول المعلوماتية والتقنية للجهة.", aup);
        Assert.Contains("يجب تطبيق سياسة الاستخدام المقبول للأصول المعلوماتية والتقنية للجهة.", aup);
        var phishing = await admin.GetStringAsync($"/Admin/Authoring/Basics/{await ContentOf("AWT-002")}");
        Assert.Contains("التعامل الآمن مع خدمات البريد الإلكتروني خصوصاً مع رسائل التصيد الإلكتروني.", phishing);
    }

    [Fact]
    public async Task An_unpublished_item_is_a_preview_for_administrators_and_hidden_from_employees()
    {
        var (phishing, _, asm) = await Pack();
        var admin = await AdminAsync();
        var (emp, _) = await Employee();
        await app.Db(async d => { await d.Contents.Where(c => c.Id == phishing).ExecuteUpdateAsync(u => u.SetProperty(c => c.Status, ContentStatus.Draft)); return 0; });
        try
        {
            var preview = await admin.GetStringAsync($"/Content/Details/{phishing}");
            Assert.Contains("data-wl-live-mode=\"preview\"", preview);
            Assert.Contains("معاينة إدارية", preview);
            Assert.DoesNotContain($"action=\"/Assessments/Start/{asm}\"", preview);   // no attempt can be started from a preview
            Assert.Equal(HttpStatusCode.NotFound, (await emp.GetAsync($"/Content/Details/{phishing}")).StatusCode);
        }
        finally
        {
            await app.Db(async d => { await d.Contents.Where(c => c.Id == phishing).ExecuteUpdateAsync(u => u.SetProperty(c => c.Status, ContentStatus.Published)); return 0; });
        }
    }
}
