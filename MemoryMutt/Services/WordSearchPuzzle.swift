import Foundation

/// A word-search grid hiding several cards' answers at once. The player sees each
/// card's clue in a list and checks it off by finding its answer. Pure value type;
/// the view only draws it.
struct WordSearchPuzzle: Equatable {

    struct Position: Hashable {
        let row: Int
        let col: Int
    }

    struct Placement: Equatable {
        let word: String
        let cells: [Position]
    }

    static let minSize = 8
    /// Capped so letters stay large enough to read and drag across on a phone.
    static let maxSize = 10
    static let maxWords = 10

    /// Words run right, down, and along both forward diagonals. Selections are accepted
    /// in either direction, so dragging a word backwards still finds it.
    static let directions: [(dr: Int, dc: Int)] = [(0, 1), (1, 0), (1, 1), (-1, 1)]

    let size: Int
    let grid: [[Character]]
    /// One placement per word that fit, in the order the words were given.
    let placements: [Placement]

    func letter(at position: Position) -> Character {
        grid[position.row][position.col]
    }

    // MARK: - Answers → searchable words

    /// The letters a card's answer is hidden as, or "" when it can't sensibly be hidden.
    ///
    /// Starter-deck answers carry notes and alternatives — "the (masc.)", "his / her" —
    /// so parentheticals are dropped and only the first alternative is used. Accents are
    /// folded so the grid stays A–Z for Latin text. An answer too long for the grid is
    /// hidden by its longest word, if that fits.
    static func searchableForm(of answer: String) -> String {
        var text = answer.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        if let first = text.split(separator: "/").first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            text = String(first)
        }
        text = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .uppercased()

        let letters = text.filter(\.isLetter)
        if letters.count <= maxSize {
            return letters.count >= 2 ? letters : ""
        }
        let longestWord = text
            .split(whereSeparator: { !$0.isLetter })
            .map(String.init)
            .max(by: { $0.count < $1.count }) ?? ""
        return (2...maxSize).contains(longestWord.count) ? longestWord : ""
    }

    // MARK: - Generation

    /// Build a puzzle hiding as many of `words` as fit (longest placed first, so the
    /// hard ones get room). Words that are empty, too long or repeated are skipped;
    /// check `placements` for what made it in. Returns nil if nothing could be hidden.
    static func generate<R: RandomNumberGenerator>(words: [String], using rng: inout R) -> WordSearchPuzzle? {
        var seen: Set<String> = []
        let usable = words.filter { (2...maxSize).contains($0.count) && seen.insert($0).inserted }
        guard let longest = usable.map(\.count).max() else { return nil }

        // Big enough for the longest word, with room to spare for the letters overall
        // (about 60% fill) so the later words still find a spot.
        let totalLetters = usable.reduce(0) { $0 + $1.count }
        let roomy = Int((Double(totalLetters) / 0.6).squareRoot().rounded(.up))
        let size = min(maxSize, max(minSize, longest, roomy))
        var grid = [[Character?]](repeating: [Character?](repeating: nil, count: size), count: size)

        var placed: [String: [Position]] = [:]
        for word in usable.sorted(by: { $0.count > $1.count }) {
            if let cells = place(word, in: &grid, using: &rng) {
                placed[word] = cells
            }
        }
        let placements = usable.compactMap { word in placed[word].map { Placement(word: word, cells: $0) } }
        guard !placements.isEmpty else { return nil }

        // Fill with a mix of the hidden words' own letters and the alphabet, so the
        // words don't stand out by their letters alone. Non-Latin words fill from
        // their own letters only.
        let wordLetters = Array(Set(placements.map(\.word).joined()))
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let latinOnly = wordLetters.allSatisfy { alphabet.contains($0) }
        let filled: [[Character]] = grid.map { row in
            row.map { cell in
                if let cell { return cell }
                if latinOnly && Bool.random(using: &rng) {
                    return alphabet.randomElement(using: &rng)!
                }
                return wordLetters.randomElement(using: &rng)!
            }
        }

        return WordSearchPuzzle(size: size, grid: filled, placements: placements)
    }

    static func generate(words: [String]) -> WordSearchPuzzle? {
        var rng = SystemRandomNumberGenerator()
        return generate(words: words, using: &rng)
    }

    /// Try random spots and directions until the word fits, sharing only matching letters.
    private static func place<R: RandomNumberGenerator>(
        _ word: String,
        in grid: inout [[Character?]],
        using rng: inout R
    ) -> [Position]? {
        let size = grid.count
        let letters = Array(word)
        let span = letters.count - 1

        for _ in 0..<500 {
            let dir = directions.randomElement(using: &rng)!
            // Rows the word's start can occupy for this direction.
            let rowRange = dir.dr >= 0 ? 0...(size - 1 - span * dir.dr) : span...(size - 1)
            let colRange = 0...(size - 1 - span * dir.dc)

            let start = Position(row: Int.random(in: rowRange, using: &rng), col: Int.random(in: colRange, using: &rng))
            let cells = (0...span).map { Position(row: start.row + $0 * dir.dr, col: start.col + $0 * dir.dc) }
            let fits = zip(cells, letters).allSatisfy { cell, letter in
                grid[cell.row][cell.col] == nil || grid[cell.row][cell.col] == letter
            }
            guard fits else { continue }

            for (cell, letter) in zip(cells, letters) { grid[cell.row][cell.col] = letter }
            return cells
        }
        return nil
    }

    // MARK: - Selection

    /// The straight line of cells from `start` toward `end`, snapped to the nearest of
    /// the eight directions and clipped to the grid — what a drag selects.
    func line(from start: Position, toward end: Position) -> [Position] {
        let dr = end.row - start.row
        let dc = end.col - start.col
        guard dr != 0 || dc != 0 else { return [start] }

        let octant = (atan2(Double(dr), Double(dc)) / (.pi / 4)).rounded()
        let stepR = Int(sin(octant * .pi / 4).rounded())
        let stepC = Int(cos(octant * .pi / 4).rounded())
        let length = max(abs(dr), abs(dc))

        var cells: [Position] = []
        for i in 0...length {
            let cell = Position(row: start.row + i * stepR, col: start.col + i * stepC)
            guard (0..<size).contains(cell.row), (0..<size).contains(cell.col) else { break }
            cells.append(cell)
        }
        return cells
    }

    /// Which hidden word a selection spells, if any. Matching is by letters, not
    /// position, so an accidental second copy of a word in the filler still counts.
    func word(spelledBy cells: [Position]) -> String? {
        guard cells.count >= 2 else { return nil }
        let forward = String(cells.map(letter(at:)))
        let backward = String(forward.reversed())
        return placements.first(where: { $0.word == forward || $0.word == backward })?.word
    }
}
