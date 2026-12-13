using CyberLms.Web.Data;
using CyberLms.Web.Domain;
using CyberLms.Web.Models;
using CyberLms.Web.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace CyberLms.Web.Controllers;

[Authorize]
public class ContentController(AppDbContext db, ContentAuthoring authoring, EntityAccess access, SettingsService settings) : AppController
{
    /// <summary>Published content targeted to the current user's entity. Everything employees reach goes through this.</summary>
    private async Task<IQueryable<Content>> Visible() =>
        db.Contents.AsNoTracking().Where(EntityVisibility.Content(await EntityVisibility.ForUserAsync(db, User.UserId()))).Where(c => c.Status == ContentStatus.Published);

    private async Task<ContentIndexVm> Build(ContentType? type, string? q, bool policies)
    {
        var query = await Visible();
        if (policies) query = query.Where(c => c.Type == ContentType.Policy || c.Type == ContentType.Regulation);
        else if (type != null) query = query.Where(c => c.Type == type);
        if (!string.IsNullOrWhiteSpace(q)) { var s = q.Trim().ToLower(); query = query.Where(c => c.Title.ToLower().Contains(s) || (c.Description != null && c.Description.ToLower().Contains(s))); }
        var uid = User.UserId();
        var items = await query.OrderByDescending(c => c.PublishedAt).Take(500).ToListAsync();
        var ids = items.Select(i => i.Id).ToList();
        var acked = await db.UserAcknowledgments.Where(a => a.UserId == uid && ids.Contains(a.ContentId)).Select(a => new { a.ContentId, a.ContentVersion }).ToListAsync();
        var learning = (await LearningProgress.ForUser(db, uid)).Where(i => i.Content != null).ToDictionary(i => i.Content!.Id);
        return new ContentIndexVm
        {
            Learning = learning,
            Items = items, Type = type, Q = q, PoliciesOnly = policies,
            AcknowledgedIds = items.Where(i => acked.Any(a => a.ContentId == i.Id && a.ContentVersion == i.Version)).Select(i => i.Id).ToHashSet(),
        };
    }

    public async Task<IActionResult> Index(ContentType? type, string? q) => View(await Build(type, q, false));
    public async Task<IActionResult> Policies(string? q) => View("Index", await Build(null, q, true));

    public async Task<IActionResult> Details(int id, string? mode = null)
    {
        var c = await db.Contents.AsNoTracking().Include(x => x.Attachments).FirstOrDefaultAsync(x => x.Id == id);
        var preview = false;
        if (c == null) return NotFound();
        // employees: published and targeted to their entity; administrators may preview content they manage (any status)
        var visible = await (await Visible()).AnyAsync(x => x.Id == id);
        if (!visible)
        {
            if (!await access.CanInAsync(Capability.ManageContent, c.OwnerEntityId)) return NotFound();
            preview = c.Status != ContentStatus.Published;
        }
        var uid = User.UserId();
        // Employees see the published assessments of this content; an administrator previewing unpublished content also sees the draft one.
        var related = await db.Assessments.AsNoTracking().Where(a => a.ContentId == id && a.Questions.Any() && (a.IsPublished || preview)).OrderBy(a => a.Id).ToListAsync();
        var vm = new ContentDetailsVm
        {
            Content = c, Preview = preview, AckText = authoring.AckText(c),
            // An administrator previewing unpublished content cannot acknowledge it: the page behaves like the wizard's preview.
            Interactive = !preview, JustAcknowledged = TempData["AckDone"] is true, JustRead = TempData["ReadDone"] is true,
            Reading = await db.ContentCompletions.AsNoTracking().FirstOrDefaultAsync(r => r.UserId == uid && r.ContentId == id && r.ContentVersion == c.Version),
            Ack = await db.UserAcknowledgments.AsNoTracking().FirstOrDefaultAsync(a => a.UserId == uid && a.ContentId == id && a.ContentVersion == c.Version),
            Related = await AssessmentQueries.ForUser(db, uid, related),
        };
        // Interactive learning experience (same content, assessment and reports); "?mode=text" keeps the standard reader.
        var experience = InteractiveLessons.ExperienceFor(settings.Info(c.Id)?.Code);
        if (experience != null && mode != "text")
        {
            ViewData["Experience"] = experience;
            return View("Experience", vm);
        }
        ViewData["ExperienceAvailable"] = experience != null;
        return View(vm);
    }

    [HttpPost]
    public async Task<IActionResult> Acknowledge(int id)
    {
        var c = await (await Visible()).FirstOrDefaultAsync(x => x.Id == id && x.RequiresAcknowledgment);
        if (c == null) return NotFound();
        var uid = User.UserId();
        if (!await db.UserAcknowledgments.AnyAsync(a => a.UserId == uid && a.ContentId == id && a.ContentVersion == c.Version))
        {
            db.UserAcknowledgments.Add(new UserAcknowledgment { UserId = uid, ContentId = id, ContentVersion = c.Version });
            try { await db.SaveChangesAsync(); TempData["AckDone"] = true; }
            catch (DbUpdateException) { /* double click: unique index already holds the first acknowledgment */ }
        }
        return RedirectToAction(nameof(Details), null, new { id }, "sec-ack");
    }

    /// <summary>
    /// «تمت القراءة»: explicit completion of a reading item, i.e. published content with neither an acknowledgment nor a published
    /// assessment (those remain the completion evidence of other items, so they are refused here). Idempotent per content version.
    /// </summary>
    [HttpPost]
    public async Task<IActionResult> Complete(int id)
    {
        var c = await (await Visible()).FirstOrDefaultAsync(x => x.Id == id);
        if (c == null) return NotFound();
        if (c.RequiresAcknowledgment || await db.Assessments.AnyAsync(a => a.ContentId == id && a.IsPublished && a.Questions.Any()))
        {
            Failure("This item is completed through its acknowledgment or assessment.");
            return RedirectToAction(nameof(Details), new { id });
        }
        var uid = User.UserId();
        if (!await db.ContentCompletions.AnyAsync(r => r.UserId == uid && r.ContentId == id && r.ContentVersion == c.Version))
        {
            db.ContentCompletions.Add(new ContentCompletion { UserId = uid, ContentId = id, ContentVersion = c.Version });
            try { await db.SaveChangesAsync(); TempData["ReadDone"] = true; }
            catch (DbUpdateException) { /* double click: the unique index already holds the first record */ }
        }
        return RedirectToAction(nameof(Details), null, new { id }, "sec-read");
    }
}
