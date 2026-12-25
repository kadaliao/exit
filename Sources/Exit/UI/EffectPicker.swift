import SwiftUI

/// One "what plays when…" row: a live preview of the current choice that opens a visual chooser.
struct EffectAssignmentRow: View {
    let event: WindowEvent
    @ObservedObject var settings = Settings.shared
    @ObservedObject var library = EffectLibrary.shared
    @State private var choosing = false

    var body: some View {
        let current = settings.assignment(for: event)
        LabeledContent {
            Button { choosing = true } label: {
                HStack(spacing: 10) {
                    AssignmentArt(assignment: current)
                        .frame(width: 84, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.title(current)).foregroundStyle(.primary)
                        Text(Self.subtitle(current, for: event)).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(width: 210, alignment: .leading)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(T("Choose with previews", "看着预览来选"))
            .popover(isPresented: $choosing, arrowEdge: .leading) {
                EffectChooser(event: event) { choosing = false }
            }
        } label: {
            Label(event.title, systemImage: event.symbol)
        }
    }

    static func title(_ a: Assignment) -> String {
        switch a {
        case .off: T("Off", "关闭")
        case .random: T("Shuffle", "随机")
        case .effect(let id): EffectLibrary.shared.effect(id: id)?.meta.displayName ?? id
        case .combo: T("Combination", "组合")
        }
    }

    static func subtitle(_ a: Assignment, for event: WindowEvent) -> String {
        switch a {
        case .off: T("Nothing plays.", "不播放特效。")
        case .random: T("A different effect each time.", "每次随机换一个特效。")
        case .effect(let id): EffectLibrary.shared.effect(id: id)?.meta.displayDescription ?? ""
        case .combo: comboSubtitle(for: event)
        }
    }

    private static func comboSubtitle(for event: WindowEvent) -> String {
        let combo = Settings.shared.combo(for: event)
        let ready = Set(EffectLibrary.shared.readyEffects(for: event).map(\.id))
        let n = combo.effects.filter(ready.contains).count
        switch (n, combo.order) {
        case (0, _): return T("No effects picked, so it shuffles all of them. Click to pick.", "还没有可用的特效，先按“随机”播放。点击挑选。")
        case (1, _): return T("1 effect picked.", "挑了 1 个特效。")
        case (_, .random): return T("One of \(n) picked effects each time.", "每次从挑选的 \(n) 个特效里随机播一个。")
        case (_, .sequence): return T("\(n) picked effects, taking turns.", "挑选的 \(n) 个特效按顺序轮流播放。")
        }
    }
}

/// Popover grid of every effect for an event, each one playing on a loop.
struct EffectChooser: View {
    let event: WindowEvent
    var done: () -> Void
    @ObservedObject var settings = Settings.shared
    @ObservedObject var library = EffectLibrary.shared
    /// The choice to go back to when the combination is clicked off again.
    @State private var previous = Assignment.random

    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 210), spacing: 12)]

    var body: some View {
        let current = settings.assignment(for: event)
        let effects = library.effects.filter { $0.isReady && $0.meta.events.contains(event) }
        let shuffled = effects.filter { !settings.shuffleExcluded.contains($0.id) }.count
        let combining = current == .combo
        let combo = settings.combo(for: event)
        let picked = combo.effects.filter { id in effects.contains { $0.id == id } }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label(event.title, systemImage: event.symbol).font(.headline)
                Spacer()
                Text(T("Hover to replay · ▶ plays it on your screen", "悬停可重播 · ▶ 在屏幕上实际播放"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if combining { comboBar(combo.order) }
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ChoiceTile(selected: current == .off, title: T("Off", "关闭"),
                               subtitle: T("Nothing plays.", "不播放特效。"),
                               art: { SymbolArt(symbol: "nosign", muted: true) },
                               action: { pick(.off) })
                    ChoiceTile(selected: current == .random, title: T("Shuffle", "随机"),
                               subtitle: T("A different one of \(shuffled) effects each time. Pick which in Effects.",
                                           "每次从 \(shuffled) 个特效里随机挑一个，可在“特效”页调整。"),
                               art: { SymbolArt(symbol: "shuffle", muted: false) },
                               action: { pick(.random) })
                    ChoiceTile(selected: combining, title: T("Combination", "组合"),
                               subtitle: combining
                                   ? T("\(picked.count) picked. Click again to go back to one choice.", "已挑 \(picked.count) 个。再点一下回到单选。")
                                   : T("Pick a few and play only those, shuffled or in order.", "挑几个特效，只播放这几个，随机或按顺序。"),
                               art: { SymbolArt(symbol: "square.stack", muted: false) },
                               action: toggleCombo)
                    ForEach(effects) { e in
                        let place = combining ? picked.firstIndex(of: e.id) : nil
                        EffectTile(effect: e, event: event, selected: place != nil || current == .effect(e.id),
                                   number: combo.order == .sequence ? place.map { $0 + 1 } : nil) {
                            if combining { toggleInCombo(e.id) } else { pick(.effect(e.id)) }
                        }
                    }
                }
                .padding(2)
            }
        }
        .padding(14)
        .frame(width: 610, height: 540)
    }

    private func pick(_ a: Assignment) {
        settings.assignments[event] = a
        done()
    }

    // MARK: Combination: clicks add and remove effects, and the popover stays open

    private func comboBar(_ order: Combo.Order) -> some View {
        HStack(spacing: 10) {
            Picker(T("Order", "顺序"), selection: Binding(get: { order }, set: { settings.combos[event, default: Combo()].order = $0 })) {
                Text(T("Shuffle", "随机")).tag(Combo.Order.random)
                Text(T("In order", "按顺序")).tag(Combo.Order.sequence)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            Text(order == .random
                ? T("Click effects to add or remove them.", "点击特效加入或移出组合。")
                : T("Click effects to add or remove them. They play in the order you click.", "点击特效加入或移出组合，按点选的先后轮流播放。"))
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(T("Done", "完成"), action: done)
        }
    }

    private func toggleCombo() {
        let current = settings.assignment(for: event)
        if current == .combo {
            settings.assignments[event] = previous
        } else {
            previous = current
            settings.assignments[event] = .combo
        }
    }

    private func toggleInCombo(_ id: String) {
        var combo = settings.combo(for: event)
        if let i = combo.effects.firstIndex(of: id) { combo.effects.remove(at: i) } else { combo.effects.append(id) }
        settings.combos[event] = combo
    }
}

