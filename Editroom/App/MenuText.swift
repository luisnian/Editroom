import Foundation

/// A menu title in the Mac's language. Only the menus are translated, in Menus.xcstrings (Spanish);
/// everything else in Editroom stays as written. A title with no translation shows as written.
func menuText(_ key: String.LocalizationValue) -> String {
    String(localized: key, table: "Menus")
}

/// The same for a title worked out while Editroom runs, such as a transition's name.
func menuText(dynamic key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: "Menus")
}
