// Mods: the load order with a switch per mod, reordering (drag in edit mode on the iPad, drag on the Mac), swipe to remove,
// details. The last mod in the list wins a file conflict.
import SwiftUI
import ModManagerCore

struct ModsView: View {
    @EnvironmentObject private var model: LauncherModel
    @EnvironmentObject private var focus: FocusStore
    #if os(iOS)
    @State private var editMode: EditMode = .inactive
    #endif

    var body: some View {
        ScrollViewReader { scroller in
            List {
                #if os(iOS)
                GameSettingsSection()
                #endif
                Section {
                    if model.mods.isEmpty {
                        Text("No mods yet. Mods are kept apart from the game files: nothing is overwritten, and switching one off puts everything back.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(model.mods.enumerated()), id: \.element.id) { index, mod in
                        ModRow(mod: mod, index: index, count: model.mods.count)
                    }
                    .onMove { source, destination in model.moveOffsets(source, toOffset: destination) }
                } footer: {
                    if !model.mods.isEmpty {
                        Text("Mods are loaded from the top down: when two mods change the same file, the one lower in the list wins.")
                    }
                }
                Section {
                    NavigationLink(value: Screen.add) { Label("Add Mod", systemImage: "plus.circle.fill") }
                        .padFocus("mods.add", inList: true)
                }
            }
            .launcherListStyle()
            .scrollContentBackground(.hidden)
            .readableColumn()
            #if os(iOS)
            .environment(\.editMode, $editMode)
            #endif
            .onChange(of: focus.focusedID) { _, id in
                guard let id else { return }
                withAnimation { scroller.scrollTo(id, anchor: .center) }
            }
        }
        .launcherScreen("Mods") {
            #if os(iOS)
            if !model.mods.isEmpty { EditButton() }
            #endif
        }
    }
}

struct ModRow: View {
    @EnvironmentObject private var model: LauncherModel
    let mod: InstalledMod
    let index: Int
    let count: Int

    var body: some View {
        let conflicts = model.conflictCount(of: mod.id)
        HStack(spacing: 12) {
            Text("\(index + 1)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 22, alignment: .trailing)
            Button { model.push(.details(mod.id)) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(mod.name).font(.headline).lineLimit(1)
                        if let version = mod.version, !version.isEmpty {
                            Text(version).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text("\(Format.bytes(mod.sizeBytes)) · \(Format.count(mod.fileCount, "file"))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if conflicts > 0 && mod.enabled {
                Label(Format.count(conflicts, "conflict"), systemImage: "arrow.triangle.merge")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Toggle(mod.name, isOn: model.binding(for: mod)).labelsHidden().toggleStyle(.switch)
        }
        .opacity(mod.enabled ? 1 : 0.6)
        .padFocus("mod:\(mod.id)", inList: true)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { model.removalCandidate = mod.id } label: { Label("Remove", systemImage: "trash") }
        }
        .contextMenu {
            Button(mod.enabled ? "Switch Off" : "Switch On") { model.toggle(mod.id) }
            Button("Details") { model.push(.details(mod.id)) }
            Divider()
            Button("Move Up") { model.move(mod.id, by: -1) }.disabled(index == 0)
            Button("Move Down") { model.move(mod.id, by: 1) }.disabled(index == count - 1)
            Divider()
            Button("Remove…", role: .destructive) { model.removalCandidate = mod.id }
        }
    }
}

#if os(iOS)
/// Settings of the app itself rather than mods: the touch controls add-on (Frameworks/libxrtouch.dylib, loaded by the engine in
/// xr_touch_loader.cpp), the render scale (applied by the engine) and the add-on's fps counter. Same NSUserDefaults keys as the
/// add-on's in-game editor, so both show the same values; changes apply at the next Play.
struct GameSettingsSection: View {
    @AppStorage("anomaly.addon.touch") private var touch = true
    @AppStorage("anomaly.video.renderScale") private var scale: Double = 0
    @AppStorage("anomaly.video.fps") private var fps = false
    private let hasTouch = FileManager.default.fileExists(
        atPath: (Bundle.main.privateFrameworksPath ?? "") + "/libxrtouch.dylib")

    var body: some View {
        Section {
            if hasTouch {
                Toggle(isOn: $touch) { Label("Touch Controls", systemImage: "hand.tap") }
                Toggle(isOn: $fps) { Label("FPS Counter", systemImage: "speedometer") }
                    .disabled(!touch)
            }
            Picker(selection: Binding(get: { (scale * 20).rounded() / 20 }, set: { scale = $0 })) {
                Text("Auto").tag(0.0)
                ForEach(Array(stride(from: 35, through: 100, by: 5)), id: \.self) { percent in
                    Text("\(percent)%").tag(Double(percent) / 100)
                }
            } label: {
                Label("Resolution", systemImage: "aspectratio")
            }
        } header: {
            Text("Game Settings")
        } footer: {
            Text("Resolution is how sharp the 3D world is drawn: higher looks better but costs fps. Auto uses the game's own setting. The touch controls' ⚙ editor has the same settings in game.")
        }
    }
}
#endif
