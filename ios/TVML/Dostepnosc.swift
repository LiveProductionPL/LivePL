import SwiftUI
import UIKit

/// Wygląd i dostępność według WCAG 2.1 w jednym miejscu (Karol 16.12.2026: „problem z więcej, wygląd i wielkości liter,
/// przypomnę że miała być opcja wcag 2.1”, „Zrób to porządnie”). Ustawienia działają w całej aplikacji:
/// - rozmiar tekstu od 95% do 235% albo jak w telefonie (WCAG 1.4.4: powiększenie do 200% bez utraty treści),
/// - wysoki kontrast (WCAG 1.4.3 i 1.4.6: tekst co najmniej 7:1, ramki 3:1), także po „Zwiększ kontrast” w iPhonie,
/// - pogrubiony tekst, podkreślone linki (WCAG 1.4.1), większe odstępy w tekście (WCAG 1.4.12),
/// - bez animacji (WCAG 2.2.2 i 2.3.3): pasek NAJNOWSZE, płatki śniegu i sceny pogody stoją w miejscu.
/// Dawny „Rozmiar tekstu” (Mały, Średni, Duży, tylko w artykułach) przechodzi na rozmiar całej aplikacji.
enum Dostepnosc {
    static let kluczTekstu = "tvml-tekst"
    static let kluczKontrastu = "tvml-kontrast"
    static let kluczPogrubienia = "tvml-pogrubienie"
    static let kluczLinkow = "tvml-linki"
    static let kluczOdstepow = "tvml-odstepy"
    static let kluczRuchu = "tvml-bez-animacji"
    /// stopień tekstu „jak w telefonie” (bez własnego rozmiaru)
    static let jakWTelefonie = -1

    static let stopnie: [DynamicTypeSize] = [.medium, .large, .xLarge, .xxLarge, .xxxLarge, .accessibility1, .accessibility2, .accessibility3]
    /// wielkość zwykłego tekstu (17 pt przy 100%) na kolejnych stopniach
    static let procenty = [95, 100, 110, 125, 135, 165, 195, 235]

    /// Odczyt także z argumentów uruchomienia (zrzuty: -tvml-tekst 6, -tvml-kontrast YES), które @AppStorage widzi jako tekst.
    static var stopien: Int {
        let d = UserDefaults.standard
        guard d.object(forKey: kluczTekstu) != nil else { return jakWTelefonie }
        let s = d.integer(forKey: kluczTekstu)
        return stopnie.indices.contains(s) ? s : jakWTelefonie
    }
    static var kontrast: Bool { UserDefaults.standard.bool(forKey: kluczKontrastu) }
    static var pogrubienie: Bool { UserDefaults.standard.bool(forKey: kluczPogrubienia) }
    static var podkreslLinki: Bool { UserDefaults.standard.bool(forKey: kluczLinkow) }
    static var wiekszeOdstepy: Bool { UserDefaults.standard.bool(forKey: kluczOdstepow) }
    static var bezAnimacji: Bool { UserDefaults.standard.bool(forKey: kluczRuchu) }

    /// „100%” albo „Jak w telefonie”.
    static func opisRozmiaru(_ s: Int) -> String {
        stopnie.indices.contains(s) ? "\(procenty[s])%" : NapisyPogody.t("app.a11y.systemSize", "Jak w telefonie", "As on the phone", "Як у телефоні")
    }

    static func kategoria(_ r: DynamicTypeSize) -> UIContentSizeCategory {
        switch r {
        case .xSmall: return .extraSmall
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .xLarge: return .extraLarge
        case .xxLarge: return .extraExtraLarge
        case .xxxLarge: return .extraExtraExtraLarge
        case .accessibility1: return .accessibilityMedium
        case .accessibility2: return .accessibilityLarge
        case .accessibility3: return .accessibilityExtraLarge
        case .accessibility4: return .accessibilityExtraExtraLarge
        case .accessibility5: return .accessibilityExtraExtraExtraLarge
        @unknown default: return .large
        }
    }

