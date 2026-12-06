import SwiftUI
import UIKit

/// A whole session as one word search: a grid hiding the answers to every card, with
/// the cards' clues listed underneath. Drag across a word (or tap its first and last
/// letters) to select it; finding an answer checks its clue off. Found cards count as
/// correct; any left when the player gives up count as missed.
struct WordSearchView: View {
    let game: WordSearchGame
    let onComplete: (Set<UUID>) -> Void

    @AppStorage("enableHaptics") private var enableHaptics: Bool = true

    @State private var found: [String] = []          // words, in the order found
    @State private var selection: [WordSearchPuzzle.Position] = []
    @State private var dragStart: WordSearchPuzzle.Position?
    @State private var tapAnchor: WordSearchPuzzle.Position?
    @State private var gaveUp = false
    @State private var message: String?

    private var puzzle: WordSearchPuzzle { game.puzzle }
    private var allFound: Bool { found.count == game.entries.count }
    private var isFinished: Bool { allFound || gaveUp }

    private static let palette: [Color] = [.blue, .green, .orange, .purple, .pink, .teal, .indigo, .mint, .brown, .cyan]

    var body: some View {
        ZStack {
            GeometryReader { geo in
                // Size cells from the width alone so the grid never shrinks or jumps
                // when the clue list grows (e.g. answers revealed after Give Up).
                let cell = min((geo.size.width - 32) / CGFloat(puzzle.size), 44)
                VStack(spacing: 12) {
                    header
                    grid(cell: cell)
                    clueList
                    footer
                }
            }
            if allFound {
                ConfettiView()
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Header & footer

    private var header: some View {
        VStack(spacing: 4) {
            Text("Found \(found.count) of \(game.entries.count)")
                .font(.headline)
            Text(message ?? (isFinished ? " " : "Find the answer to each clue"))
                .font(.caption)
                .foregroundStyle(message == nil ? Color.secondary : .orange)
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var footer: some View {
        if isFinished {
            VStack(spacing: 10) {
                Text(allFound ? "You found them all!" : "You found \(found.count) of \(game.entries.count).")
                    .font(.subheadline.weight(.semibold))
                Button {
                    onComplete(foundIds)
                } label: {
                    Text("Finish")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.accentColor)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .padding(.horizontal, 40)
            }
            .padding(.bottom, 20)
        } else {
            Button("Give Up") {
                withAnimation(.easeInOut(duration: 0.25)) { gaveUp = true }
                selection = []
                tapAnchor = nil
                message = nil
                if enableHaptics { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
            }
            .buttonStyle(.bordered)
            .padding(.bottom, 20)
        }
    }

    private var foundIds: Set<UUID> {
        Set(game.entries.filter { found.contains($0.word) }.map(\.cardId))
    }

    // MARK: - Clues

    private var clueList: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)],
                      alignment: .leading, spacing: 10) {
                ForEach(game.entries) { entry in
                    clueRow(entry)
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func clueRow(_ entry: WordSearchEntry) -> some View {
        let isFound = found.contains(entry.word)
        let missed = gaveUp && !isFound
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: isFound ? "checkmark.circle.fill" : missed ? "xmark.circle.fill" : "circle")
                .foregroundStyle(isFound ? color(for: entry.word) : missed ? .red : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.clue)
                    .font(.subheadline)
                    .strikethrough(isFound, color: .secondary)
                    .foregroundStyle(isFound ? .secondary : .primary)
                if isFound || missed {
                    Text(entry.answer)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isFound ? color(for: entry.word) : .red)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("wordSearch.clue")
    }

    // MARK: - Grid

    private func grid(cell: CGFloat) -> some View {
        let gridSide = cell * CGFloat(puzzle.size)
        return VStack(spacing: 0) {
            ForEach(0..<puzzle.size, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<puzzle.size, id: \.self) { col in
                        cellView(WordSearchPuzzle.Position(row: row, col: col), size: cell)
                    }
                }
            }
        }
        .frame(width: gridSide, height: gridSide)
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .gesture(selectionGesture(cell: cell))
        .allowsHitTesting(!isFinished)
        .frame(maxWidth: .infinity)
    }

    private func cellView(_ position: WordSearchPuzzle.Position, size: CGFloat) -> some View {
        let letter = String(puzzle.letter(at: position))
        let style = cellStyle(for: position)
        return Text(letter)
            .font(.system(size: size * 0.55, weight: .semibold, design: .rounded))
            .foregroundStyle(style.selected ? Color.white : .primary)
            .frame(width: size, height: size)
            .background {
                if style.selected {
                    Circle().fill(Color.accentColor).padding(size * 0.06)
                } else if let fill = style.fill {
                    Circle().fill(fill.opacity(0.35)).padding(size * 0.06)
                } else if style.missed {
                    Circle().strokeBorder(Color.red, lineWidth: 2).padding(size * 0.08)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(letter)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("wordSearch.cell.\(position.row).\(position.col)")
            .accessibilityAction { handleTap(at: position) }
    }

    private func cellStyle(for position: WordSearchPuzzle.Position) -> (selected: Bool, fill: Color?, missed: Bool) {
        let selected = selection.contains(position) || tapAnchor == position
        let foundWord = found.first { word in
            puzzle.placements.first { $0.word == word }?.cells.contains(position) ?? false
        }
        let missed = gaveUp && puzzle.placements.contains { !found.contains($0.word) && $0.cells.contains(position) }
        return (selected, foundWord.map(color(for:)), missed)
    }

    private func color(for word: String) -> Color {
        let index = game.entries.firstIndex { $0.word == word } ?? 0
        return Self.palette[index % Self.palette.count]
    }

    // MARK: - Selecting

    private func selectionGesture(cell: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = dragStart ?? position(at: value.startLocation, cell: cell)
                if dragStart == nil {
                    dragStart = start
                }
                let current = position(at: value.location, cell: cell)
                if current != start {
                    tapAnchor = nil
                    message = nil
                    selection = puzzle.line(from: start, toward: current)
                }
            }
            .onEnded { value in
                let start = dragStart ?? position(at: value.startLocation, cell: cell)
                let end = position(at: value.location, cell: cell)
                dragStart = nil
                if start == end {
                    handleTap(at: start)
                } else {
                    submit(puzzle.line(from: start, toward: end))
                }
            }
    }

    /// Tap the first letter, then the last: the same selection as a drag, for anyone
    /// who finds dragging awkward (and for VoiceOver).
    private func handleTap(at position: WordSearchPuzzle.Position) {
        guard !isFinished else { return }
        message = nil
        if let anchor = tapAnchor {
            tapAnchor = nil
            if anchor == position {
                selection = []
            } else {
                submit(puzzle.line(from: anchor, toward: position))
            }
        } else {
            tapAnchor = position
            selection = [position]
        }
    }

    private func submit(_ cells: [WordSearchPuzzle.Position]) {
        selection = []
        guard let word = puzzle.word(spelledBy: cells) else {
            withAnimation(.easeInOut(duration: 0.2)) { message = "Not one of the hidden answers" }
            if enableHaptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            return
        }
        guard !found.contains(word) else {
            message = "Already found"
            return
        }
        withAnimation(.easeInOut(duration: 0.25)) { found.append(word) }
        if enableHaptics {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func position(at point: CGPoint, cell: CGFloat) -> WordSearchPuzzle.Position {
        let clamp = { (value: CGFloat) in min(puzzle.size - 1, max(0, Int(value / cell))) }
        return WordSearchPuzzle.Position(row: clamp(point.y), col: clamp(point.x))
    }
}

#Preview {
    let pairs = [("uno", "one"), ("dos", "two"), ("tres", "three"), ("cuatro", "four"),
                 ("cinco", "five"), ("seis", "six"), ("siete", "seven"), ("ocho", "eight")]
    let entries = pairs.map { WordSearchEntry(cardId: UUID(), clue: $0.0, answer: $0.1, word: $0.1.uppercased()) }
    return WordSearchView(
        game: WordSearchGame(puzzle: WordSearchPuzzle.generate(words: entries.map(\.word))!, entries: entries)
    ) { _ in }
}
