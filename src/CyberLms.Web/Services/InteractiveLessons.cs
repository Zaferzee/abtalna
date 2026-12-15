namespace CyberLms.Web.Services;

/// <summary>
/// Interactive learning experiences (WAEI Interactive Learning Engine). A content item keeps its id, owner, audience,
/// assessment, acknowledgments and reports exactly as before; only its employee page is rendered as an interactive
/// experience instead of the standard reader. Items are matched by their starter-pack code (stable across installations,
/// unlike database ids). The standard reader stays available with <c>?mode=text</c> (accessibility, printing, review).
/// </summary>
public static class InteractiveLessons
{
    private static readonly Dictionary<string, string> ByStarterCode = new(StringComparer.Ordinal)
    {
        ["AWT-002"] = "Phishing",
        ["AWT-001"] = "AcceptableUse",
        ["AWT-003"] = "AccountIdentity",
    };

    /// <summary>The experience (its view under Views/Content/Experiences/_{name}) of a starter-pack item, or null for the standard reader.</summary>
    public static string? ExperienceFor(string? starterCode) =>
        starterCode != null && ByStarterCode.TryGetValue(starterCode, out var key) ? key : null;
}
