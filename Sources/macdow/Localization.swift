import Foundation

/// Interface text in the user's language.
///
/// The English text is the key. Each `Resources/<language>.lproj/Localizable.strings` maps it to a
/// translation, and the system picks the table from the user's language list, or from the
/// per-app language in System Settings. English comes back as written when there is no table for
/// the language, which is also what the bare executable shows, having no bundle to read from.
func L(_ english: String) -> String {
    Bundle.main.localizedString(forKey: english, value: english, table: nil)
}
