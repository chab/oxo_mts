import AppKit
import SwiftUI

struct MtsTableView: View {
    @Bindable var store: MtsStore

    private typealias L = MtsL.Table

    var body: some View {
        let scene = store.activeScene
        ZStack(alignment: .topLeading) {
            // Panel background + subtle border
            RoundedRectangle(cornerRadius: 4)
                .fill(MtsTheme.panelBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(MtsTheme.panelBorder, lineWidth: 1)
                )

            // Alternating subtle tint on black-key columns
            ForEach(0..<12, id: \.self) { pc in
                if MtsStore.noteIsBlack[pc] {
                    Rectangle()
                        .fill(MtsTheme.blackColTint)
                        .frame(width: L.colWidth, height: L.panel.h - 2)
                        .offset(x: L.labelWidth + CGFloat(pc) * L.colWidth, y: 1)
                }
            }

            // Vertical column dividers
            ForEach(0..<12, id: \.self) { pc in
                Rectangle()
                    .fill(MtsTheme.gridLine)
                    .frame(width: 1, height: L.panel.h - 2)
                    .offset(x: L.labelWidth + CGFloat(pc) * L.colWidth, y: 1)
            }

            // Horizontal row dividers
            ForEach([L.headerHeight,
                     L.headerHeight + L.knobRowHeight,
                     L.headerHeight + L.knobRowHeight * 2,
                     L.headerHeight + L.knobRowHeight * 3,
                     L.headerHeight + L.knobRowHeight * 3 + L.playRowHeight], id: \.self) { y in
                Rectangle()
                    .fill(MtsTheme.gridLine)
                    .frame(width: L.panel.w - 2, height: 1)
                    .offset(x: 1, y: y)
            }

            // Top-left header cell: Rotate Left / Right
            rotateControls
                .frame(width: L.labelWidth, height: L.headerHeight)

            // 12-key piano header
            ForEach(0..<12, id: \.self) { pc in
                pianoKeyHeader(pc: pc, tuning: scene.notes[pc])
                    .frame(width: L.colWidth, height: L.headerHeight)
                    .offset(x: L.labelWidth + CGFloat(pc) * L.colWidth, y: 0)
            }

            // Row labels (order: Octave, Coarse, Fine, Play)
            rowLabel(title: "OCTAVE", subtitle: "-2..+2")
                .frame(width: L.labelWidth, height: L.knobRowHeight)
                .offset(x: 0, y: L.headerHeight)

            rowLabel(title: "COARSE", subtitle: "-12..+12")
                .frame(width: L.labelWidth, height: L.knobRowHeight)
                .offset(x: 0, y: L.headerHeight + L.knobRowHeight)

            rowLabel(title: "FINE", subtitle: "-100..+100")
                .frame(width: L.labelWidth, height: L.knobRowHeight)
                .offset(x: 0, y: L.headerHeight + L.knobRowHeight * 2)

            rowLabel(title: "PLAY", subtitle: "YES/NO/L/R")
                .frame(width: L.labelWidth, height: L.playRowHeight)
                .offset(x: 0, y: L.headerHeight + L.knobRowHeight * 3)

            Button { store.toggleAllNoteSlides() } label: {
                rowLabel(title: "SLIDE", subtitle: "TO NEXT")
                    .contentShape(Rectangle())
            }
            .buttonStyle(MtsInstantButtonStyle())
            .frame(width: L.labelWidth, height: L.slideRowHeight)
            .offset(x: 0, y: L.headerHeight + L.knobRowHeight * 3 + L.playRowHeight)

            // 12 note columns x 4 rows
            ForEach(0..<12, id: \.self) { pc in
                let tuning = scene.notes[pc]
                let dimmed = tuning.play != .yes
                let colX = L.labelWidth + CGFloat(pc) * L.colWidth

                // Row 1: OCTAVE
                knobCell(
                    value: Binding(
                        get: { store.activeScene.notes[pc].octave },
                        set: { store.setNoteOctave(pc, $0) }
                    ),
                    row: .octave,
                    range: -2...2,
                    dimmed: dimmed,
                    valueLabel: formatKnobValue(tuning.octave),
                    onHover: {
                        store.showReadout("\(MtsStore.noteNames[pc]) OCTAVE",
                                          MtsStore.formatSigned(tuning.octave, unit: "oct"))
                    }
                )
                .frame(width: L.colWidth, height: L.knobRowHeight)
                .offset(x: colX, y: L.headerHeight)

                // Row 2: COARSE
                knobCell(
                    value: Binding(
                        get: { store.activeScene.notes[pc].coarse },
                        set: { store.setNoteCoarse(pc, $0) }
                    ),
                    row: .coarse,
                    range: -12...12,
                    dimmed: dimmed,
                    valueLabel: formatKnobValue(tuning.coarse),
                    onHover: {
                        store.showReadout("\(MtsStore.noteNames[pc]) COARSE",
                                          MtsStore.formatSigned(tuning.coarse, unit: "st"))
                    }
                )
                .frame(width: L.colWidth, height: L.knobRowHeight)
                .offset(x: colX, y: L.headerHeight + L.knobRowHeight)

                // Row 3: FINE
                knobCell(
                    value: Binding(
                        get: { store.activeScene.notes[pc].fine },
                        set: { store.setNoteFine(pc, $0) }
                    ),
                    row: .fine,
                    range: -100...100,
                    dimmed: dimmed,
                    valueLabel: formatKnobValue(tuning.fine),
                    onHover: {
                        store.showReadout("\(MtsStore.noteNames[pc]) FINE",
                                          MtsStore.formatSigned(tuning.fine, unit: "ct"))
                    }
                )
                .frame(width: L.colWidth, height: L.knobRowHeight)
                .offset(x: colX, y: L.headerHeight + L.knobRowHeight * 2)

                // Row 4: PLAY
                playCell(pc: pc, mode: tuning.play)
                    .frame(width: L.colWidth, height: L.playRowHeight)
                    .offset(x: colX, y: L.headerHeight + L.knobRowHeight * 3)

                // Row 5: SLIDE
                slideCell(pc: pc, enabled: tuning.slide, muted: tuning.play == .no)
                    .frame(width: L.colWidth, height: L.slideRowHeight)
                    .offset(x: colX, y: L.headerHeight + L.knobRowHeight * 3 + L.playRowHeight)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    // MARK: - Subviews

    private var rotateControls: some View {
        VStack(spacing: 4) {
            Text("ROTATE")
                .font(.system(size: 7.2, weight: .bold))
                .kerning(0.8)
                .foregroundStyle(MtsTheme.muted)
            HStack(spacing: 6) {
                rotateButton(symbol: "chevron.left") {
                    store.rotateActiveSceneLeft()
                }
                rotateButton(symbol: "chevron.right") {
                    store.rotateActiveSceneRight()
                }
            }
        }
    }

    private func rotateButton(symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(MtsTheme.topBarText)
                .frame(width: 26, height: 19)
                .background(MtsTheme.buttonBg)
                .overlay(RoundedRectangle(cornerRadius: 2.5).strokeBorder(MtsTheme.panelBorder, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 2.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(MtsInstantButtonStyle())
    }

    private func pianoKeyHeader(pc: Int, tuning: MtsNoteTuning) -> some View {
        let isBlack = MtsStore.noteIsBlack[pc]
        let midiActive = (store.midiPitchClassMask & (1 << UInt32(pc))) != 0
        let muted = tuning.play == .no
        return ZStack(alignment: .bottom) {
            if isBlack {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(midiActive ? MtsTheme.accent.opacity(0.35) : MtsTheme.blackKeyBg)
                        .overlay(
                            Rectangle()
                                .strokeBorder(
                                    midiActive ? MtsTheme.accent : MtsTheme.panelBorder,
                                    lineWidth: 1
                                )
                        )
                        .frame(width: L.colWidth - 10, height: 29)
                        .clipShape(
                            UnevenRoundedRectangle(
                                topLeadingRadius: 0,
                                bottomLeadingRadius: 3,
                                bottomTrailingRadius: 3,
                                topTrailingRadius: 0
                            )
                        )
                    Spacer(minLength: 0)
                }
                .padding(.top, 1)
            } else {
                Rectangle()
                    .fill(midiActive ? MtsTheme.accent.opacity(0.28) : MtsTheme.whiteKeyBg)
                    .padding(.horizontal, 1)
                    .padding(.top, 1)
                    .padding(.bottom, 1)
            }

            if midiActive {
                VStack {
                    Rectangle()
                        .fill(MtsTheme.accent)
                        .frame(height: 2)
                        .padding(.horizontal, isBlack ? 6 : 2)
                    Spacer()
                }
                .padding(.top, 1)
            }

            Text(MtsStore.noteNames[pc])
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(
                    midiActive
                        ? MtsTheme.accent
                        : (isBlack ? MtsTheme.blackKeyText : MtsTheme.whiteKeyText)
                )
                .opacity(muted ? 0.35 : 1.0)
                .padding(.bottom, 4)
        }
    }

    private func rowLabel(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 9.5, weight: .bold))
                .kerning(0.8)
                .foregroundStyle(MtsTheme.textLight)
            Text(subtitle)
                .font(.system(size: 7.2, weight: .medium))
                .foregroundStyle(MtsTheme.muted)
        }
        .padding(.leading, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func knobCell(value: Binding<Int>,
                          row: MtsStore.MtsKnobRow,
                          range: ClosedRange<Int>,
                          dimmed: Bool,
                          valueLabel: String,
                          onHover: @escaping () -> Void) -> some View {
        let nonZero = value.wrappedValue != 0
        return VStack(spacing: 3) {
            MtsMiniKnob(
                value: value,
                range: range,
                defaultValue: 0,
                dimmed: dimmed,
                onInteractionBegan: { store.beginUndoableEdit() },
                onHoverReadout: onHover,
                onOptionDragStart: { store.beginOptionRowDrag(row) },
                onOptionDragDelta: { store.applyOptionRowDragDelta(row, delta: $0) },
                onOptionWheelDelta: { store.applyOptionRowWheelDelta(row, delta: $0) },
                onOptionDoubleTap: { store.resetRow(row) }
            )
            .frame(width: L.miniKnobSize, height: L.miniKnobSize)

            Text(valueLabel)
                .font(.system(size: 8.2, weight: nonZero ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(nonZero ? MtsTheme.miniKnobDial : MtsTheme.muted.opacity(0.45))
                .opacity(dimmed ? 0.35 : 1.0)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func formatKnobValue(_ v: Int) -> String {
        if v == 0 { return "0" }
        return v > 0 ? "+\(v)" : "\(v)"
    }

    private func playCell(pc: Int, mode: MtsPlayMode) -> some View {
        let tint: Color = {
            switch mode {
            case .yes: return MtsTheme.playYes
            case .no: return MtsTheme.playNo
            case .left, .right: return MtsTheme.playSnap
            }
        }()
        let bg: Color = {
            switch mode {
            case .yes: return MtsTheme.seqButtonBg
            case .no: return MtsTheme.playNo.opacity(0.16)
            case .left, .right: return MtsTheme.playSnap.opacity(0.15)
            }
        }()
        return ZStack {
            Button {
                let mods = NSEvent.modifierFlags
                let backwards = mods.contains(.shift)
                let nextMode = backwards ? mode.previous : mode.next
                if mods.contains(.option) {
                    store.setAllNotesPlay(nextMode)
                } else {
                    store.setNotePlay(pc, nextMode)
                }
            } label: {
                Image(systemName: mode.symbolName)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 24)
                    .background(bg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(tint.opacity(mode == .yes ? 0.25 : 0.55), lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .contentShape(Rectangle())
            }
            .buttonStyle(MtsInstantButtonStyle())
            .onHover { hovering in
                if hovering {
                    store.showReadout("\(MtsStore.noteNames[pc]) PLAY",
                                      store.resolvedPlayDescription(pc: pc, mode: mode))
                }
            }

            MtsRightClickOverlay { _ in
                openPlayMenu(pc: pc, current: mode)
            }
        }
    }

    private func openPlayMenu(pc: Int, current: MtsPlayMode) {
        let anchor = L.playCellRect(pc).cgRect
        let apply: (MtsPlayMode) -> Void = { mode in
            if NSEvent.modifierFlags.contains(.option) {
                store.setAllNotesPlay(mode)
            } else {
                store.setNotePlay(pc, mode)
            }
        }
        let items: [MtsDropdownItem] = [
            MtsDropdownItem(label: "Play (Yes)", active: current == .yes) { apply(.yes) },
            MtsDropdownItem(label: "Mute (No)", active: current == .no) { apply(.no) },
            MtsDropdownItem(label: "Note on Left", active: current == .left) { apply(.left) },
            MtsDropdownItem(label: "Note on Right", active: current == .right) { apply(.right) },
        ]
        store.dropdown = MtsDropdownRequest(items: items, width: 124, anchor: anchor)
    }

    private func slideCell(pc: Int, enabled: Bool, muted: Bool) -> some View {
        Button {
            if NSEvent.modifierFlags.contains(.option) {
                store.setAllNotesSlide(!enabled)
            } else {
                store.setNoteSlide(pc, !enabled)
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .fill(enabled ? MtsTheme.playSnap.opacity(0.22) : MtsTheme.seqButtonBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(
                                enabled ? MtsTheme.playSnap.opacity(0.85) : MtsTheme.panelBorder,
                                lineWidth: 1
                            )
                    )
                    .frame(width: 18, height: 18)

                if enabled {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(MtsTheme.playSnap)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(MtsInstantButtonStyle())
        .opacity(muted && !enabled ? 0.35 : 1.0)
        .onHover { hovering in
            if hovering {
                store.showReadout("\(MtsStore.noteNames[pc]) SLIDE", enabled ? "On" : "Off")
            }
        }
    }
}