    /// Wielkość tekstu podanego w punktach przy 100%, przeliczona na rozmiar ekranu (do stron HTML w aplikacji).
    static func skaluj(_ rozmiar: CGFloat, _ r: DynamicTypeSize) -> CGFloat {
        UIFontMetrics(forTextStyle: .body).scaledValue(for: rozmiar, compatibleWith: UITraitCollection(preferredContentSizeCategory: kategoria(r)))
    }

    /// Dawny „Rozmiar tekstu” z Więcej działał tylko w artykułach (0 mały, 1 średni, 2 duży); teraz rozmiar całej aplikacji.
    static func przeniesDawnyRozmiar() {
        let d = UserDefaults.standard
        guard d.object(forKey: kluczTekstu) == nil, d.object(forKey: "tvml-rozmiar") != nil else { return }
        let dawny = d.integer(forKey: "tvml-rozmiar")
        if dawny != 1 { d.set(dawny == 0 ? 0 : 2, forKey: kluczTekstu) }
        d.removeObject(forKey: "tvml-rozmiar")
    }

    /// Kontrast, pogrubienie i rozmiar tekstu także dla części systemowych (menu, okna, strony HTML w aplikacji):
    /// cechy całej sceny, jak po zmianie w ustawieniach iPhone'a. Bez wyboru w aplikacji działa to, co w telefonie.
    @MainActor static func zastosuj() {
        let s = stopien
        for case let scena as UIWindowScene in UIApplication.shared.connectedScenes {
            if kontrast {
                scena.traitOverrides.accessibilityContrast = .high
            } else if scena.traitOverrides.contains(UITraitAccessibilityContrast.self) {
                scena.traitOverrides.remove(UITraitAccessibilityContrast.self)
            }
            if pogrubienie {
                scena.traitOverrides.legibilityWeight = .bold
            } else if scena.traitOverrides.contains(UITraitLegibilityWeight.self) {
                scena.traitOverrides.remove(UITraitLegibilityWeight.self)
            }
            if stopnie.indices.contains(s) {
                scena.traitOverrides.preferredContentSizeCategory = kategoria(stopnie[s])
            } else if scena.traitOverrides.contains(UITraitPreferredContentSizeCategory.self) {
                scena.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
            }
        }
    }

    /// Kolory stron HTML w aplikacji (podstrony, tabele i osadzenia) zgodne z Barwy, także przy wysokim kontraście.
    static func css(ciemny: Bool, kontrast: Bool, podkresl: Bool) -> (tekst: String, slaby: String, link: String, ramka: String, linki: String) {
        let linki = podkresl ? "text-decoration: underline; text-underline-offset: .15em;" : ""
        if kontrast {
            return ciemny ? ("#ffffff", "#d6dce8", "#ffc94d", "#8a97ad", linki) : ("#000000", "#2b3444", "#00267a", "#5f6a7d", linki)
        }
        return ciemny ? ("#e8ecf4", "#a8b3c8", "#f0b03a", "#22304a", linki) : ("#0b1830", "#4f5a6e", "#0a3a8c", "#dde3ed", linki)
    }
}

// MARK: - Wartości w środowisku widoków

private struct KluczBezAnimacji: EnvironmentKey { static let defaultValue = false }
private struct KluczPodkreslen: EnvironmentKey { static let defaultValue = false }
private struct KluczOdstepow: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// „Ogranicz ruch” w iPhonie albo „Bez animacji” w aplikacji (zamiast samego accessibilityReduceMotion).
    var bezAnimacji: Bool {
        get { self[KluczBezAnimacji.self] }
        set { self[KluczBezAnimacji.self] = newValue }
    }
    /// Linki w tekście podkreślone (WCAG 1.4.1), też zawsze przy wysokim kontraście.
    var podkreslLinki: Bool {
        get { self[KluczPodkreslen.self] }
        set { self[KluczPodkreslen.self] = newValue }
    }
    /// Więcej miejsca między wierszami, słowami i akapitami (WCAG 1.4.12).
    var wiekszeOdstepy: Bool {
        get { self[KluczOdstepow.self] }
        set { self[KluczOdstepow.self] = newValue }
    }
}

