import Foundation

/// Represents a change in the diff
enum DiffChange: Equatable {
  case unchanged(String)
  case inserted(String)
  case deleted(String)
}

/// Computes word-level diff between two strings
struct TextDiff {
  /// The share of words that must stay unchanged to show the changes in place.
  /// Below it, the whole old text followed by the whole new text is easier to read.
  private static let similarityThreshold: Double = 0.5

  /// Two changes with at most this many unchanged words between them are shown as one change,
  /// because old and new text that alternate every few words are hard to read.
  private static let maxJoinedGap = 2

  /// The same limit for changes that are both at least as large as the gap between them.
  private static let maxJoinedGapBetweenLargeChanges = 5

  /// Computes the diff between two strings at the word level.
  /// - Parameters:
  ///   - old: The original string.
  ///   - new: The updated string.
  /// - Returns: An array of diff changes.
  static func diff(old: String, new: String) -> [DiffChange] {
    // Handle edge cases
    if old == new {
      return old.isEmpty ? [] : [.unchanged(old)]
    }
    if old.isEmpty {
      return [.inserted(new)]
    }
    if new.isEmpty {
      return [.deleted(old)]
    }

    let oldWords = tokenize(old)
    let newWords = tokenize(new)

    // Use Swift's CollectionDifference
    let difference = newWords.difference(from: oldWords)

    // Build the raw diff result
    var rawResult: [DiffChange] = []
    var oldIndex = 0
    var newIndex = 0

    // Create lookup dictionaries for the changes
    var removals: [Int: String] = [:]
    var insertions: [Int: String] = [:]

    for change in difference {
      switch change {
      case .remove(let offset, let element, _):
        removals[offset] = element
      case .insert(let offset, let element, _):
        insertions[offset] = element
      }
    }

    // Walk through both arrays simultaneously
    while oldIndex < oldWords.count || newIndex < newWords.count {
      if let removed = removals[oldIndex] {
        rawResult.append(.deleted(removed))
        oldIndex += 1
      } else if let inserted = insertions[newIndex] {
        rawResult.append(.inserted(inserted))
        newIndex += 1
      } else if oldIndex < oldWords.count && newIndex < newWords.count {
        // Unchanged word
        rawResult.append(.unchanged(oldWords[oldIndex]))
        oldIndex += 1
        newIndex += 1
      } else if oldIndex < oldWords.count {
        // Remaining old words are deletions
        rawResult.append(.deleted(oldWords[oldIndex]))
        oldIndex += 1
      } else if newIndex < newWords.count {
        // Remaining new words are insertions
        rawResult.append(.inserted(newWords[newIndex]))
        newIndex += 1
      }
    }

    let runs = joinCloseChanges(groupIntoRuns(rawResult))

    if isRewrite(runs, totalWords: max(wordCount(oldWords), wordCount(newWords))) {
      return [.deleted(old), .inserted(new)]
    }

    return moveSharedWhitespaceOut(of: runs).flatMap(\.diffChanges)
  }

  /// A stretch of tokens that either all stayed unchanged or all belong to one change.
  private struct Run {
    let isChange: Bool
    /// The tokens in the old text. The same as `new` when the run is unchanged.
    var old: [String] = []
    /// The tokens in the new text.
    var new: [String] = []

    /// The run as diff changes, with the deletion before the insertion.
    var diffChanges: [DiffChange] {
      guard isChange else { return [.unchanged(old.joined())] }
      return (old.isEmpty ? [] : [.deleted(old.joined())])
        + (new.isEmpty ? [] : [.inserted(new.joined())])
    }

    /// Whether a change removes words other than blanks to fill in ("______").
    var removesText: Bool {
      old.contains { isWord($0) && !BlockDiff.isUnderlinePlaceholder($0) }
    }

    /// Whether blanks are the only words that a change removes. `BlockDiff` hides them.
    var fillsInBlank: Bool {
      old.contains(where: isWord) && !removesText
    }

    var size: Int {
      max(wordCount(old), wordCount(new))
    }
  }

  /// Groups the changes between two unchanged stretches, so that deletions and insertions do not
  /// alternate within a change.
  private static func groupIntoRuns(_ changes: [DiffChange]) -> [Run] {
    var runs: [Run] = []

    for change in changes {
      var isChange = true
      if case .unchanged = change { isChange = false }

      if runs.last?.isChange != isChange {
        runs.append(Run(isChange: isChange))
      }
      let last = runs.count - 1

      switch change {
      case .unchanged(let token):
        runs[last].old.append(token)
        runs[last].new.append(token)
      case .deleted(let token):
        runs[last].old.append(token)
      case .inserted(let token):
        runs[last].new.append(token)
      }
    }

    return runs
  }

