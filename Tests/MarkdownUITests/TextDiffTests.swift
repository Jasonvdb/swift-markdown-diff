import XCTest

@testable import MarkdownUI

final class TextDiffTests: XCTestCase {
  func testEmptyStrings() {
    XCTAssertEqual(TextDiff.diff(old: "", new: ""), [])
    XCTAssertEqual(TextDiff.diff(old: "", new: "New text"), [.inserted("New text")])
    XCTAssertEqual(TextDiff.diff(old: "Old text", new: ""), [.deleted("Old text")])
  }

  func testIdenticalText() {
    XCTAssertEqual(TextDiff.diff(old: "Same text", new: "Same text"), [.unchanged("Same text")])
  }

  func testSingleValueChangeStaysExact() {
    XCTAssertEqual(
      TextDiff.diff(
        old: "The Tenant shall pay a monthly rent of $1,450.00 to the Landlord.",
        new: "The Tenant shall pay a monthly rent of $1,500.00 to the Landlord."
      ),
      [
        .unchanged("The Tenant shall pay a monthly rent of "),
        .deleted("$1,450.00"),
        .inserted("$1,500.00"),
        .unchanged(" to the Landlord."),
      ]
    )
  }

  func testFarApartChangesStayApart() {
    XCTAssertEqual(
      TextDiff.diff(
        old: "The rent of $900 is due on the first day of each month by check.",
        new: "The rent of $950 is due on the first day of each month by transfer."
      ),
      [
        .unchanged("The rent of "),
        .deleted("$900"),
        .inserted("$950"),
        .unchanged(" is due on the first day of each month by "),
        .deleted("check."),
        .inserted("transfer."),
      ]
    )
  }

  func testRewrittenPhraseIsOneChange() {
    // "the" stays unchanged between the changed words, but is part of the rewritten phrase
    XCTAssertEqual(
      TextDiff.diff(
        old: "The parties agree that this contract ends when the project finishes, without any notice.",
        new: "The parties agree that this contract ends after the work completes, without any notice."
      ),
      [
        .unchanged("The parties agree that this contract ends "),
        .deleted("when the project finishes,"),
        .inserted("after the work completes,"),
        .unchanged(" without any notice."),
      ]
    )
  }

  func testRewrittenSentenceShowsWholeOldThenWholeNew() {
    let old = "The Receiving Party shall keep all information secret and not share it."
    let new = "All information must remain confidential and the recipient may not disclose it."

    XCTAssertEqual(TextDiff.diff(old: old, new: new), [.deleted(old), .inserted(new)])
  }

  func testTranslatedHeadingShowsWholeOldThenWholeNew() {
    let old = "§ 2 Mietbeginn und Laufzeit"
    let new = "§ 2 Commencement and Term"

    XCTAssertEqual(TextDiff.diff(old: old, new: new), [.deleted(old), .inserted(new)])
  }

  func testLargerGapJoinsOnlyLargeChanges() {
    let start = "This clause applies to every order that the customer places and "
    let end = " unless both parties agree otherwise in writing before the order ships."

    XCTAssertEqual(
      TextDiff.diff(
        old: start + "one two three under this agreement" + end,
        new: start + "red green blue under this agreement pink gray black" + end
      ),
      [
        .unchanged(start),
        .deleted("one two three under this agreement"),
        .inserted("red green blue under this agreement pink gray black"),
        .unchanged(end),
      ]
    )
    XCTAssertEqual(
      TextDiff.diff(
        old: start + "one under this agreement four" + end,
        new: start + "red under this agreement pink" + end
      ),
      [
        .unchanged(start),
        .deleted("one"),
        .inserted("red"),
        .unchanged(" under this agreement "),
        .deleted("four"),
        .inserted("pink"),
        .unchanged(end),
      ]
    )
  }

  func testFilledInBlanksStayInPlace() {
    XCTAssertEqual(
      TextDiff.diff(old: "Name: ______ Date: ______", new: "Name: Max Mustermann Date: 2026-01-01"),
      [
        .unchanged("Name: "),
        .deleted("______"),
        .inserted("Max Mustermann"),
        .unchanged(" Date: "),
        .deleted("______"),
        .inserted("2026-01-01"),
      ]
    )
  }

  func testPureAdditionStaysInPlace() {
    // Most of the new text is added, but nothing is shown as deleted
    XCTAssertEqual(
      TextDiff.diff(
        old: "The Tenant pays.",
        new: "The Tenant always pays. Late payments accrue interest at the statutory rate."
      ).filter { if case .deleted = $0 { return true } else { return false } },
      []
    )
    // The unchanged word between the two additions is not repeated
    XCTAssertEqual(
      TextDiff.diff(old: "The Tenant pays", new: "The Tenant always pays on time"),
      [
        .unchanged("The Tenant "),
        .inserted("always "),
        .unchanged("pays"),
        .inserted(" on time"),
      ]
    )
  }

