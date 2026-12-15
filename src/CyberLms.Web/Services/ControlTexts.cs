namespace CyberLms.Web.Services;

/// <summary>
/// Official Arabic wording of the NCA controls referenced by the starter content, for administrators only (shown when they add or
/// edit content, never to employees). Only texts verified against the official document are listed; any other reference is shown
/// by its number alone. Source: الضوابط الأساسية للأمن السيبراني (ECC-2:2024), الهيئة الوطنية للأمن السيبراني.
/// </summary>
public static class ControlTexts
{
    public record Entry(string Number, string Text, string? Parent = null);

    private static readonly Dictionary<string, Entry> Ecc = new(StringComparer.Ordinal)
    {
        ["1-10-1"] = new("1-10-1", "يجب تطوير واعتماد برنامج للتوعية بالأمن السيبراني في الجهة من خلال قنوات متعددة دورياً، وذلك لتعزيز الوعي بالأمن السيبراني وتهديداته ومخاطره، وبناء ثقافة إيجابية للأمن السيبراني."),
        ["1-10-3-1"] = new("1-10-3-1", "التعامل الآمن مع خدمات البريد الإلكتروني خصوصاً مع رسائل التصيد الإلكتروني.",
            "يجب أن يغطي برنامج التوعية بالأمن السيبراني كيفية حماية الجهة من أهم المخاطر والتهديدات السيبرانية وما يستجد منها، بما في ذلك:"),
        ["2-1-3"] = new("2-1-3", "يجب تحديد وتوثيق واعتماد ونشر سياسة الاستخدام المقبول للأصول المعلوماتية والتقنية للجهة."),
        ["2-1-4"] = new("2-1-4", "يجب تطبيق سياسة الاستخدام المقبول للأصول المعلوماتية والتقنية للجهة."),
    };

    /// <summary>The control numbers in a reference line (e.g. "2-1-3، 2-1-4" or "ECC 1-10-3-2"), each with its verified text when known.</summary>
    public static List<(string Number, Entry? Entry)> For(string framework, string reference)
    {
        var ecc = framework.Contains("ECC", StringComparison.OrdinalIgnoreCase);
        return System.Text.RegularExpressions.Regex.Matches(reference, @"(?<![\d-])(\d+(?:-\d+){1,3})(?![\d-])")
            .Select(m => m.Groups[1].Value).Distinct()
            .Select(n => (n, ecc && Ecc.TryGetValue(n, out var e) ? e : null)).ToList();
    }
}