  /// Joins changes that are too close to each other to read well on their own. The unchanged words
  /// between them are then shown in both the deletion and the insertion.
  ///
  /// This goes from left to right: the change before a gap includes all that was already joined to
  /// it, the change after the gap does not. Counting both in full would join much longer passages.
  private static func joinCloseChanges(_ runs: [Run]) -> [Run] {
    var result: [Run] = []

    for run in runs {
      // Runs alternate, so a change always follows a gap and the gap follows a change
      if run.isChange, result.count >= 2 {
        let previous = result[result.count - 2]
        let gap = result[result.count - 1]

        if shouldJoin(previous, run, gap: wordCount(gap.old)) {
          result.removeLast(2)
          result.append(
            Run(
              isChange: true,
              old: previous.old + gap.old + run.old,
              new: previous.new + gap.new + run.new
            )
          )
          continue
        }
      }
      result.append(run)
    }

    return result
  }

  /// Decides whether two changes with `gap` unchanged words between them become one change.
  private static func shouldJoin(_ first: Run, _ second: Run, gap: Int) -> Bool {
    // A filled-in blank is clear on its own, and joining would show the blank as deleted text
    if first.fillsInBlank || second.fillsInBlank { return false }

    // Only whitespace in between
    if gap == 0 { return true }

    // Old and new text do not alternate here, so joining would only repeat the unchanged words
    let onlyAdds = first.old.isEmpty && second.old.isEmpty
    let onlyRemoves = first.new.isEmpty && second.new.isEmpty
    if onlyAdds || onlyRemoves { return false }

    return gap <= maxJoinedGap
      || gap <= min(maxJoinedGapBetweenLargeChanges, first.size, second.size)
  }

  /// Moves the whitespace that the old and the new side of a change both start with, or both end
  /// with, to the unchanged text around the change. Otherwise it shows as a deleted and an inserted
  /// space, next to the space that `BlockDiff` puts between a deletion and an insertion.
  private static func moveSharedWhitespaceOut(of runs: [Run]) -> [Run] {
    var result: [Run] = []

    func appendUnchanged(_ tokens: [String]) {
      if result.last?.isChange != false {
        result.append(Run(isChange: false))
      }
      result[result.count - 1].old += tokens
      result[result.count - 1].new += tokens
    }

    for var run in runs {
      guard run.isChange else {
        appendUnchanged(run.old)
        continue
      }

      // Each whitespace character is a token of its own
      while let token = run.old.first, token == run.new.first, !isWord(token) {
        appendUnchanged([token])
        run.old.removeFirst()
        run.new.removeFirst()
      }
      var trailing: [String] = []
      while let token = run.old.last, token == run.new.last, !isWord(token) {
        trailing.insert(token, at: 0)
        run.old.removeLast()
        run.new.removeLast()
      }

      result.append(run)
      if !trailing.isEmpty {
        appendUnchanged(trailing)
      }
    }

    return result
  }

  /// Decides whether too few of the words stay unchanged to show the changes in place.
  private static func isRewrite(_ runs: [Run], totalWords: Int) -> Bool {
    let changes = runs.filter(\.isChange)

    // Additions, removals and filled-in blanks stay readable in place
    guard changes.contains(where: \.removesText), changes.contains(where: { !$0.new.isEmpty })
    else { return false }

    let unchangedWords = runs.filter { !$0.isChange }.reduce(0) { $0 + wordCount($1.old) }
    return Double(unchangedWords) < similarityThreshold * Double(totalWords)
  }

  /// Whether a token is a word. All other tokens are whitespace.
  private static func isWord(_ token: String) -> Bool {
    !token.allSatisfy(\.isWhitespace)
  }

  private static func wordCount(_ tokens: [String]) -> Int {
    tokens.filter(isWord).count
  }

  /// Tokenizes a string into words while preserving whitespace information.
  private static func tokenize(_ string: String) -> [String] {
    var tokens: [String] = []
    var currentToken = ""
    var inWhitespace = false

    for char in string {
      let isWhitespace = char.isWhitespace

      if isWhitespace {
        if !currentToken.isEmpty {
          tokens.append(currentToken)
          currentToken = ""
        }
        if !inWhitespace {
          inWhitespace = true
        }
        currentToken.append(char)
      } else {
        if inWhitespace && !currentToken.isEmpty {
          tokens.append(currentToken)
          currentToken = ""
          inWhitespace = false
        }
        currentToken.append(char)
      }
    }

    if !currentToken.isEmpty {
      tokens.append(currentToken)
    }

    return tokens
  }
}

extension DiffChange {
  var text: String {
    switch self {
    case .unchanged(let text), .inserted(let text), .deleted(let text):
      return text
    }
  }
}
