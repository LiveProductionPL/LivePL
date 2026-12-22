import SwiftUI

/// „Urządzenie LivePL” z menu przeglądarki: stan rejestracji tego iPhone'a w urzędzie.
struct WidokUrzadzenia: View {
    @ObservedObject private var u = Urzadzenie.wspolny
    @Environment(\.dismiss) private var zamknijOkno

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: ikona)
                            .font(.system(size: 34))
                            .foregroundStyle(kolor)
                            .frame(width: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tytul).font(.headline).foregroundStyle(Kolor.tekst)
                            Text(opis).font(.subheadline).foregroundStyle(Kolor.slaby)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 6)
                }
                if let blad = u.blad {
                    Section {
                        Label(blad, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Kolor.czerwony)
                    }
                }
                if let kod = u.zapis.kod, u.zapis.stan != "brak" {
                    Section {
                        wiersz(tr("Kod"), kod)
                        wiersz(tr("Klucz"), u.zapis.sprzetowy ? tr("w Secure Enclave, nie do skopiowania") : tr("programowy (bez Secure Enclave)"))
                        if let data = u.zapis.waznyDo {
                            wiersz(tr("Ważny do"), data.formatted(date: .long, time: .omitted))
                        }
                        if let raport = u.zapis.raport {
                            wiersz(tr("Ostatni kontakt"), raport.formatted(date: .abbreviated, time: .shortened))
                        }
                        if let polaczenie = u.zapis.polaczenie {
                            wiersz(tr("Połączenie"), polaczenie)
                        }
                    } footer: {
                        Text(tr("Ten sam kod widać w urzędzie LivePL, w „Urządzenia LivePL”."))
                    }
                }
                Section {
                    if u.trwa {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(tr("Rejestruję w urzędzie LivePL…"))
                        }
                    } else if u.zapis.stan == "brak" || u.zapis.stan == "odrzucony" || u.zapis.stan == "uniewazniony" {
                        Button {
                            Task { await u.zarejestruj() }
                        } label: {
                            Label(u.zapis.stan == "brak" ? tr("Zarejestruj ten iPhone") : tr("Zarejestruj ponownie"), systemImage: "checkmark.shield")
                                .font(.headline)
                        }
                    } else if u.zapis.stan == "wyslany" {
                        Button {
                            Task { try? await u.sprawdz() }
                        } label: {
                            Label(tr("Sprawdź, czy urząd zatwierdził"), systemImage: "arrow.clockwise")
                        }
                    }
                } footer: {
                    if u.zapis.stan == "brak" {
                        Text(tr("LivePL rejestruje ten iPhone sam przy uruchomieniu. Klucz powstaje w Secure Enclave i nigdy go nie opuszcza. Urząd dostaje nazwę urządzenia, wersję iOS i wersję LivePL."))
                    }
                }
            }
            .navigationTitle(tr("Urządzenie LivePL"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Gotowe")) { zamknijOkno() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func wiersz(_ nazwa: String, _ wartosc: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(nazwa).foregroundStyle(Kolor.slaby)
            Spacer(minLength: 12)
            Text(wartosc).foregroundStyle(Kolor.tekst).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private var tytul: String {
        switch u.zapis.stan {
        case "gotowe": return tr("Zarejestrowany w urzędzie LivePL")
        case "wyslany": return tr("Wniosek wysłany")
        case "odrzucony": return tr("Urząd odrzucił wniosek")
        case "uniewazniony": return tr("Rejestracja unieważniona")
        default: return tr("Niezarejestrowany")
        }
    }

    private var opis: String {
        switch u.zapis.stan {
        case "gotowe": return tr("Ten iPhone ma certyfikat „Urządzenie LivePL”, a jego klucz jest w Secure Enclave, jak TPM w komputerze.")
        case "wyslany": return tr("Urząd jeszcze nie wystawił certyfikatu. LivePL sprawdzi to sam przy następnym otwarciu.")
        case "odrzucony", "uniewazniony": return tr("Ten iPhone nie jest już zaufanym urządzeniem LivePL. Możesz zarejestrować go od nowa, z nowym kluczem.")
        default: return tr("Zarejestruj ten iPhone, żeby urząd LivePL go znał, tak jak przeglądarki LivePL na komputerach.")
        }
    }

    private var ikona: String {
        switch u.zapis.stan {
        case "gotowe": return "checkmark.shield.fill"
        case "wyslany": return "clock"
        case "odrzucony", "uniewazniony": return "xmark.shield"
        default: return "shield"
        }
    }

    private var kolor: Color {
        switch u.zapis.stan {
        case "gotowe": return Kolor.ok
        case "odrzucony", "uniewazniony": return Kolor.czerwony
        default: return Kolor.slaby
        }
    }
}
