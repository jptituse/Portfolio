using System.Reflection;
using System.Runtime.Loader;
using System.Text.Json.Nodes;

namespace Jellyfin.Plugin.Portfolio.Web;

/// <summary>
/// The Home Screen Sections plugin (HSS) and File Transformation, reached by reflection, as neither can be referenced:
/// Jellyfin loads each plugin on its own, so their types aren't the plugin's. Read from HSS's source at 6911dac
/// (November 29, 2026) and File Transformation's (<c>PluginInterface</c>), and from how Jellyfin Enhanced registers its
/// row with HSS; never checked against a running server.
/// <para>HSS keeps the sections plugins register in memory alone (<c>PluginInterface.RegisterSection</c>), so they're
/// registered on every start, and lists a section only once its own settings have an entry for it
/// (<c>SectionSettings</c>), which registering doesn't make.</para>
/// </summary>
internal static class HomeScreenSections
{
    /// <summary>HSS's assembly's name.</summary>
    internal const string AssemblyName = "Jellyfin.Plugin.HomeScreenSections";

    /// <summary>File Transformation's assembly's name.</summary>
    internal const string FileTransformationName = "Jellyfin.Plugin.FileTransformation";

    private const string Namespace = "Jellyfin.Plugin.HomeScreenSections";

    /// <summary>A plugin's assembly as the server loaded it, by name, else none.</summary>
    /// <param name="name">Its name.</param>
    /// <returns>The assembly.</returns>
    internal static Assembly? Loaded(string name) =>
        AssemblyLoadContext.All.SelectMany(context => context.Assemblies).FirstOrDefault(assembly => assembly.GetName().Name == name);

    /// <summary>What HSS registers the section of the row at <paramref name="slot"/> from: its identifier, its name in
    /// HSS's settings, its place as its additional data, which HSS hands its content's method, and that method's
    /// class.</summary>
    /// <param name="slot">The row's place, from 1.</param>
    /// <returns>The payload, as JSON.</returns>
    internal static string SectionPayload(int slot) => new JsonObject
    {
        ["id"] = WebHome.SectionId(slot),
        ["displayText"] = WebHome.SectionName(slot),
        ["limit"] = 1,
        ["additionalData"] = slot.ToString(System.Globalization.CultureInfo.InvariantCulture),
        ["resultsAssembly"] = typeof(HomeScreenSectionRows).Assembly.FullName,
        ["resultsClass"] = typeof(HomeScreenSectionRows).FullName,
        ["resultsMethod"] = nameof(HomeScreenSectionRows.GetResults),
    }.ToJsonString();

    /// <summary>What File Transformation puts Portfolio's script in the web client's page with.</summary>
    /// <returns>The payload, as JSON.</returns>
    internal static string ScriptPayload() => new JsonObject
    {
        ["id"] = "8d6f2a35-6b8e-4d0f-9a43-1c0b8f6e2d71",
        ["fileNamePattern"] = WebHome.PagePattern,
        ["callbackAssembly"] = typeof(WebHomeScript).Assembly.FullName,
        ["callbackClass"] = typeof(WebHomeScript).FullName,
        ["callbackMethod"] = nameof(WebHomeScript.IndexHtml),
    }.ToJsonString();

    /// <summary>Registers sections with HSS.</summary>
    /// <param name="hss">HSS's assembly.</param>
    /// <param name="payloads">Each section's payload, as JSON.</param>
    internal static void Register(Assembly hss, IEnumerable<string> payloads) =>
        Invoke(hss, $"{Namespace}.PluginInterface", "RegisterSection", payloads);

    /// <summary>Registers a change to the web client's files with File Transformation.</summary>
    /// <param name="fileTransformation">File Transformation's assembly.</param>
    /// <param name="payload">The change's payload, as JSON.</param>
    internal static void Transform(Assembly fileTransformation, string payload) =>
        Invoke(fileTransformation, "Jellyfin.Plugin.FileTransformation.PluginInterface", "RegisterTransformation", [payload]);

    /// <summary>Whether HSS has the web's Home (its own setting, off until its admin turns it on).</summary>
    /// <param name="hss">HSS's assembly.</param>
    /// <returns>Whether it's on, or none if HSS can't say.</returns>
    internal static bool? IsOn(Assembly hss) =>
        Configuration(hss) is { } configuration && configuration.Object.GetType().GetProperty("Enabled")?.GetValue(configuration.Object) is bool on ? on : null;

    /// <summary>
    /// Adds an entry to HSS's settings for each of <paramref name="sections"/> it has none for, in order from
    /// <paramref name="firstOrderIndex"/>, and saves them: on, shown to everyone (users can't turn them off one by one,
    /// mine: there are <see cref="WebHome.SlotCount"/> of them, and a user who had saved their own choices would
    /// otherwise never see them), one each, as posters. Entries it has already, as the admin left them, stay.
    /// </summary>
    /// <param name="hss">HSS's assembly.</param>
    /// <param name="sections">The sections' identifiers, in order.</param>
    /// <param name="firstOrderIndex">The first section's order.</param>
    /// <returns>How many were added.</returns>
    internal static int AddSettings(Assembly hss, IReadOnlyList<string> sections, int firstOrderIndex)
    {
        var settings = Settings(hss);
        var current = settings.Entries;
        var have = current.Select(entry => SectionIdOf(entry, settings.EntryType)).ToHashSet(StringComparer.Ordinal);
        var added = sections
            .Select((id, index) => (Id: id, Order: firstOrderIndex + index))
            .Where(section => !have.Contains(section.Id))
            .Select(section => NewEntry(settings.EntryType, section.Id, section.Order))
            .ToList();
        if (added.Count > 0)
        {
            settings.Save([.. current, .. added]);
        }

        return added.Count;
    }