  func testPureRemovalStaysInPlace() {
    XCTAssertEqual(
      TextDiff.diff(old: "The Tenant always pays on time", new: "The Tenant pays"),
      [
        .unchanged("The Tenant "),
        .deleted("always "),
        .unchanged("pays"),
        .deleted(" on time"),
      ]
    )
  }

  func testSharedWhitespaceAroundJoinedChangeStaysUnchanged() {
    XCTAssertEqual(
      TextDiff.diff(
        old: "printing coordination, or work not expressly included in Schedule A are outside the scope of this Agreement and require",
        new: "printing coordination, or other work not specifically included in Schedule A are outside this Agreement. They require"
      ),
      [
        .unchanged("printing coordination, or "),
        .deleted("work not expressly"),
        .inserted("other work not specifically"),
        .unchanged(" included in Schedule A are outside "),
        .deleted("the scope of this Agreement and"),
        .inserted("this Agreement. They"),
        .unchanged(" require"),
      ]
    )
    XCTAssertEqual(
      TextDiff.diff(
        old: "continues for months, unless terminated earlier in accordance with this Agreement.",
        new: "continues for months, unless it ends earlier under this Agreement."
      ),
      [
        .unchanged("continues for months, unless "),
        .deleted("terminated earlier in accordance with"),
        .inserted("it ends earlier under"),
        .unchanged(" this Agreement."),
      ]
    )
  }

  func testOneVisibleSpaceBetweenDeletionAndInsertion() {
    // Both sides start with whitespace
    XCTAssertEqual(
      renderedDiff(
        old: "printing coordination, or work not expressly included in Schedule A",
        new: "printing coordination, or other work not specifically included in Schedule A"
      ),
      "printing coordination, or [-work not expressly-] {+other work not specifically+} included in Schedule A"
    )
    // Neither side has whitespace at its ends
    XCTAssertEqual(
      renderedDiff(old: "The rent is $900 per month", new: "The rent is $950 per month"),
      "The rent is [-$900-] {+$950+} per month"
    )
    // Only the deletion ends, or only the insertion starts, with whitespace
    XCTAssertEqual(
      renderedDiff(old: "The rent is $900  per month", new: "The rent is $950 per month"),
      "The rent is [-$900 -]{+$950+} per month"
    )
    XCTAssertEqual(
      renderedDiff(old: "The rent is $900 per month", new: "The rent is  $950 per month"),
      "The rent is [-$900-]{+ $950+} per month"
    )
    // Only added or only removed
    XCTAssertEqual(
      renderedDiff(old: "The Tenant pays", new: "The Tenant always pays on time"),
      "The Tenant {+always +}pays{+ on time+}"
    )
    XCTAssertEqual(
      renderedDiff(old: "The Tenant always pays on time", new: "The Tenant pays"),
      "The Tenant [-always -]pays[- on time-]"
    )
  }

  /// The diff of two paragraphs as `MarkdownDiff` shows it, with `[-deleted-]` and `{+inserted+}`.
  private func renderedDiff(old: String, new: String) -> String {
    func render(_ inlines: [InlineNode]) -> String {
      inlines.map { inline in
        switch inline {
        case .text(let text): return text
        case .diffDeleted(let children): return "[-" + render(children) + "-]"
        case .diffInserted(let children): return "{+" + render(children) + "+}"
        default: return render(inline.children)
        }
      }.joined()
    }

    return BlockDiff.diff(
      old: [.paragraph(content: [.text(old)])],
      new: [.paragraph(content: [.text(new)])]
    ).map { block in
      guard case .paragraph(let content) = block else { return "" }
      return render(content)
    }.joined(separator: "\n")
  }

  func testTextIsCompleteOnBothSides() {
    let texts = [
      "The Tenant shall pay a monthly rent of $1,450.00 to the Landlord.",
      "The Tenant shall pay the Landlord $1,500.00 on the first day of each month.",
      "Rent:  ______ per month,\ndue on ______.",
      "Rent:  $1,500.00 per month,\ndue on the first day.",
      "  Leading and trailing spaces ",
      "§ 2 Mietbeginn und Laufzeit",
      "§ 2 Commencement and Term",
      "printing coordination, or work not expressly included in Schedule A are outside the scope of this Agreement and require",
      "printing coordination, or other work not specifically included in Schedule A are outside this Agreement. They require",
      "continues for months, unless terminated earlier in accordance with this Agreement.",
      "continues for months, unless it ends earlier under this Agreement.",
      " ",
      "",
    ]

    for old in texts {
      for new in texts {
        let changes = TextDiff.diff(old: old, new: new)
        let oldSide = changes.filter { if case .inserted = $0 { return false } else { return true } }
        let newSide = changes.filter { if case .deleted = $0 { return false } else { return true } }

        XCTAssertEqual(oldSide.map(\.text).joined(), old)
        XCTAssertEqual(newSide.map(\.text).joined(), new)
        XCTAssertFalse(changes.contains { $0.text.isEmpty })
        for (first, second) in zip(changes, changes.dropFirst()) {
          if case .unchanged = first, case .unchanged = second {
            XCTFail("Unchanged parts are not joined: \(changes)")
          }
        }
      }
    }
  }
}
