import SwiftUI

/// Menu przeglądarki (jak ⋮ w LivePL na Windows): na ekranie Start w nagłówku, na otwartej stronie w menu ⋯.
struct MenuPrzegladarki: View {
    @EnvironmentObject private var p: Przegladarka

    var body: some View {
        Button { p.nowaKarta() } label: {
            Label(tr("Nowa karta"), systemImage: "plus.square.on.square")
        }
        Button { p.pokazListeKart = true } label: {
            Label(tr("Otwarte karty"), systemImage: "square.on.square")
        }
        Button { p.dodawanaStrona = MojaStrona(adres: "", nazwa: "") } label: {
            Label(tr("Dodaj stronę do Moich stron"), systemImage: "plus")
        }
        Divider()
        Picker(selection: $p.motyw) {
            Label(tr("Automatycznie, jak telefon"), systemImage: Motyw.auto.symbol).tag(Motyw.auto)
            Label(tr("Dzień"), systemImage: Motyw.dzien.symbol).tag(Motyw.dzien)
            Label(tr("Noc"), systemImage: Motyw.noc.symbol).tag(Motyw.noc)
        } label: {
            Label(tr("Wygląd"), systemImage: "circle.lefthalf.filled")
        }
        .pickerStyle(.menu)
        Menu {
            ForEach(p.widoczneProgramy) { program in
                Toggle(program.krotkaNazwa, isOn: Binding(get: { p.naPasku(program) },
                                                          set: { tak in withAnimation(.snappy) { p.ustawNaPasku(program, tak) } }))
            }
        } label: {
            Label(tr("Ikony na dolnym pasku"), systemImage: "dock.rectangle")
        }
        Divider()
        if DomyslnaPrzegladarka.dostepna {
            Button { p.pokazDomyslna = true } label: {
                Label(tr("Ustaw jako domyślną przeglądarkę"), systemImage: "globe")
            }
        }
        Button { p.pokazUrzadzenie = true } label: {
            Label(tr("Urządzenie LivePL"), systemImage: "iphone")
        }
        Button { p.pokazCertyfikat = true } label: {
            Label(tr("Certyfikat LivePL dla iPhone'a"), systemImage: "checkmark.shield")
        }
        Button { p.pokazInformacje = true } label: {
            Label(tr("O programie"), systemImage: "info.circle")
        }
        Button(role: .destructive) { p.pokazCzyszczenie = true } label: {
            Label(tr("Wyczyść dane przeglądania…"), systemImage: "trash")
        }
    }
}

/// Okna otwierane z menu przeglądarki; podpięte raz, w głównym widoku.
struct OknaMenuPrzegladarki: ViewModifier {
    @EnvironmentObject private var p: Przegladarka

    func body(content: Content) -> some View {
        content
            // LivePL ufa naszym certyfikatom sam (NaszeCA.swift). Certyfikat w całym iPhonie przyda się tylko innym
            // aplikacjom, a iOS pozwala go dodać wyłącznie przez Ustawienia z pliku pobranego w Safari.
            .alert(tr("Certyfikat dla całego iPhone'a"), isPresented: $p.pokazCertyfikat) {
                Button(tr("Pobierz w Safari")) {
                    if let url = URL(string: "https://cert.livepl.eu/ca/livepl-root-ca-r1.cer") {
                        UIApplication.shared.open(url)
                    }
                }
                Button(tr("Anuluj"), role: .cancel) {}
            } message: {
                Text(tr("LivePL ufa certyfikatom LivePL sam i niczego nie trzeba instalować. Certyfikat w iPhonie przyda się tylko innym aplikacjom, np. Poczcie Apple przy podpisanych mailach.\n\niOS pozwala go dodać tylko przez Ustawienia: Safari pobierze certyfikat, potem Ustawienia → Pobrany profil → Instaluj, a na koniec Ogólne → To urządzenie → Ustawienia zaufania certyfikatów → włącz „LivePL Root CA R1”."))
            }
            // iOS nie pozwala aplikacji samej zostać domyślną przeglądarką: wybiera się ją w Ustawieniach
            .alert(tr("Domyślna przeglądarka"), isPresented: $p.pokazDomyslna) {
                Button(tr("Otwórz Ustawienia")) { DomyslnaPrzegladarka.otworzUstawienia() }
                Button(tr("Anuluj"), role: .cancel) {}
            } message: {
                Text(tr("W Ustawieniach stuknij „Domyślna przeglądarka” i wybierz LivePL. Linki z innych aplikacji, np. z poczty albo Messengera, otworzą się wtedy w LivePL."))
            }
            .confirmationDialog(tr("Wyczyścić dane przeglądania?"), isPresented: $p.pokazCzyszczenie, titleVisibility: .visible) {
                Button(tr("Wyczyść i zamknij karty"), role: .destructive) { p.wyczyscDane() }
                Button(tr("Anuluj"), role: .cancel) {}
            } message: {
                Text(tr("Wylogujesz się ze wszystkich stron, także z Poczty, a otwarte karty się zamkną. Moje strony i wygląd zostają."))
            }
            .sheet(isPresented: $p.pokazInformacje) {
                OProgramie()
            }
            .sheet(isPresented: $p.pokazUrzadzenie) {
                WidokUrzadzenia()
            }
    }
}

/// LivePL jako domyślna przeglądarka iPhone'a. Działa dopiero z uprawnieniem Apple com.apple.developer.web-browser,
/// dlatego pozycja w menu jest tylko przy LivePLDomyslnaPrzegladarka = true w Info.plist (project.yml)
/// albo w zrzutach z symulatora (-pokazDomyslna YES).
enum DomyslnaPrzegladarka {
    static var dostepna: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "LivePLDomyslnaPrzegladarka") as? Bool) == true
            || UserDefaults.standard.bool(forKey: "pokazDomyslna")
    }

    /// Strona LivePL w Ustawieniach; z uprawnieniem Apple jest na niej „Domyślna przeglądarka”.
    @MainActor
    static func otworzUstawienia() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

extension View {
    func oknaMenuPrzegladarki() -> some View {
        modifier(OknaMenuPrzegladarki())
    }
}

struct OProgramie: View {
    @Environment(\.dismiss) private var zamknijOkno

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 10) {
                        Image("Wstega").resizable().scaledToFit().frame(width: 88, height: 64)
                        HStack(spacing: 0) {
                            Text("Live").foregroundStyle(Kolor.tekst)
                            Text("PL").foregroundStyle(Kolor.czerwony)
                        }
                        .font(.system(size: 28, weight: .bold))
                        Text(tr("Przeglądarka · wersja \(Bundle.main.wersjaLivePL)"))
                            .font(.subheadline)
                            .foregroundStyle(Kolor.slaby)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
                Section {
                    Text(tr("Tłumaczenie stron i Twoje dane (Moje strony, logowania, karty) zostają w tym telefonie. LivePL ufa certyfikatom urzędu LivePL tylko na naszych stronach."))
                        .font(.subheadline)
                        .foregroundStyle(Kolor.slaby)
                }
                Section {
                    Link(destination: URL(string: "https://livepl.eu/")!) {
                        Label(tr("Strona LivePL"), systemImage: "globe")
                    }
                    Link(destination: URL(string: "https://github.com/LiveProductionPL/LivePL")!) {
                        Label(tr("Kod źródłowy (licencja MIT)"), systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                } footer: {
                    Text("© 2026 Live Production · Karol Kowalski")
                }
            }
            .navigationTitle(tr("O programie"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Gotowe")) { zamknijOkno() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
