using System.Reflection;
using System.Text.Json.Nodes;
using Jellyfin.Plugin.HomeScreenSections;
using Jellyfin.Plugin.Portfolio.Web;
using Microsoft.Extensions.Logging.Abstractions;
using Bridge = Jellyfin.Plugin.Portfolio.Web.HomeScreenSections;
using FileTransformation = Jellyfin.Plugin.FileTransformation;

namespace Jellyfin.Plugin.Portfolio.Tests.Web;

/// <summary>Against the stand-ins for Home Screen Sections and File Transformation, whose state is static: the tests
/// that touch it are here alone, which xUnit runs one at a time.</summary>
public sealed class HomeScreenSectionsTests : IDisposable
{
    private static readonly Assembly Stand_ins = typeof(HomeScreenSectionsPlugin).Assembly;

    public HomeScreenSectionsTests()
    {
        HomeScreenSectionsPlugin.Instance = new HomeScreenSectionsPlugin();
        PluginInterface.Registered.Clear();
        FileTransformation.PluginInterface.Registered.Clear();
    }

    public void Dispose()
    {
        HomeScreenSectionsPlugin.Instance = null;
        WebHome.Status = WebHomeStatus.Off;
    }

    private static SectionSettings[] Entries => HomeScreenSectionsPlugin.Instance!.Configuration.SectionSettings;

    // MARK: Registering

    [Fact]
    public void RegistersEachRowsSectionWithItsPlaceAndItsContentsMethod()
    {
        Bridge.Register(Stand_ins, [Bridge.SectionPayload(3)]);

        var payload = JsonNode.Parse(Assert.Single(PluginInterface.Registered))!;
        Assert.Equal("PortfolioHomeRow03", (string?)payload["id"]);
        Assert.Equal("Portfolio: Home row 3", (string?)payload["displayText"]);
        Assert.Equal("3", (string?)payload["additionalData"]);
        Assert.Equal(1, (int?)payload["limit"]);
        var type = Type.GetType($"{(string?)payload["resultsClass"]}, {(string?)payload["resultsAssembly"]}");
        Assert.Equal(typeof(HomeScreenSectionRows), type);
        Assert.NotNull(type!.GetMethod((string)payload["resultsMethod"]!));
    }

    [Fact]
    public void HasFileTransformationPutTheScriptInTheWebClientsPage()
    {
        Bridge.Transform(Stand_ins, Bridge.ScriptPayload());

        var payload = JsonNode.Parse(Assert.Single(FileTransformation.PluginInterface.Registered))!;
        Assert.Equal(@"^index\.html$", (string?)payload["fileNamePattern"]);
        Assert.True(Guid.TryParse((string?)payload["id"], out _));
        var type = Type.GetType($"{(string?)payload["callbackClass"]}, {(string?)payload["callbackAssembly"]}");
        Assert.Equal(typeof(WebHomeScript), type);
        var method = type!.GetMethod((string)payload["callbackMethod"]!);
        Assert.True(method is { IsStatic: true });
        Assert.Equal(typeof(IndexHtmlFile), Assert.Single(method!.GetParameters()).ParameterType);
    }

    [Fact]
    public void SaysWhatsWrongWithAPluginThatRegistersOtherwise()
    {
        Assert.Throws<InvalidOperationException>(() => Bridge.Register(typeof(WebHome).Assembly, [Bridge.SectionPayload(1)]));
    }

    // MARK: Home Screen Sections' settings

