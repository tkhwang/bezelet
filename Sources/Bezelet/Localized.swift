import Foundation

/// The first of the user's languages that the app has.
func supportedLanguage(for preferences: [String]) -> String {
    Bundle.preferredLocalizations(from: ["en", "ko"], forPreferences: preferences).first ?? "en"
}

private let prefersKorean = supportedLanguage(for: Locale.preferredLanguages) == "ko"

func text(_ english: String, _ korean: String) -> String { prefersKorean ? korean : english }
