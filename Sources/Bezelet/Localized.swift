import Foundation

private let prefersKorean = Locale.preferredLanguages.first?.hasPrefix("ko") == true

func text(_ english: String, _ korean: String) -> String { prefersKorean ? korean : english }