extension AttributedString {
    /// Linki podkreślone, gdy tak ustawiono.
    func zPodkreslonymiLinkami(_ tak: Bool) -> AttributedString {
        guard tak else { return self }
        var wynik = self
        let zakresy = wynik.runs.filter { $0.link != nil }.map(\.range)
        for z in zakresy { wynik[z].underlineStyle = Text.LineStyle.single }
        return wynik
    }
}

/// Na samej górze aplikacji: rozmiar tekstu, cechy sceny i wartości dla widoków.
struct UstawieniaDostepnosci: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var ruchWTelefonie
    @Environment(\.colorSchemeContrast) private var kontrastSceny
    @AppStorage(Dostepnosc.kluczTekstu) private var tekst = Dostepnosc.jakWTelefonie
    @AppStorage(Dostepnosc.kluczKontrastu) private var kontrast = false
    @AppStorage(Dostepnosc.kluczPogrubienia) private var pogrubienie = false
    @AppStorage(Dostepnosc.kluczLinkow) private var linki = false
    @AppStorage(Dostepnosc.kluczOdstepow) private var odstepy = false
    @AppStorage(Dostepnosc.kluczRuchu) private var bezRuchu = false

    init() { Dostepnosc.przeniesDawnyRozmiar() }

    func body(content: Content) -> some View {
        let s = Dostepnosc.stopien
        let wysoki = kontrast || Dostepnosc.kontrast || kontrastSceny == .increased
        // ten sam typ zakresu w obu przypadkach, żeby zmiana nie budowała aplikacji od nowa
        let zakres: ClosedRange<DynamicTypeSize> = Dostepnosc.stopnie.indices.contains(s)
            ? Dostepnosc.stopnie[s]...Dostepnosc.stopnie[s]
            // „Większy tekst” w iPhonie do poziomu AX3 (ponad dwa razy większy tekst); wyżej układ się nie mieści
            : DynamicTypeSize.xSmall...DynamicTypeSize.accessibility3
        content
            .dynamicTypeSize(zakres)
            .environment(\.bezAnimacji, ruchWTelefonie || bezRuchu || Dostepnosc.bezAnimacji)
            .environment(\.podkreslLinki, linki || Dostepnosc.podkreslLinki || wysoki)
            .environment(\.wiekszeOdstepy, odstepy || Dostepnosc.wiekszeOdstepy)
            .onAppear { Dostepnosc.zastosuj() }
            .onChange(of: [tekst, kontrast ? 1 : 0, pogrubienie ? 1 : 0]) { Dostepnosc.zastosuj() }
    }
}

// MARK: - Ekran „Wygląd i dostępność”

struct DostepnoscWidok: View {
    @Environment(\.dismiss) private var wroc
    @AppStorage("tvml-wyglad") private var wyglad = "auto"
    @AppStorage(Dostepnosc.kluczKontrastu) private var kontrast = false
    @AppStorage(Dostepnosc.kluczPogrubienia) private var pogrubienie = false
    @AppStorage(Dostepnosc.kluczLinkow) private var linki = false
    @AppStorage(Dostepnosc.kluczOdstepow) private var odstepy = false
    @AppStorage(Dostepnosc.kluczRuchu) private var bezRuchu = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Button { wroc() } label: {
                        HStack(spacing: 2) { Image(systemName: "chevron.left"); Text(Napisy.t("app.back", "Wróć")) }
                            .czcionka(15, .semibold).foregroundStyle(Barwy.link)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    Text(NapisyPogody.t("app.a11y.title", "Wygląd i dostępność", "Appearance and accessibility", "Вигляд і доступність"))
                        .czcionkaNaglowka(26).foregroundStyle(Barwy.tekst)
                        .accessibilityAddTraits(.isHeader)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
            }

