# Dantherm Control til iPhone & iPad

En rigtig iOS-app til [Dantherm Control](https://github.com/MRDonnii/dantherm-control) (Studio v3), bygget til at installere direkte fra din egen Mac med et **gratis Apple ID** (eller betalt Apple Developer-konto).

> **Uofficielt fællesskabsprojekt.** Ikke udviklet, godkendt eller understøttet af Dantherm Group.

## Funktioner

- **Studio v3 i fuld skærm:** Din kendte Dantherm Control-webflade med permanent login, download af diagnostik/rapporter til Filer, eksterne links i Safari-sheet og iPad-tastaturgenveje (`⌘R`, `⌘,`, `⌘L`, `⌘1–5`).
- **Automatisk hjemme / udefra:** Prøver dit lokale netværk først (2 s) og skifter automatisk til din eksterne adresse (fx Tailscale HTTPS), når du er ude — og skifter stille tilbage til LAN, når du kommer hjem (`NWPathMonitor`).
- **Face ID / Touch ID-lås:** Valgfri låseskærm i eget vindue over hele appen, inkl. skjuling i app-skifteren.
- **Widgets (hjemmeskærm, låseskærm & StandBy):**
  - *Small, Medium og Large* med live blæsertrin, ude/indblæsning/udsugning/afkast, varmegenvinding %, CO₂, fugt, eftervarme og frostlås — samt interaktive knapper (**Quick Boost**, **Pejs**, **Bål i haven**, **Auto**) direkte på widgetten.
  - *Låseskærm & StandBy* (Inline, Circular, Rectangular) med Smart Stack-relevans ved alarmer, frostlås eller aktive hurtigtilstande.
- **Kontrolcenter (iOS 18+), Siri & Genveje:**
  - Toggles i Kontrolcenter / på låseskærm / Action Button for **Quick Boost**, **Pejs** og **Bål i haven**, plus genvej til at åbne en valgt fane.
  - Danske Siri-kommandoer ud af boksen: *"Status på Dantherm"*, *"Start Quick Boost i Dantherm"*, *"Start pejs i Dantherm"*, *"Bål i haven i Dantherm"*, *"Sæt Dantherm på auto"*.

## Krav

- Mac med **Xcode 16+** og **Homebrew** (`xcodegen` installeres automatisk af scriptet, hvis det mangler).
- iPhone eller iPad med **iOS 17.0+** (Kontrolcenter-knapper kræver **iOS 18.0+**).
- En **Dantherm Control**-gateway (`v1.14.0-beta.55` eller nyere anbefales for fuld Dynamic Island-tilpasning).

## Kom i gang på din Mac

1. **Klon projektet:**
   ```bash
   git clone https://github.com/MRDonnii/dantherm-control-ios.git
   cd dantherm-control-ios
   ```
2. **Log ind med dit Apple ID i Xcode (engangs-trin):**
   Åbn Xcode → **Settings → Accounts → + → Apple ID** og log ind (gratis Apple ID virker fint).
3. **Klargør iPhone/iPad (engangs-trin):**
   - Forbind enheden med kabel til Mac'en, lås den op og vælg **Stol på**.
   - Slå **Udviklertilstand** til på iPhone under *Indstillinger → Anonymitet og sikkerhed → Udviklertilstand*.
   - *(Valgfrit)* Åbn *Xcode → Window → Devices and Simulators* og slå **Connect via network** til, så fremtidige opdateringer kan køre trådløst over Wi-Fi.
4. **Byg og installér med én kommando:**
   ```bash
   ./tools/reinstall.sh
   ```
   Første gang skal du godkende udviklerprofilen på iPhone under *Indstillinger → Generelt → VPN og enhedsadministration*.

### Nyttige flag til `tools/reinstall.sh`

- `./tools/reinstall.sh --unsigned` — tjekker at hele projektet bygger uden signering.
- `./tools/reinstall.sh --test` — kører alle enhedstests (`DanthermControlTests`) i iOS-simulator.
- `./tools/reinstall.sh --device "Min iPhone"` — vælger en bestemt enhed.
- `./tools/reinstall.sh --no-install` — bygger og laver `build/DanthermControl.ipa` uden at installere.

### Gratis Apple ID (7-dages fornyelse)

Med et gratis Apple ID udløber profilen efter 7 dage. Kør blot `./tools/reinstall.sh` igen (fx én gang om ugen), så får appen 7 nye dage. Dit lokale, unikke bundle-id gemmes automatisk i `.local.env` (ignoreret af git), så **login, adresser og API-nøgle i Keychain bevares** hver gang.

*(Bemærk: Et gratis Apple ID tillader højst 3 egen-installerede apps ad gangen pr. iPhone, og Apple understøtter ikke fjern-push/APNs uden en betalt Apple Developer-konto.)*

## Opsætning i appen

1. Indtast din **hjemmeadresse** (fx `http://dantherm.local:8080` eller din Pi's lokal-IP) og eventuelt din **udeadresse** (fx Tailscale HTTPS `https://dantherm.example.ts.net`).
2. **Log ind som normalt i appen:** Widgets, Kontrolcenter og Siri aktiveres automatisk ud fra dit login (appen gemmer login-sessionen sikkert i enhedens nøglering og opretter ved administrator-login automatisk én enhedsnøgle med rettigheden `control`). Du behøver ikke oprette eller kopiere nøgler manuelt.
3. *(Valgfrit)* Slå **Face ID-lås** til under *Sikkerhed*.

## Projektstruktur

- `project.yml` — XcodeGen-specifikation (`.xcodeproj` genereres lokalt og ligger ikke i git).
- `Shared/` — Fælles data-, API-, Keychain-, App Group- og AppIntents-lag.
- `DanthermControl/` — Hovedapp: `NWPathMonitor`, Face ID-lås, `WKWebView` + JS-bro, opsætningsguide og indstillinger.
- `Widgets/` — Hjemmeskærms-, låseskærms- og StandBy-widgets + iOS 18 Kontrolcenter-knapper.
- `DanthermControlTests/` — Enhedstests.
- `tools/reinstall.sh` — Automatisk byg, test og installation fra Mac.
