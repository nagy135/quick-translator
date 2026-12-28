import SwiftUI

enum Corrections {
  static func highlight(_ result: String, comparedTo original: String) -> AttributedString {
    var formatted = AttributedString(result)
    // Keep comparison work bounded for large pastes. Clipboard text is always plain.
    let before = original.split(whereSeparator: \.isWhitespace)
    let after = result.split(whereSeparator: \.isWhitespace)
    guard before.count + after.count <= 1000 else { return formatted }
    for case .insert(let index, _, _) in after.difference(from: before) {
      let word = after[index]
      if let start = AttributedString.Index(word.startIndex, within: formatted),
        let end = AttributedString.Index(word.endIndex, within: formatted)
      {
        formatted[start..<end].underlineStyle = .single
      }
    }
    return formatted
  }
}