    /// <summary>Takes the entries for sections <paramref name="isOurs"/> out of HSS's settings, and saves them.</summary>
    /// <param name="hss">HSS's assembly.</param>
    /// <param name="isOurs">Whether a section is one to take out, by its identifier.</param>
    /// <returns>How many were taken out.</returns>
    internal static int RemoveSettings(Assembly hss, Func<string?, bool> isOurs)
    {
        var settings = Settings(hss);
        var kept = settings.Entries.Where(entry => !isOurs(SectionIdOf(entry, settings.EntryType))).ToList();
        var removed = settings.Entries.Count - kept.Count;
        if (removed > 0)
        {
            settings.Save(kept);
        }

        return removed;
    }

    private static void Invoke(Assembly assembly, string typeName, string methodName, IEnumerable<string> payloads)
    {
        var method = assembly.GetType(typeName)?.GetMethod(methodName, BindingFlags.Public | BindingFlags.Static)
            ?? throw new InvalidOperationException($"{assembly.GetName().Name} has no {typeName}.{methodName}");
        if (method.GetParameters() is not [var parameter])
        {
            throw new InvalidOperationException($"{typeName}.{methodName} doesn't take one payload");
        }

        // The plugin's JObject is its own Newtonsoft's, so the payload is parsed by its type.
        var parse = parameter.ParameterType.GetMethod("Parse", BindingFlags.Public | BindingFlags.Static, [typeof(string)])
            ?? throw new InvalidOperationException($"{parameter.ParameterType.FullName} can't be parsed from JSON");
        foreach (var payload in payloads)
        {
            try
            {
                method.Invoke(null, [parse.Invoke(null, [payload])]);
            }
            catch (TargetInvocationException exception) when (exception.InnerException is { } inner)
            {
                throw new InvalidOperationException($"{typeName}.{methodName} failed", inner);
            }
        }
    }

    private static (object Plugin, object Object)? Configuration(Assembly hss)
    {
        var pluginType = hss.GetType($"{Namespace}.HomeScreenSectionsPlugin");
        var plugin = pluginType?.GetProperty("Instance", BindingFlags.Public | BindingFlags.Static)?.GetValue(null);
        var configuration = plugin is null ? null : pluginType!.GetProperty("Configuration")?.GetValue(plugin);
        return plugin is null || configuration is null ? null : (plugin, configuration);
    }

    private static SettingsEntries Settings(Assembly hss)
    {
        var (plugin, configuration) = Configuration(hss) ?? throw new InvalidOperationException("Home Screen Sections hasn't started");
        var property = configuration.GetType().GetProperty("SectionSettings")
            ?? throw new InvalidOperationException("Home Screen Sections' settings have no SectionSettings");
        var entryType = property.PropertyType.GetElementType()
            ?? throw new InvalidOperationException("Home Screen Sections' SectionSettings isn't a list");
        var entries = (property.GetValue(configuration) as Array)?.Cast<object>().ToList() ?? [];
        return new SettingsEntries(plugin, configuration, property, entryType, entries);
    }

    private static string? SectionIdOf(object entry, Type entryType) => entryType.GetProperty("SectionId")?.GetValue(entry) as string;

    private static object NewEntry(Type entryType, string id, int order)
    {
        var entry = Activator.CreateInstance(entryType) ?? throw new InvalidOperationException("Can't make a Home Screen Sections section entry");
        void Set(string name, object value)
        {
            if (entryType.GetProperty(name) is not { CanWrite: true } property)
            {
                return;
            }

            if (property.PropertyType.IsEnum)
            {
                if (Enum.TryParse(property.PropertyType, value.ToString(), out var parsed))
                {
                    property.SetValue(entry, parsed);
                }
            }
            else
            {
                property.SetValue(entry, Convert.ChangeType(value, property.PropertyType, System.Globalization.CultureInfo.InvariantCulture));
            }
        }

        Set("SectionId", id);
        Set("Enabled", true);
        Set("AllowUserOverride", false);
        Set("LowerLimit", 1);
        Set("UpperLimit", 1);
        Set("OrderIndex", order);
        Set("ViewMode", "Portrait");
        Set("HideWatchedItems", false);
        return entry;
    }

    private sealed record SettingsEntries(object Plugin, object Configuration, PropertyInfo Property, Type EntryType, IReadOnlyList<object> Entries)
    {
        public void Save(IReadOnlyList<object> entries)
        {
            var array = Array.CreateInstance(EntryType, entries.Count);
            for (var index = 0; index < entries.Count; index++)
            {
                array.SetValue(entries[index], index);
            }

            Property.SetValue(Configuration, array);
            Plugin.GetType().GetMethod("SaveConfiguration", Type.EmptyTypes)?.Invoke(Plugin, null);
        }
    }
}
