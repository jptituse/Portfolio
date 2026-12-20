// Stand-ins for Home Screen Sections' and File Transformation's types, under their names, with the members Portfolio's
// plugin reaches by reflection, as read from their source. Their state is static, as theirs is, so only
// HomeScreenSectionsTests uses them.

namespace Jellyfin.Plugin.HomeScreenSections
{
    /// <summary>Stands in for each plugin's own Newtonsoft <c>JObject</c>, parsed from JSON.</summary>
    public sealed class FakeJObject
    {
        private FakeJObject(string json) => Json = json;

        public string Json { get; }

        public static FakeJObject Parse(string json) => new(json);
    }

    public static class PluginInterface
    {
        public static List<string> Registered { get; } = [];

        public static void RegisterSection(FakeJObject payload) => Registered.Add(payload.Json);
    }

    public enum SectionViewMode
    {
        Portrait,
        Landscape,
        Square,
        Small,
    }

    public sealed class SectionSettings
    {
        public string SectionId { get; set; } = string.Empty;

        public bool Enabled { get; set; }

        public bool AllowUserOverride { get; set; }

        public int LowerLimit { get; set; }

        public int UpperLimit { get; set; }

        public int OrderIndex { get; set; }

        public SectionViewMode ViewMode { get; set; } = SectionViewMode.Landscape;

        public bool HideWatchedItems { get; set; }
    }

    public sealed class PluginConfiguration
    {
        public bool Enabled { get; set; } = true;

        public SectionSettings[] SectionSettings { get; set; } = [];
    }

    public sealed class HomeScreenSectionsPlugin
    {
        public static HomeScreenSectionsPlugin? Instance { get; set; }

        public PluginConfiguration Configuration { get; set; } = new();

        public int Saves { get; private set; }

        public void SaveConfiguration() => Saves++;
    }
}

namespace Jellyfin.Plugin.FileTransformation
{
    public static class PluginInterface
    {
        public static List<string> Registered { get; } = [];

        public static void RegisterTransformation(Jellyfin.Plugin.HomeScreenSections.FakeJObject payload) => Registered.Add(payload.Json);
    }
}
