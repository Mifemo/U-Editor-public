import Foundation

/// Comprehensive text statistics including readability scores.
///
/// Provides:
/// - Basic counts (words, characters, sentences, paragraphs)
/// - Reading time estimates
/// - Readability scores (Flesch Reading Ease, Flesch-Kincaid Grade Level)
/// - Average sentence length and word length
@available(macOS 12.0, *)
public struct TextStatistics {
    public let text: String

    public init(text: String) {
        self.text = text
    }

    // MARK: - Basic Counts

    /// Total number of words in the text.
    public var wordCount: Int {
        var count = 0
        var inWord = false
        for ch in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(ch) {
                inWord = false
            } else if !inWord {
                inWord = true
                count += 1
            }
        }
        return count
    }

    /// Total number of characters (including spaces and punctuation).
    public var characterCount: Int {
        text.count
    }

    /// Total number of characters excluding whitespace.
    public var characterCountNoSpaces: Int {
        text.unicodeScalars.filter { !CharacterSet.whitespaces.contains($0) }.count
    }

    /// Total number of sentences.
    public var sentenceCount: Int {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }

        var count = 0
        let sentenceEnders = CharacterSet(charactersIn: ".!?")
        var previousWasSentenceEnder = false

        for ch in trimmed.unicodeScalars {
            if sentenceEnders.contains(ch) {
                if !previousWasSentenceEnder {
                    count += 1
                }
                previousWasSentenceEnder = true
            } else if !CharacterSet.whitespacesAndNewlines.contains(ch) {
                previousWasSentenceEnder = false
            }
        }

        // If text doesn't end with sentence ender, count the last sentence
        if !previousWasSentenceEnder && !trimmed.isEmpty {
            count += 1
        }

        return max(count, 0)
    }

    /// Total number of paragraphs (separated by blank lines).
    public var paragraphCount: Int {
        let lines = text.components(separatedBy: .newlines)
        var count = 0
        var inParagraph = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                if !inParagraph {
                    count += 1
                    inParagraph = true
                }
            } else {
                inParagraph = false
            }
        }

        return count
    }

    /// Total number of syllables (approximate).
    private var syllableCount: Int {
        let words = extractWords()
        return words.reduce(0) { $0 + syllablesInWord($1) }
    }

    // MARK: - Derived Metrics

    /// Average number of words per sentence.
    public var averageWordsPerSentence: Double {
        guard sentenceCount > 0 else { return 0 }
        return Double(wordCount) / Double(sentenceCount)
    }

    /// Average number of characters per word.
    public var averageCharactersPerWord: Double {
        guard wordCount > 0 else { return 0 }
        return Double(characterCountNoSpaces) / Double(wordCount)
    }

    /// Average number of syllables per word.
    private var averageSyllablesPerWord: Double {
        guard wordCount > 0 else { return 0 }
        return Double(syllableCount) / Double(wordCount)
    }

    // MARK: - Reading Time

    /// Estimated reading time based on 238 words per minute (average reading speed).
    public var readingTimeMinutes: Double {
        let wordsPerMinute: Double = 238
        return Double(wordCount) / wordsPerMinute
    }

    /// Formatted reading time string (e.g., "5 min read", "1h 23m read").
    public var readingTimeFormatted: String {
        let minutes = readingTimeMinutes

        if minutes < 1 {
            return "< 1 min read"
        } else if minutes < 60 {
            let roundedMinutes = Int(ceil(minutes))
            return "\(roundedMinutes) min read"
        } else {
            let hours = Int(minutes / 60)
            let remainingMinutes = Int(minutes.truncatingRemainder(dividingBy: 60))
            if remainingMinutes == 0 {
                return "\(hours)h read"
            }
            return "\(hours)h \(remainingMinutes)m read"
        }
    }

    // MARK: - Readability Scores

    /// Flesch Reading Ease score (0–100).
    ///
    /// - 90–100: Very easy (5th grade)
    /// - 80–89: Easy (6th grade)
    /// - 70–79: Fairly easy (7th grade)
    /// - 60–69: Standard (8th–9th grade)
    /// - 50–59: Fairly difficult (10th–12th grade)
    /// - 30–49: Difficult (college)
    /// - 0–29: Very difficult (college graduate)
    ///
    /// Formula: 206.835 - 1.015 × (words/sentences) - 84.6 × (syllables/words)
    public var fleschReadingEase: Double {
        guard sentenceCount > 0, wordCount > 0 else { return 0 }
        let score = 206.835
                  - 1.015 * averageWordsPerSentence
                  - 84.6 * averageSyllablesPerWord
        return max(0, min(100, score))
    }

    /// Flesch-Kincaid Grade Level (U.S. school grade).
    ///
    /// Indicates the U.S. school grade level required to understand the text.
    /// For example, a score of 8.0 means an 8th grader can understand the document.
    ///
    /// Formula: 0.39 × (words/sentences) + 11.8 × (syllables/words) - 15.59
    public var fleschKincaidGradeLevel: Double {
        guard sentenceCount > 0, wordCount > 0 else { return 0 }
        let grade = 0.39 * averageWordsPerSentence
                  + 11.8 * averageSyllablesPerWord
                  - 15.59
        return max(0, grade)
    }

    /// Formatted readability description based on Flesch Reading Ease.
    public var readabilityDescription: String {
        let score = fleschReadingEase
        switch score {
        case 90...100:
            return "Very Easy (5th grade)"
        case 80..<90:
            return "Easy (6th grade)"
        case 70..<80:
            return "Fairly Easy (7th grade)"
        case 60..<70:
            return "Standard (8th-9th grade)"
        case 50..<60:
            return "Fairly Difficult (10th-12th grade)"
        case 30..<50:
            return "Difficult (College)"
        case 0..<30:
            return "Very Difficult (Graduate)"
        default:
            return "Unknown"
        }
    }

    // MARK: - Private Helpers

    /// Extract words from text, removing punctuation.
    private func extractWords() -> [String] {
        var words: [String] = []
        var currentWord = ""

        for ch in text.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(ch) {
                if !currentWord.isEmpty {
                    words.append(currentWord.lowercased())
                    currentWord = ""
                }
            } else if CharacterSet.letters.contains(ch) || ch == "'" {
                currentWord.append(String(ch))
            } else if !currentWord.isEmpty {
                words.append(currentWord.lowercased())
                currentWord = ""
            }
        }

        if !currentWord.isEmpty {
            words.append(currentWord.lowercased())
        }

        return words
    }

    /// Count syllables in a word (approximate algorithm).
    ///
    /// This is a simplified algorithm that:
    /// 1. Counts vowel groups (consecutive vowels = 1 syllable)
    /// 2. Subtracts silent 'e' at the end
    /// 3. Ensures at least 1 syllable per word
    private func syllablesInWord(_ word: String) -> Int {
        let word = word.lowercased()
        guard !word.isEmpty else { return 0 }

        let vowels = CharacterSet(charactersIn: "aeiouy")
        var count = 0
        var previousWasVowel = false

        for ch in word.unicodeScalars {
            let isVowel = vowels.contains(ch)
            if isVowel && !previousWasVowel {
                count += 1
            }
            previousWasVowel = isVowel
        }

        // Subtract 1 for silent 'e' at the end
        if word.hasSuffix("e") && count > 1 {
            count -= 1
        }

        // Every word has at least one syllable
        return max(1, count)
    }
}
