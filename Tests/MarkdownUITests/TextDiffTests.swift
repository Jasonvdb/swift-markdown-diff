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

  func testTextIsCompleteOnBothSides() {
    let texts = [
      "The Tenant shall pay a monthly rent of $1,450.00 to the Landlord.",
      "The Tenant shall pay the Landlord $1,500.00 on the first day of each month.",
      "Rent:  ______ per month,\ndue on ______.",
      "Rent:  $1,500.00 per month,\ndue on the first day.",
      "  Leading and trailing spaces ",
      "§ 2 Mietbeginn und Laufzeit",
      "§ 2 Commencement and Term",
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
      }
    }
  }
}
