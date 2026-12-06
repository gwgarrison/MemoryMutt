import SwiftUI
import SwiftData
import UIKit

struct StudySessionView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let deck: Deck

    @StateObject private var sessionManager = StudySessionManager()
    @AppStorage("cardsPerSession") private var cardsPerSession: Int = 20
    @AppStorage("newCardsPerDay") private var newCardsPerDay: Int = 20
    @AppStorage("reviewOrder") private var reviewOrder: String = "random"
    @AppStorage("showProgressDuringSession") private var showProgressDuringSession: Bool = true
    @AppStorage("enableHaptics") private var enableHaptics: Bool = true
    @AppStorage("dailyCardLimit") private var dailyCardLimit: Int = 100
    @State private var sessionCardCount: Int = 20

    private var cardsStudiedToday: Int {
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let descriptor = FetchDescriptor<StudySession>(
            predicate: #Predicate { $0.startTime >= startOfDay }
        )
        return (try? modelContext.fetch(descriptor))?.reduce(0) { $0 + $1.cardsStudied } ?? 0
    }

    private var remainingCardsToday: Int {
        max(0, dailyCardLimit - cardsStudiedToday)
    }
    @State private var isFlipped = false
    @State private var showingHint = false
    @State private var cardStartTime = Date()
    @State private var showingExitAlert = false
    @State private var reverseCards = false
    @State private var studyMode: StudyMode = .flashcard
    @State private var matchCardCount: Int = 5
    @State private var wordSearchCount: Int = 8
    @State private var hasStarted = false
    @State private var trueFalseFeedback: Bool? = nil
    
    var body: some View {
        NavigationStack {
            Group {
                if !hasStarted {
                    sessionSetupView
                } else if sessionManager.cardQueue.isEmpty {
                    noCardsView
                } else if sessionManager.isSessionActive {
                    if sessionManager.studyMode == .matchGame {
                        matchGameView
                    } else if sessionManager.studyMode == .wordSearch, let game = sessionManager.wordSearchGame {
                        WordSearchView(game: game) { found in
                            sessionManager.recordWordSearchResults(found: found)
                        }
                    } else if let card = sessionManager.currentCard {
                        if sessionManager.studyMode == .speedRound {
                            SpeedRoundView(sessionManager: sessionManager, card: card, enableHaptics: enableHaptics) { rating in
                                sessionManager.recordReview(rating: rating)
                            }
                            .id(card.id)
                        } else if sessionManager.studyMode == .multipleChoice {
                            multipleChoiceCardView(card: card)
                        } else if sessionManager.studyMode == .trueFalse || card.cardType == .trueFalse {
                            trueFalseCardView(card: card)
                        } else {
                            studyCardView(card: card)
                        }
                    } else {
                        completionView
                    }
                } else {
                    completionView
                }
            }
            .navigationTitle(deck.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if sessionManager.isSessionActive && sessionManager.cardsStudied > 0 {
                            showingExitAlert = true
                        } else {
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
                
                if sessionManager.isSessionActive && sessionManager.studyMode != .matchGame && sessionManager.studyMode != .speedRound && sessionManager.studyMode != .wordSearch && showProgressDuringSession {
                    ToolbarItem(placement: .principal) {
                        ProgressView(value: sessionManager.progress)
                            .frame(width: 120)
                    }

                    ToolbarItem(placement: .primaryAction) {
                        Text("\(sessionManager.cardsRemaining) left")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .alert("End Session?", isPresented: $showingExitAlert) {
                Button("Continue Studying", role: .cancel) { }
                Button("End Session") {
                    sessionManager.endSession()
                    dismiss()
                }
            } message: {
                Text("You've studied \(sessionManager.cardsStudied) cards. Are you sure you want to end this session?")
            }
        }
    }
    
    // MARK: - Session Setup
    
    private var sessionSetupView: some View {
        VStack(spacing: 30) {
            Spacer()
            
            Image(systemName: deck.icon)
                .font(.system(size: 60))
                .foregroundStyle(Color(deck.color))
                .frame(width: 120, height: 120)
                .background(Color(deck.color).opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 24))
            
            VStack(spacing: 8) {
                Text(deck.name)
                    .font(.title)
                    .fontWeight(.bold)
                
                Text("\(deck.cardsDueCount) due · \(deck.newCardsCount) new")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            
            // Study mode and options
            VStack(spacing: 12) {
                // Study mode picker
                HStack(spacing: 12) {
                    Image(systemName: studyMode.icon)
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Study Mode")
                            .font(.headline)
                        Text(studyModeDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    
                    Spacer()
                    
                    Picker("Study Mode", selection: $studyMode) {
                        ForEach(StudyMode.selectableModes, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("studyModePicker")
                }
                .padding()
                .background(Color(.systemGray6))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                
                // Reverse toggle (only for flashcard mode)
                if studyMode == .flashcard && studyMode != .trueFalse {
                    Toggle(isOn: $reverseCards) {
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Reverse Cards")
                                    .font(.headline)
                                Text("Show the answer first, guess the question")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                
                if studyMode == .wordSearch {
                    Stepper(value: $wordSearchCount, in: 3...WordSearchPuzzle.maxWords) {
                        HStack(spacing: 12) {
                            Image(systemName: "character.magnify")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Words to Find")
                                    .font(.headline)
                                Text("\(min(wordSearchCount, remainingCardsToday)) words in one puzzle")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                } else if studyMode == .matchGame {
                    // Match pairs stepper (max 7)
                    Stepper(value: $matchCardCount, in: 2...7) {
                        HStack(spacing: 12) {
                            Image(systemName: "square.grid.2x2")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Pairs to Match")
                                    .font(.headline)
                                Text("\(matchCardCount) pairs (\(matchCardCount * 2) tiles)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding()
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                } else {
                    // Cards per session stepper
                    VStack(spacing: 4) {
                        Stepper(value: $sessionCardCount, in: 5...200, step: 5) {
                            HStack(spacing: 12) {
                                Image(systemName: "number")
                                    .font(.title3)
                                    .foregroundStyle(Color.accentColor)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Cards Per Session")
                                        .font(.headline)
                                    Text("\(min(sessionCardCount, remainingCardsToday)) cards")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding()
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 16))

                        if remainingCardsToday < sessionCardCount {
                            Text("\(remainingCardsToday) cards remaining in today's limit of \(dailyCardLimit)")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            
            Spacer()
            
            Button {
                sessionManager.setModelContext(modelContext)
                let requestedLimit = switch studyMode {
                case .matchGame: min(matchCardCount, deck.cards.count)
                case .wordSearch: wordSearchCount
                default: sessionCardCount
                }
                let limit = (studyMode == .matchGame || studyMode == .speedRound) ? requestedLimit : min(requestedLimit, remainingCardsToday)
                sessionManager.startSession(deck: deck, cardLimit: limit, newCardsLimit: newCardsPerDay, reversed: reverseCards, mode: studyMode, reviewOrder: reviewOrder)
                hasStarted = true
            } label: {
                Label("Start Studying", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(studyMode != .matchGame && studyMode != .speedRound && remainingCardsToday == 0 ? Color.secondary : Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .disabled(studyMode != .matchGame && studyMode != .speedRound && remainingCardsToday == 0)
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .onAppear {
            sessionCardCount = cardsPerSession
        }}
    
    private var studyModeDescription: String {
        switch studyMode {
        case .flashcard: return "Flip cards to reveal answers"
        case .multipleChoice: return "Pick from 4 answer choices"
        case .matchGame: return "Match questions to answers"
        case .wordSearch: return "Find every answer hidden in one letter grid"
        case .speedRound: return "60 seconds, answer as many as you can"
        case .trueFalse: return "Tap True or False for each statement"
        case .rescue: return "Rebuild the cards you keep forgetting"
        }
    }
    
    private var matchGameView: some View {
        MatchGameView(cards: sessionManager.cardQueue) { correctMatches, _ in
            sessionManager.recordMatchGameReviews(correctCount: correctMatches, totalCount: correctMatches)
        }
    }
    
    @ViewBuilder
    private func multipleChoiceCardView(card: Card) -> some View {
        let questionText = sessionManager.isReversed ? card.back : card.front
        
        MultipleChoiceView(
            questionText: questionText,
            choices: sessionManager.currentChoices,
            correctAnswer: sessionManager.correctAnswer ?? ""
        ) { wasCorrect in
            sessionManager.recordReview(rating: wasCorrect ? .correct : .incorrect)
        }
        .id(card.id)
    }
    
    @ViewBuilder
    private func studyCardView(card: Card) -> some View {
        VStack(spacing: 0) {
            Spacer()
            
            // Flashcard
            flashcardView(card: card)
                .padding(.horizontal, 20)
                .id(card.id) // Force view refresh when card changes
            
            Spacer()
            
            // Hint button or rating buttons
            if isFlipped {
                ratingButtons
            } else {
                actionButtons(card: card)
            }
        }
        .padding(.bottom, 30)
    }
    
    private func flashcardView(card: Card) -> some View {
        let frontContent = sessionManager.isReversed ? card.back : card.front
        let backContent = sessionManager.isReversed ? card.front : card.back
        
        return ZStack {
            // Back of card
            cardFace(
                content: backContent,
                otherSideContent: frontContent,
                isBack: true
            )
            .rotation3DEffect(
                .degrees(isFlipped ? 0 : 180),
                axis: (x: 0, y: 1, z: 0)
            )
            .opacity(isFlipped ? 1 : 0)
            
            // Front of card
            cardFace(
                content: frontContent,
                otherSideContent: backContent,
                isBack: false
            )
            .rotation3DEffect(
                .degrees(isFlipped ? 180 : 0),
                axis: (x: 0, y: 1, z: 0)
            )
            .opacity(isFlipped ? 0 : 1)
        }
        .frame(height: 350)
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.3)) {
                isFlipped.toggle()
                showingHint = false
            }
        }
    }
    
    private func wikipediaURL(for text: String, fallback: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // If the answer is a number, use the question side instead
        let target = trimmed.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," || $0 == " " })
            ? fallback.trimmingCharacters(in: .whitespacesAndNewlines)
            : trimmed
        let query = target.replacingOccurrences(of: " ", with: "_")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              !encoded.isEmpty else { return nil }
        return URL(string: "https://en.wikipedia.org/wiki/\(encoded)")
    }
    
    private func cardFace(content: String, otherSideContent: String, isBack: Bool) -> some View {
        let label = isBack
            ? (sessionManager.isReversed ? "Front" : "Answer")
            : (sessionManager.isReversed ? "Back" : "Question")
        
        return VStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 16)
            
            Spacer()
            
            Text(content)
                .font(content.isEmoji ? .system(size: 80) : .title2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            
            Spacer()
            
            if isBack, let url = wikipediaURL(for: content, fallback: otherSideContent) {
                Link(destination: url) {
                    HStack(spacing: 4) {
                        Image(systemName: "book.closed")
                        Text("Wikipedia")
                    }
                    .font(.caption)
                    .foregroundStyle(.blue)
                }
                .padding(.bottom, 16)
            } else if !isBack && !isFlipped {
                Text("Tap to reveal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 16)
            } else {
                Spacer()
                    .frame(height: 30)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGray6))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 5)
    }
    
    private func actionButtons(card: Card) -> some View {
        VStack(spacing: 16) {
            if let hint = card.hint, !hint.isEmpty {
                Button {
                    showingHint.toggle()
                } label: {
                    Label(showingHint ? hint : "Show Hint", systemImage: "lightbulb")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
            }
            
            Button {
                withAnimation(.easeInOut(duration: 0.3)) {
                    isFlipped = true
                }
            } label: {
                Text("Show Answer")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal, 20)
        }
    }
    
    private var ratingButtons: some View {
        VStack(spacing: 12) {
            Text("Did you know it?")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            
            HStack(spacing: 40) {
                // X button - Don't know
                Button {
                    submitRating(.incorrect)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 80, height: 80)
                        .background(Color.red)
                        .clipShape(Circle())
                        .shadow(color: .red.opacity(0.3), radius: 8, x: 0, y: 4)
                }
                .accessibilityLabel(ReviewRating.incorrect.displayName)
                
                // Checkmark button - Know it
                Button {
                    submitRating(.correct)
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 80, height: 80)
                        .background(Color.green)
                        .clipShape(Circle())
                        .shadow(color: .green.opacity(0.3), radius: 8, x: 0, y: 4)
                }
                .accessibilityLabel(ReviewRating.correct.displayName)
            }
            .padding(.horizontal, 20)
        }
    }
    
    @ViewBuilder
    private func trueFalseCardView(card: Card) -> some View {
        let questionText = sessionManager.isReversed ? card.back : card.front

        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 0) {
                // Question half
                VStack {
                    Text("Question")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 16)

                    Spacer()

                    Text(questionText)
                        .font(questionText.isEmoji ? .system(size: 60) : .title2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)

                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .frame(height: 160)

                Divider()
                    .padding(.horizontal, 20)

                // Proposed answer half
                VStack {
                    Text("Proposed Answer")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 12)

                    Spacer()

                    Text(sessionManager.trueFalseDisplayedAnswer)
                        .font(sessionManager.trueFalseDisplayedAnswer.isEmoji ? .system(size: 60) : .title2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)

                    Spacer()

                    Text("Is this correct?")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 14)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 160)
            }
            .background(Color(.systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 5)
            .padding(.horizontal, 20)
            .id(card.id)

            Spacer()

            if let isCorrect = trueFalseFeedback {
                trueFalseFeedbackView(isCorrect: isCorrect, card: card)
            } else {
                trueFalseButtons(card: card)
            }
        }
        .padding(.bottom, 30)
        .onDisappear {
            trueFalseFeedback = nil
        }
    }

    private func trueFalseButtons(card: Card) -> some View {
        VStack(spacing: 12) {
            Text("True or False?")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 20) {
                Button {
                    submitTrueFalse(answer: "True", card: card)
                } label: {
                    Text("True")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.green)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                Button {
                    submitTrueFalse(answer: "False", card: card)
                } label: {
                    Text("False")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.red)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func trueFalseFeedbackView(isCorrect: Bool, card: Card) -> some View {
        let correctAnswer = sessionManager.isReversed ? card.front : card.back
        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(isCorrect ? .green : .red)
                Text(isCorrect
                    ? "Correct! The answer is \"\(correctAnswer)\"."
                    : "Incorrect. The correct answer is \"\(correctAnswer)\".")
                    .font(.subheadline)
                    .foregroundStyle(isCorrect ? .green : .red)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20)

            Button {
                let rating: ReviewRating = isCorrect ? .correct : .incorrect
                trueFalseFeedback = nil
                submitRating(rating)
            } label: {
                Text("Next")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(.horizontal, 20)
        }
    }

    private func submitTrueFalse(answer: String, card: Card) {
        if enableHaptics {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        let userSaysTrue = (answer == "True")
        trueFalseFeedback = (userSaysTrue == sessionManager.trueFalseIsTrue)
    }

    private func submitRating(_ rating: ReviewRating) {
        if enableHaptics {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        isFlipped = false
        showingHint = false
        trueFalseFeedback = nil
        sessionManager.recordReview(rating: rating)
    }
    
    private var completionView: some View {
        let bestScore: Int? = sessionManager.isBlitzMode
            ? UserDefaults.standard.integer(forKey: "speedRoundBestScore_\(deck.id.uuidString)")
            : nil
        return StudyCompletionView(
            session: sessionManager.currentSession,
            onDismiss: { dismiss() },
            isSpeedRound: sessionManager.isBlitzMode,
            bestScore: bestScore
        )
    }
    
    private var noCardsView: some View {
        ContentUnavailableView {
            Label("No Cards to Study", systemImage: "checkmark.circle.fill")
        } description: {
            Text("This deck has no cards due for review. Add more cards or check back later.")
        } actions: {
            Button("Done") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
        }
    }
}

#Preview {
    StudySessionView(deck: Deck(name: "Sample Deck"))
        .modelContainer(for: [Deck.self, Card.self, StudySession.self, Review.self], inMemory: true)
}
