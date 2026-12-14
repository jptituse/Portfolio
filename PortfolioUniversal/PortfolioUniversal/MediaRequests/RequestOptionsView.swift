import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Request's choices (#100), drawn with each platform's own controls (`RequestOptionsForm`): in a
/// popover on a Mac and iPad, and a sheet on iPhone (`requestOptionsPopover(_:heading:)`). The same
/// choices as the TV's panel (`MovieRequestOptionsViewModel`): the version, a show's seasons or a
/// collection's movies, and Advanced, with Request at its bottom, which asks with what's chosen and
/// closes it. Approve's panel is the same, for where an approved request goes.
struct RequestOptionsView: View {
    let options: MovieRequestOptionsViewModel
    /// What's asked for, over the choices: the title's name.
    var heading: String?

    @State private var formHeight: CGFloat = 0
    @Environment(\.requestsServerName) private var serverName

    var body: some View {
        #if os(iOS)
        NavigationStack {
            content
                .navigationTitle(heading ?? options.menu.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel, action: options.back)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    requestButton
                        .padding(Metrics.padding)
                }
        }
        .frame(idealWidth: Metrics.width, idealHeight: idealHeight)
        .presentationDetents(form.sections.isEmpty ? [.height(Metrics.confirmationHeight)] : [.medium, .large])
        #else
        VStack(alignment: .leading, spacing: 0) {
            if let heading {
                Text(heading)
                    .font(.app(.headline))
                    .lineLimit(2)
                    .padding([.horizontal, .top], Metrics.padding)
            }
            content
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: options.back)
                    .keyboardShortcut(.cancelAction)
                requestButton
                    .fixedSize()
            }
            .controlSize(.large)
            .padding(Metrics.padding)
        }
        .frame(width: Metrics.width)
        #endif
    }

    private var form: RequestOptionsForm {
        RequestOptionsForm(options.menu)
    }

    @ViewBuilder private var content: some View {
        let form = form
        if form.sections.isEmpty {
            // Nothing to choose: Request asks once it's pressed, rather than at a touch on a poster's plus.
            Text("Asks for it to be added to \(serverName).")
                .font(.app(.callout))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Metrics.padding)
                .padding(.top, Metrics.confirmationSpacing)
        } else {
            Form {
                ForEach(form.sections) { section in
                    Section {
                        ForEach(section.rows) { row($0) }
                    } header: {
                        if let header = section.header { Text(header) }
                    }
                }
            }
            .formStyle(.grouped)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, height in formHeight = height }
            #if os(macOS)
            .frame(height: min(max(formHeight, Metrics.minimumFormHeight), Metrics.maximumFormHeight))
            #endif
        }
    }

    @ViewBuilder private func row(_ row: RequestOptionsForm.Row) -> some View {
        switch row {
        case .segmented(_, let choices):
            Picker(selection: selection(among: choices)) {
                ForEach(choices) { Text($0.title).tag($0.id) }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        case .picker(let item, let choices):
            Picker(item.title, selection: selection(among: choices)) {
                ForEach(choices) { Text(RequestOptionsForm.label(of: $0)).tag($0.id) }
            }
            .disabled(!item.isEnabled)
        case .check(let item):
            check(item)
        }
    }

    /// The choice made among `choices`, which choosing another makes.
    private func selection(among choices: [PlayerMenu.Item]) -> Binding<String> {
        Binding {
            RequestOptionsForm.chosen(among: choices)?.id ?? ""
        } set: { id in
            if let choice = choices.first(where: { $0.id == id }) { options.choose(choice) }
        }
    }

    @ViewBuilder private func check(_ item: PlayerMenu.Item) -> some View {
        #if os(macOS)
        Toggle(isOn: Binding { item.isChecked } set: { _ in options.choose(item) }) {
            label(of: item)
        }
        .toggleStyle(.checkbox)
        .disabled(!item.isEnabled)
        #else
        Button {
            options.choose(item)
        } label: {
            HStack {
                label(of: item)
                Spacer()
                if item.isChecked {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .fontWeight(.semibold)
                }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .disabled(!item.isEnabled)
        .accessibilityAddTraits(item.isChecked ? .isSelected : [])
        #endif
    }

    private func label(of item: PlayerMenu.Item) -> some View {
        VStack(alignment: .leading, spacing: Metrics.detailSpacing) {
            Text(item.title)
            if let detail = item.detail {
                Text(detail)
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var requestButton: some View {
        let button = options.requestButton
        return Button {
            options.choose(button)
        } label: {
            Text(button.title)
                .frame(maxWidth: Metrics.requestButtonMaxWidth)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!button.isEnabled)
        .keyboardShortcut(.defaultAction)
    }

    /// How tall it would like to be in a popover on iPad: its rows, its bar and Request, within bounds.
    private var idealHeight: CGFloat {
        let rows = form.sections.isEmpty ? Metrics.confirmationHeight : formHeight
        return min(max(rows + Metrics.chromeHeight, Metrics.minimumFormHeight), Metrics.maximumFormHeight + Metrics.chromeHeight)
    }
}

extension RequestOptionsView {
    /// About how tall it is with `options`' choices, before it's laid out, which says which way its
    /// popover opens (`RequestOptionsPopover`): its rows, their sections' headers and the room between
    /// them, within the bounds its rows scroll past, and what's around them.
    static func estimatedHeight(of options: MovieRequestOptionsViewModel) -> CGFloat {
        let form = RequestOptionsForm(options.menu)
        guard !form.sections.isEmpty else { return Metrics.confirmationHeight }
        var rows = Metrics.estimatedFormPadding
        for section in form.sections {
            if section.header != nil { rows += Metrics.estimatedHeaderHeight }
            rows += CGFloat(section.rows.count) * Metrics.estimatedRowHeight + Metrics.estimatedSectionSpacing
        }
        return min(max(rows, Metrics.minimumFormHeight), Metrics.maximumFormHeight) + Metrics.chromeHeight + Metrics.popoverEdges
    }

    struct Metrics {
        static var width: CGFloat {
            #if os(macOS)
            340
            #else
            400
            #endif
        }
        static let padding: CGFloat = 16
        static let detailSpacing: CGFloat = 2
        static let confirmationSpacing: CGFloat = 6
        /// How tall a sheet with nothing to choose is on iPhone.
        static let confirmationHeight: CGFloat = 200
        static let minimumFormHeight: CGFloat = 120
        /// The most the rows take before they scroll, as a long show's seasons do.
        static let maximumFormHeight: CGFloat = 460
        /// What a popover adds to its rows: on a Mac its heading, Cancel and Request, on iPad its bar
        /// and Request (a guess, unchecked on one).
        static var chromeHeight: CGFloat {
            #if os(macOS)
            100
            #else
            130
            #endif
        }
        /// What the popover adds around all that, its arrow and edges, and what the estimate misses
        /// (measured, for a movie's version and advanced choices): on a Mac its popover was 371 points
        /// tall with its arrow, its estimate without this 328; on an iPad 502½ and its arrow 23 more,
        /// its estimate 438.
        static var popoverEdges: CGFloat {
            #if os(macOS)
            43
            #else
            88
            #endif
        }
        /// A row's height, a section header's, the room between sections and around them, in a grouped
        /// form, to estimate its height by.
        static var estimatedRowHeight: CGFloat {
            #if os(macOS)
            32
            #else
            44
            #endif
        }
        static var estimatedHeaderHeight: CGFloat {
            #if os(macOS)
            24
            #else
            36
            #endif
        }
        static var estimatedSectionSpacing: CGFloat {
            #if os(macOS)
            16
            #else
            20
            #endif
        }
        static var estimatedFormPadding: CGFloat {
            #if os(macOS)
            20
            #else
            20
            #endif
        }
        static var requestButtonMaxWidth: CGFloat? {
            #if os(macOS)
            nil
            #else
            .infinity
            #endif
        }
    }
}
