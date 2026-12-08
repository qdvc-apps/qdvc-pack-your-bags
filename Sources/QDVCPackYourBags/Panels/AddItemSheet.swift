import PackYourBagsCore
import SwiftUI

/// The Add Items picker: search, filter by category, and click a tile (each with a little
/// 3D picture) to add one. It stays open so several things can be added in one go.
struct AddItemSheet: View {
    @Binding var trip: Trip
    let ui: TripUIState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(TableTheme.storageKey) private var theme: TableTheme = TableTheme.standard
    @State private var query = ""
    @State private var category: ObjectCategory?
    @State private var destination: Location = .unpacked
    @State private var counts: [ObjectKind: Int] = [:]
    @State private var status = "Click something to add it. Return adds the first match."
    @FocusState private var searchFocused: Bool

    private var palette: TableTheme.Palette { theme.palette(dark: colorScheme == .dark) }

    private var kinds: [ObjectKind] {
        ObjectKind.allCases.filter { (category == nil || $0.category == category) && $0.matches(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Add to Trip").font(.title2.weight(.semibold))
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search, e.g. nappies, router, gift", text: $query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onSubmit { if let first = kinds.first { add(first) } }
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(width: 300)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            }
            .padding([.horizontal, .top], 18)
            .padding(.bottom, 10)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip(nil, "All")
                    ForEach(ObjectCategory.allCases, id: \.self) { c in
                        if ObjectKind.allCases.contains(where: { $0.category == c }) { chip(c, c.displayName) }
                    }
                }
                .padding(.horizontal, 18)
            }
            .padding(.bottom, 10)

            Divider()

            ScrollView {
                if kinds.isEmpty {
                    VStack(spacing: 8) {
                        Text("Nothing called “\(query)”.").foregroundStyle(.secondary)
                        Button("Add an Other Item Instead") { add(.other) }
                    }
                    .padding(.top, 60)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 118, maximum: 140), spacing: 10)], spacing: 12) {
                        ForEach(kinds, id: \.self) { kind in
                            KindTile(kind: kind, background: palette.platform, count: counts[kind] ?? 0) { add(kind) }
                        }
                    }
                    .padding(16)
                }
            }

            Divider()

            HStack(spacing: 12) {
                Text(status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Picker("Put in", selection: $destination) {
                    Text("Not packed yet").tag(Location.unpacked)
                    ForEach(trip.travellers) { t in Text("Worn by \(t.name)").tag(Location.worn(t.id)) }
                    ForEach(trip.objects.filter(\.isBag)) { bag in
                        Text(trip.pathText(of: bag.id)).tag(Location.inside(bag.id))
                    }
                }
                .frame(maxWidth: 300)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)
        }
        .frame(width: 800, height: 620)
        .onAppear {
            destination = defaultDestination
            searchFocused = true
        }
    }

    private func chip(_ c: ObjectCategory?, _ title: String) -> some View {
        let on = category == c
        return Button {
            category = c
        } label: {
            Text(title)
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(on ? Theme.accent.opacity(0.9) : Color.secondary.opacity(0.12), in: Capsule())
                .foregroundStyle(on ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    /// The selected bag (or the place of the selected cluster), or the bag open in the packed
    /// view, or Not packed yet.
    private var defaultDestination: Location {
        for candidate in [ui.selection, ui.mode == .packed ? ui.focus : nil].compactMap({ $0 }) {
            if trip.object(candidate)?.isBag == true { return .inside(candidate) }
            if let c = trip.cluster(candidate) { return c.location }
        }
        return .unpacked
    }

    private func add(_ kind: ObjectKind) {
        var target = destination
        var note = ""
        let probe = PackObject(kind: kind)
        var preview = trip
        preview.objects.append(probe)
        if case .notAllowed(let reason) = preview.canPlace(probe.id, at: target) {
            target = .unpacked
            note = " (\(reason))"
        }
        let id = trip.add(kind, at: target)
        ui.selection = id
        counts[kind, default: 0] += 1
        status = "Added \(kind.displayName) to \(trip.locationName(target))\(note)."
    }
}

/// One kind in the picker: a little 3D picture (or its symbol while that's being drawn), its name,
/// and how many were added just now.
struct KindTile: View {
    let kind: ObjectKind
    let background: String
    let count: Int
    var action: () -> Void
    @State private var image: CGImage?
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(Hex.color(background))
                    if let image {
                        Image(decorative: image, scale: 2)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .transition(.opacity)
                    } else {
                        Image(systemName: kind.symbolName)
                            .font(.system(size: 30))
                            .foregroundStyle(Hex.color(Hex.shade(kind.colourHex, 0.7)))
                    }
                }
                .frame(width: 104, height: 96)
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text("\(count)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.accent, in: Capsule())
                            .padding(5)
                    }
                }
                Text(kind.displayName)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(width: 110, height: 30, alignment: .top)
            }
            .padding(6)
            .background(hovering ? Theme.accent.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering ? 1.04 : 1)
        .animation(.spring(duration: 0.2), value: hovering)
        .animation(.easeInOut(duration: 0.2), value: image != nil)
        .onHover { hovering = $0 }
        .help("Add \(kind.displayName.lowercased())")
        .task(id: background) {
            image = await ThumbnailRenderer.shared.thumbnail(for: kind, background: background)
        }
    }
}