private struct EffectTile: View {
    @ObservedObject var effect: Effect
    let event: WindowEvent
    let selected: Bool
    /// Its turn in a combination that plays in order.
    var number: Int?
    let action: () -> Void
    @State private var hovering = false
    @State private var replay = 0

    var body: some View {
        ChoiceTile(selected: selected, number: number, hovering: hovering, title: effect.meta.displayName,
                   subtitle: effect.meta.displayDescription ?? "",
                   art: {
                       ZStack(alignment: .bottomTrailing) {
                           EffectThumbnail(effect: effect, replay: replay)
                           if hovering {
                               Button { ExitEngine.shared.preview(effect, event: event) } label: {
                                   Image(systemName: "play.fill").font(.system(size: 11, weight: .bold))
                                       .foregroundStyle(.white).frame(width: 24, height: 24)
                                       .background(Circle().fill(.black.opacity(0.45)))
                               }
                               .buttonStyle(.plain)
                               .padding(6)
                               .help(T("Play on screen", "在屏幕上播放"))
                           }
                       }
                   },
                   action: action)
            .onHover { h in
                hovering = h
                if h { replay += 1 }
            }
    }
}

private struct ChoiceTile<Art: View>: View {
    let selected: Bool
    var number: Int?
    var hovering = false
    let title: String
    let subtitle: String
    @ViewBuilder let art: () -> Art
    let action: () -> Void
    @State private var ownHover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            art()
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2.5 : 1))
            HStack(spacing: 4) {
                Text(title).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if let number {
                    Text("\(number)").font(.caption.bold()).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.accentColor))
                } else if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                }
            }
            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10).fill(
            selected ? Color.accentColor.opacity(0.12) : (hovering || ownHover) ? Color.primary.opacity(0.06) : .clear))
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture(perform: action)
        .onHover { ownHover = $0 }
    }
}

/// Preview art for the current choice.
struct AssignmentArt: View {
    let assignment: Assignment

    var body: some View {
        switch assignment {
        case .off: SymbolArt(symbol: "nosign", muted: true)
        case .random: SymbolArt(symbol: "shuffle", muted: false)
        case .effect(let id):
            if let e = EffectLibrary.shared.effect(id: id), e.isReady {
                EffectThumbnail(effect: e)
            } else {
                SymbolArt(symbol: "questionmark", muted: true)
            }
        case .combo: SymbolArt(symbol: "square.stack", muted: false)
        }
    }
}

/// The thumbnail backdrop with a symbol on it, for "Off", "Shuffle" and "Combination".
struct SymbolArt: View {
    let symbol: String
    let muted: Bool

    var body: some View {
        ZStack {
            if muted {
                Color.primary.opacity(0.06)
            } else {
                LinearGradient(colors: [Color(red: 0.24, green: 0.36, blue: 0.55), Color(red: 0.47, green: 0.32, blue: 0.52)],
                               startPoint: .bottomLeading, endPoint: .topTrailing)
            }
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(muted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white.opacity(0.92)))
        }
    }
}
