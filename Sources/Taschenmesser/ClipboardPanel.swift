import AppKit
import ImageIO
import Observation
import TaschenmesserCore
import SwiftUI

final class ClipboardPanel: NSPanel, NSWindowDelegate {
    private let manager: ClipboardManager
    private let model: ClipboardModel
    var pasteOnReturn = false

    init(manager: ClipboardManager) {
        self.manager = manager
        model = ClipboardModel(history: manager.history)
        super.init(contentRect: CGRect(x: 0, y: 0, width: 420, height: 460),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        title = "Clipboard History"
        delegate = self
        model.onChoose = { [weak self] in self?.choose($0, paste: nil, plainText: false) }
    }

    override var canBecomeKey: Bool { true }

    func toggle() { isVisible ? hide() : show() }

    func refresh() { if isVisible { model.reload() } }

    private func show() {
        manager.cancelPaste()
        model.query = ""
        model.reload()
        model.selection = 0
        let glass = NSGlassEffectView()
        glass.cornerRadius = 20
        glass.wantsLayer = true
        glass.layer?.cornerRadius = glass.cornerRadius
        glass.layer?.masksToBounds = true
        glass.contentView = NSHostingView(rootView: ClipboardView(model: model))
        contentView = glass

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(mouse) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            let x = min(max(mouse.x, area.minX + 8), area.maxX - frame.width - 8)
            let y = min(max(mouse.y - frame.height, area.minY + 8), area.maxY - frame.height - 8)
            setFrameOrigin(CGPoint(x: x, y: y))
        }
        makeKeyAndOrderFront(nil)
    }

    private func hide() {
        orderOut(nil)
        contentView = nil
    }

    func windowDidResignKey(_ notification: Notification) { if isVisible { hide() } }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, handle(event) { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handle(event) || super.performKeyEquivalent(with: event)
    }

    private func handle(_ event: NSEvent) -> Bool {
        if (firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        switch (Int(event.keyCode), modifiers) {
        case (53, []):
            hide()
        case (125, []): model.move(1)
        case (126, []): model.move(-1)
        case (36, _), (76, _):
            guard let clip = model.selected else { return true }
            choose(clip, paste: modifiers.contains(.option) ? !pasteOnReturn : nil, plainText: modifiers.contains(.shift))
        case (51, .option):
            if let clip = model.selected {
                manager.history.delete(clip.id)
                model.reload()
            }
        case (_, .option) where event.charactersIgnoringModifiers?.lowercased() == "p":
            if let clip = model.selected {
                manager.history.togglePin(clip.id)
                model.reload(selecting: clip.id)
            }
        case (_, .command):
            guard let digit = event.charactersIgnoringModifiers.flatMap(Int.init), (1...9).contains(digit) else { return false }
            if model.items.indices.contains(digit - 1) { choose(model.items[digit - 1], paste: nil, plainText: false) }
        default:
            return false
        }
        return true
    }

    private func choose(_ clip: ClipItem, paste: Bool?, plainText: Bool) {
        hide()
        manager.copy(clip, plainText: plainText)
        if paste ?? pasteOnReturn { manager.pressPaste() }
    }
}

@Observable
final class ClipboardModel {
    var query = ""
    var selection = 0
    private(set) var items: [ClipItem] = []
    @ObservationIgnored var onChoose: (ClipItem) -> Void = { _ in }
    private let history: ClipboardHistory

    init(history: ClipboardHistory) { self.history = history }

    var selected: ClipItem? { items.indices.contains(selection) ? items[selection] : nil }

    func reload(selecting id: UUID? = nil) {
        items = history.search(query)
        if let id, let index = items.firstIndex(where: { $0.id == id }) { selection = index }
        selection = max(0, min(selection, items.count - 1))
    }

    func move(_ offset: Int) {
        guard !items.isEmpty else { return }
        selection = (selection + offset + items.count) % items.count
    }
}

private struct ClipboardView: View {
    @Bindable var model: ClipboardModel
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search clipboard", text: $model.query)
                    .textFieldStyle(.plain)
                    .focused($isSearching)
                    .onChange(of: model.query) {
                        model.selection = 0
                        model.reload()
                    }
            }
            .padding(14)
            Divider()
            if model.items.isEmpty {
                Text(model.query.isEmpty ? "Nothing copied yet" : "No matches")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                list
            }
            Divider()
            Text("↩ copy   ⌥↩ paste   ⇧ as plain text   ⌥P pin   ⌥⌫ delete")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(10)
        }
        .frame(width: 420, height: 460)
        .onAppear { isSearching = true }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, clip in
                        ClipRow(clip: clip, number: index + 1, isSelected: index == model.selection)
                            .contentShape(.rect)
                            .onTapGesture { model.onChoose(clip) }
                    }
                }
                .padding(8)
            }
            .onChange(of: model.selection) { _, index in
                if model.items.indices.contains(index) { proxy.scrollTo(model.items[index].id) }
            }
        }
    }
}

private struct ClipRow: View {
    let clip: ClipItem
    let number: Int
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            if clip.isPinned { Image(systemName: "pin.fill").font(.caption) }
            switch clip.kind {
            case .image:
                if let image = Thumbnails.image(for: clip) {
                    Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 260, maxHeight: 60, alignment: .leading)
                } else {
                    Label("Image", systemImage: "photo")
                }
            case .files:
                Label(clip.title, systemImage: "doc").lineLimit(1).truncationMode(.middle)
            case .text:
                Text(clip.title).lineLimit(1)
            }
            Spacer(minLength: 8)
            if number <= 9 {
                Text("⌘\(number)").font(.caption).foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.tertiary))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .background(isSelected ? Color.accentColor : .clear, in: .rect(cornerRadius: 12))
        .help(clip.source.map { "Copied from \($0)" } ?? "")
    }
}

private enum Thumbnails {
    private static let cache = NSCache<NSUUID, NSImage>()

    static func image(for clip: ClipItem) -> NSImage? {
        if let cached = cache.object(forKey: clip.id as NSUUID) { return cached }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 520]
        guard let data = clip.imageData, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = NSImage(cgImage: thumbnail, size: CGSize(width: thumbnail.width / 2, height: thumbnail.height / 2))
        cache.setObject(image, forKey: clip.id as NSUUID)
        return image
    }
}