            Section(Napisy.t("app.mode", "Tryb")) {
                Picker(Napisy.t("app.mode", "Tryb"), selection: $wyglad) {
                    Text(Napisy.t("app.themeAuto", "Jak w telefonie")).tag("auto")
                    Text(Napisy.t("app.themeLight", "Dzień")).tag("dzien")
                    Text(Napisy.t("app.themeDark", "Noc")).tag("noc")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowBackground(Barwy.karta)
            }

            Section {
                SuwakRozmiaru()
                    .listRowBackground(Barwy.karta)
                PodgladTekstu()
                    .listRowBackground(Barwy.karta)
            } header: {
                Text(Napisy.t("app.textSize", "Rozmiar tekstu"))
            } footer: {
                Text(NapisyPogody.t("app.a11y.sizeHint",
                                    "Tekst zmienia się w całej aplikacji, także w artykułach, od 95% do 235%.",
                                    "Text changes across the whole app, including articles, from 95% to 235%.",
                                    "Текст змінюється в усьому застосунку, зокрема в статтях, від 95% до 235%."))
            }

            Section {
                przelacznik($kontrast, Dostepnosc.kontrast, ikona: "circle.lefthalf.filled",
                            NapisyPogody.t("app.a11y.contrast", "Wysoki kontrast", "High contrast", "Високий контраст"),
                            NapisyPogody.t("app.a11y.contrastHint", "Mocniejsze kolory tekstu i wyraźniejsze ramki.",
                                           "Stronger text colours and clearer borders.", "Насиченіші кольори тексту й чіткіші рамки."))
                przelacznik($pogrubienie, Dostepnosc.pogrubienie, ikona: "bold",
                            NapisyPogody.t("app.a11y.bold", "Pogrubiony tekst", "Bold text", "Жирний текст"),
                            NapisyPogody.t("app.a11y.boldHint", "Grubsze litery w całej aplikacji.",
                                           "Heavier letters across the whole app.", "Товщі літери в усьому застосунку."))
                przelacznik($linki, Dostepnosc.podkreslLinki, ikona: "underline",
                            NapisyPogody.t("app.a11y.links", "Podkreślone linki", "Underlined links", "Підкреслені посилання"),
                            NapisyPogody.t("app.a11y.linksHint", "Linki rozpoznasz nie tylko po kolorze.",
                                           "Links stand out not only by colour.", "Посилання видно не лише за кольором."))
                przelacznik($odstepy, Dostepnosc.wiekszeOdstepy, ikona: "text.line.first.and.arrowtriangle.forward",
                            NapisyPogody.t("app.a11y.spacing", "Większe odstępy w tekście", "More space in text", "Більші відступи в тексті"),
                            NapisyPogody.t("app.a11y.spacingHint", "Więcej miejsca między wierszami, słowami i akapitami.",
                                           "More space between lines, words and paragraphs.", "Більше місця між рядками, словами й абзацами."))
                przelacznik($bezRuchu, Dostepnosc.bezAnimacji, ikona: "pause.circle",
                            NapisyPogody.t("app.a11y.motion", "Bez animacji", "No animations", "Без анімацій"),
                            NapisyPogody.t("app.a11y.motionHint", "Pasek NAJNOWSZE, płatki śniegu i sceny pogody zatrzymują się.",
                                           "The LATEST ticker, snowflakes and weather scenes stop moving.",
                                           "Стрічка НАЙНОВІШЕ, сніжинки й погодні сцени зупиняються."))
            } header: {
                Text(NapisyPogody.t("app.a11y.section", "Czytelność (WCAG 2.1)", "Readability (WCAG 2.1)", "Читабельність (WCAG 2.1)"))
            } footer: {
                Text(NapisyPogody.t("app.a11y.footer",
                                    "Aplikacja działa też z VoiceOver i z ustawieniami iPhone'a: „Większy tekst”, „Zwiększ kontrast”, „Pogrubiony tekst” i „Ogranicz ruch”.",
                                    "The app also works with VoiceOver and the iPhone settings Larger Text, Increase Contrast, Bold Text and Reduce Motion.",
                                    "Застосунок також працює з VoiceOver і налаштуваннями iPhone: «Більший текст», «Збільшити контраст», «Жирний текст» і «Зменшити рух»."))
            }

            Section {
                Button(NapisyPogody.t("app.a11y.reset", "Przywróć domyślne", "Restore defaults", "Відновити типові")) {
                    wyglad = "auto"
                    kontrast = false; pogrubienie = false; linki = false; odstepy = false; bezRuchu = false
                    UserDefaults.standard.removeObject(forKey: Dostepnosc.kluczTekstu)
                }
                .foregroundStyle(Barwy.link)
                .listRowBackground(Barwy.karta)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Barwy.tlo)
        .toolbar(.hidden, for: .navigationBar)
    }