    [Fact]
    public void AddsAnEntryForEachRowInOrderLeavingThoseTheAdminChanged()
    {
        HomeScreenSectionsPlugin.Instance!.Configuration.SectionSettings =
        [
            new SectionSettings { SectionId = "ContinueWatching", Enabled = true, OrderIndex = 0 },
            new SectionSettings { SectionId = "PortfolioHomeRow02", Enabled = false, OrderIndex = 4, ViewMode = SectionViewMode.Square },
        ];

        var added = Bridge.AddSettings(Stand_ins, ["PortfolioHomeRow01", "PortfolioHomeRow02", "PortfolioHomeRow03"], 900);

        Assert.Equal(2, added);
        Assert.Equal(["ContinueWatching", "PortfolioHomeRow02", "PortfolioHomeRow01", "PortfolioHomeRow03"], Entries.Select(entry => entry.SectionId));
        Assert.Equal([0, 4, 900, 902], Entries.Select(entry => entry.OrderIndex));
        var first = Entries[2];
        Assert.True(first.Enabled);
        Assert.False(first.AllowUserOverride);
        Assert.Equal((1, 1), (first.LowerLimit, first.UpperLimit));
        Assert.Equal(SectionViewMode.Portrait, first.ViewMode);
        Assert.Equal((false, SectionViewMode.Square), (Entries[1].Enabled, Entries[1].ViewMode));
        Assert.Equal(1, HomeScreenSectionsPlugin.Instance.Saves);

        Assert.Equal(0, Bridge.AddSettings(Stand_ins, ["PortfolioHomeRow01"], 900));
        Assert.Equal(1, HomeScreenSectionsPlugin.Instance.Saves);
    }

    [Fact]
    public void TakesOnlyItsRowsOutOfTheSettings()
    {
        Bridge.AddSettings(Stand_ins, ["ContinueWatching", "PortfolioHomeRow01", "PortfolioHomeRow02"], 0);

        Assert.Equal(2, Bridge.RemoveSettings(Stand_ins, section => WebHome.SlotOf(section) is not null));

        Assert.Equal(["ContinueWatching"], Entries.Select(entry => entry.SectionId));
        Assert.Equal(2, HomeScreenSectionsPlugin.Instance!.Saves);
    }

    // MARK: Setting up

    [Fact]
    public void PutsTheRowsThereOnceTheAdminTurnsThemOnAndTakesThemOutOnceTheyTurnThemOff()
    {
        var setup = Setup(Stand_ins);

        Assert.True(setup.Apply(new WebHomeSettings(true, true)));
        Assert.True(setup.Apply(new WebHomeSettings(true, true)));

        Assert.Equal(WebHome.SlotCount, PluginInterface.Registered.Count);
        Assert.Single(FileTransformation.PluginInterface.Registered);
        Assert.Equal(Enumerable.Range(1, WebHome.SlotCount).Select(WebHome.SectionId), Entries.Select(entry => entry.SectionId));
        Assert.Equal(WebHomeStatus.Shown, setup.Status());

        HomeScreenSectionsPlugin.Instance!.Configuration.Enabled = false;
        Assert.Equal(WebHomeStatus.HomeScreenSectionsOff, setup.Status());

        Assert.True(setup.Apply(new WebHomeSettings(false, true)));
        Assert.Empty(Entries);
        Assert.Equal(WebHomeStatus.Off, setup.Status());
    }

    [Fact]
    public void SaysWhichPluginIsMissing()
    {
        Assert.True(Setup().Apply(new WebHomeSettings(true, true)));
        Assert.Equal(WebHomeStatus.NeedsHomeScreenSections, WebHome.Status);

        Assert.True(Setup(Stand_ins, hasFileTransformation: false).Apply(new WebHomeSettings(true, true)));
        Assert.Equal(WebHomeStatus.NeedsFileTransformation, WebHome.Status);
        Assert.Empty(FileTransformation.PluginInterface.Registered);
    }

    [Fact]
    public void TriesAgainWhileHomeScreenSectionsHasntStarted()
    {
        HomeScreenSectionsPlugin.Instance = null;
        var setup = Setup(Stand_ins);

        Assert.False(setup.Apply(new WebHomeSettings(true, true)));
        Assert.Equal(WebHomeStatus.Failed, WebHome.Status);

        HomeScreenSectionsPlugin.Instance = new HomeScreenSectionsPlugin();
        Assert.True(setup.Apply(new WebHomeSettings(true, true)));
        Assert.Equal(WebHomeStatus.Shown, WebHome.Status);
        // Registered once: the first try registered them before it found no settings.
        Assert.Equal(WebHome.SlotCount, PluginInterface.Registered.Count);
    }

    private static WebHomeSetup Setup(Assembly? hss = null, bool hasFileTransformation = true) =>
        new(
            name => name switch
            {
                Bridge.AssemblyName => hss,
                Bridge.FileTransformationName when hasFileTransformation => hss,
                _ => null,
            },
            NullLogger.Instance);
}