    /// zapis przez @AppStorage, odczyt także z argumentów uruchomienia (zrzuty ekranu)
    private func przelacznik(_ zapis: Binding<Bool>, _ odczyt: Bool, ikona: String, _ tytul: String, _ opis: String) -> some View {
        Toggle(isOn: Binding(get: { zapis.wrappedValue || odczyt }, set: { zapis.wrappedValue = $0 })) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: ikona).foregroundStyle(Barwy.zloto).frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tytul).czcionka(16, .semibold).foregroundStyle(Barwy.tekst)
                    Text(opis).czcionka(13).foregroundStyle(Barwy.slaby)
                }
            }
        }
        .tint(Barwy.zloto)
        .padding(.vertical, 2)
        .listRowBackground(Barwy.karta)
    }
}

/// Rozmiar tekstu: „Jak w telefonie” albo suwak w ośmiu stopniach z mniejszą i większą literą po bokach.
/// Ten sam w „Wygląd i dostępność” i pod „Aa” w artykule.
struct SuwakRozmiaru: View {
    @AppStorage(Dostepnosc.kluczTekstu) private var tekst = Dostepnosc.jakWTelefonie

    /// obecny stopień (także z argumentów uruchomienia); tekst tylko po to, żeby zmiana odświeżyła widok
    private var biezacy: Int { tekst == Dostepnosc.jakWTelefonie ? Dostepnosc.stopien : tekst }
    private var wlasny: Binding<Bool> {
        Binding(get: { Dostepnosc.stopnie.indices.contains(biezacy) },
                set: { tekst = $0 ? 1 : Dostepnosc.jakWTelefonie })
    }
    private var wartosc: Binding<Double> {
        Binding(get: { Double(min(max(biezacy, 0), Dostepnosc.stopnie.count - 1)) },
                set: { tekst = Int($0.rounded()) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { !wlasny.wrappedValue }, set: { wlasny.wrappedValue = !$0 })) {
                Text(NapisyPogody.t("app.a11y.systemSizeToggle", "Jak w ustawieniach telefonu", "Same as phone settings", "Як у налаштуваннях телефону"))
                    .czcionka(16, .semibold).foregroundStyle(Barwy.tekst)
            }
            .tint(Barwy.zloto)
            if wlasny.wrappedValue {
                HStack(spacing: 12) {
                    Text("A").font(.system(size: 14, weight: .semibold)).foregroundStyle(Barwy.slaby).accessibilityHidden(true)
                    Slider(value: wartosc, in: 0...Double(Dostepnosc.stopnie.count - 1), step: 1)
                        .tint(Barwy.zloto)
                        .accessibilityLabel(Napisy.t("app.textSize", "Rozmiar tekstu"))
                        .accessibilityValue(Dostepnosc.opisRozmiaru(biezacy))
                    Text("A").font(.system(size: 24, weight: .semibold)).foregroundStyle(Barwy.slaby).accessibilityHidden(true)
                }
                Text(Dostepnosc.opisRozmiaru(biezacy))
                    .czcionka(15, .bold).monospacedDigit().foregroundStyle(Barwy.tekst)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Podgląd: nagłówek, akapit i link w obecnych ustawieniach.
struct PodgladTekstu: View {
    @Environment(\.podkreslLinki) private var podkresl
    @Environment(\.wiekszeOdstepy) private var odstepy

    private var akapit: AttributedString {
        var a = AttributedString(NapisyPogody.t("app.a11y.previewBody",
                                                "Wiadomości z Leszna i regionu czytasz w wybranym rozmiarze. Link wygląda tak: ",
                                                "You read news from Leszno and the region in the size you choose. A link looks like this: ",
                                                "Новини з Лешна та регіону ви читаєте у вибраному розмірі. Посилання виглядає так: "))
        var link = AttributedString("tvml.pl")
        link.link = URL(string: "https://tvml.pl/")
        a.append(link)
        return a.zPodkreslonymiLinkami(podkresl)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(NapisyPogody.t("app.a11y.preview", "Podgląd", "Preview", "Попередній перегляд").uppercased(with: Jezyk.locale()))
                .czcionka(11, .heavy).kerning(1).foregroundStyle(Barwy.slaby)
            Text(NapisyPogody.t("app.a11y.previewTitle", "Tak wygląda tekst w aplikacji", "This is how text looks in the app", "Так виглядає текст у застосунку"))
                .czcionkaNaglowka(20).foregroundStyle(Barwy.tekst)
            Text(akapit)
                .czcionka(17)
                .lineSpacing(17 * (odstepy ? 0.8 : 0.4))
                .tracking(odstepy ? 17 * 0.04 : 0)
                .foregroundStyle(Barwy.tekst)
                .tint(Barwy.link)
                .environment(\.openURL, OpenURLAction { _ in .handled })
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// Pod „Aa” w artykule: rozmiar tekstu dla całej aplikacji i dwie najczęstsze opcje czytelności.
struct PanelTekstu: View {
    @Environment(\.dismiss) private var zamknij
    @AppStorage(Dostepnosc.kluczPogrubienia) private var pogrubienie = false
    @AppStorage(Dostepnosc.kluczOdstepow) private var odstepy = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    SuwakRozmiaru().listRowBackground(Barwy.karta)
                } footer: {
                    Text(NapisyPogody.t("app.a11y.sizeHint",
                                        "Tekst zmienia się w całej aplikacji, także w artykułach, od 95% do 235%.",
                                        "Text changes across the whole app, including articles, from 95% to 235%.",
                                        "Текст змінюється в усьому застосунку, зокрема в статтях, від 95% до 235%."))
                }
                Section {
                    Toggle(NapisyPogody.t("app.a11y.bold", "Pogrubiony tekst", "Bold text", "Жирний текст"),
                           isOn: Binding(get: { pogrubienie || Dostepnosc.pogrubienie }, set: { pogrubienie = $0 }))
                        .tint(Barwy.zloto).listRowBackground(Barwy.karta)
                    Toggle(NapisyPogody.t("app.a11y.spacing", "Większe odstępy w tekście", "More space in text", "Більші відступи в тексті"),
                           isOn: Binding(get: { odstepy || Dostepnosc.wiekszeOdstepy }, set: { odstepy = $0 }))
                        .tint(Barwy.zloto).listRowBackground(Barwy.karta)
                } footer: {
                    Text(NapisyPogody.t("app.a11y.moreInMore", "Pozostałe ustawienia: Więcej → Wygląd i dostępność.",
                                        "More settings: More → Appearance and accessibility.",
                                        "Інші налаштування: Більше → Вигляд і доступність."))
                }
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 8, for: .scrollContent)
            .background(Barwy.tlo)
            .navigationTitle(Napisy.t("app.textSize", "Rozmiar tekstu"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(Napisy.t("app.done", "Gotowe")) { zamknij() }.foregroundStyle(Barwy.link)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
