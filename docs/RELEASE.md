# OpenMeeting naar interne testers brengen

OpenMeeting gebruikt op beide platforms de vaste app-ID `io.ontola.openmeeting` en de winkelnaam **OpenMeeting**. De iOS-build gaat naar een interne TestFlight-groep. De Android-build gaat naar de interne testtrack van Google Play.

## Eenmalig inrichten

| Platform | Account van Ontola | Repository secrets in `ontola/openmeeting` |
| --- | --- | --- |
| Apple | Registreer de bundle-ID in Apple Developer, maak de iOS-app in App Store Connect aan en maak een interne TestFlight-groep met de gewenste App Store Connect-gebruikers. Geef de API-sleutel toegang tot de app, distributiecertificaten en provisioningprofielen. | `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_PRIVATE_KEY` (de volledige P8-inhoud) |
| Google | Maak de app in Play Console aan, activeer Play App Signing en geef de serviceaccount toegang tot de interne testtrack van deze app. Maak een interne testerlijst of Google-groep. | `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `PLAY_SERVICE_ACCOUNT_JSON` (de serviceaccount-JSON) |

Joep maakt voor OpenMeeting een eigen PKCS12-uploadsleutel en bewaart de keystore en het wachtwoord in de organisatiekluis. Dezelfde wachtwoordwaarde geldt voor de keystore en de sleutel. Play beheert de uiteindelijke app-signingsleutel. Bijvoorbeeld, vanuit een afgeschermde map buiten het project:

```sh
umask 077
keytool -genkeypair -storetype PKCS12 -keystore openmeeting-upload.p12 \
  -alias openmeeting-upload -keyalg RSA -keysize 2048 -validity 10000
base64 < openmeeting-upload.p12 | gh secret set ANDROID_KEYSTORE_BASE64 -R ontola/openmeeting
```

Voer de overige waarden via GitHub Actions secrets of via de verborgen invoer van `gh secret set` in. Houd sleutelbestanden buiten Git, logs en artifacts. Geef bij de winkelrecords de werkende publieke privacy- en support-URL op. De [Nederlandse winkelteksten](store/vermelding-nl.md) en [conceptantwoorden over privacy](store/privacy-nl.md) horen bij deze bèta.

## Een build starten

Start in GitHub **Actions** de workflow voor TestFlight of Google Play via **Run workflow** op `main`. Het veld `ref` kiest de OpenMeeting-broncode, `atomic_server_ref` kiest het naastgelegen Atomic-project. Voorbeeld met de gecontroleerde commit van de gedeelde code:

```sh
atomic_ref=a38deb49f532facea9cbade6d9123665c4309374
gh workflow run ios-testflight.yml -R ontola/openmeeting --ref main \
  -f ref=main -f atomic_server_ref="$atomic_ref"
gh workflow run android-play.yml -R ontola/openmeeting --ref main \
  -f ref=main -f atomic_server_ref="$atomic_ref"
```

Beide workflows gebruiken dezelfde vaste Atomic-commit uit `claude/project-thread-j14ke2`. Deze bevat `atomic_embed`, `atomic_sync`, `atomic_sync_flutter` en `atomic_sync_ui`. Alleen een handmatige run van de actuele `main` met die exacte Atomic-commit kan ondertekenen. Controleer bij een update de afhankelijkheden en wijzig de standaardwaarde, de checkout en de controle op de commit in beide workflows tegelijk. Test Android en iOS opnieuw voordat je de wijziging samenvoegt.

| Resultaat in de samenvatting van de run | Vervolg |
| --- | --- |
| iOS zonder volledige ondertekengegevens, of een broncombinatie voor validatie | Download `OpenMeeting-ios-unsigned` om de gebouwde Runner.app te inspecteren. Voor installatie via TestFlight is de ondertekende run nodig. |
| iOS met de drie Apple-secrets op de goedgekeurde broncombinatie | Wacht in App Store Connect op verwerking van het buildnummer. Controleer waarschuwingen voor privacy en export. Koppel de verwerkte build aan de interne groep en controleer de installatie in TestFlight. |
| Android-controlebuild | De AAB is met een debugsleutel getekend voor technische controle. Gebruik voor Play de build met de OpenMeeting-uploadsleutel. |
| Android met de drie sleutel-secrets, zonder Play-serviceaccount | Download de met de eigen uploadsleutel getekende AAB. Voor de eerste publicatie kan Play Console een handmatige upload naar **Intern testen** vereisen. |
| Android met alle vier secrets op de goedgekeurde broncombinatie | Controleer in Play Console het versienummer en de status op **Intern testen**. Selecteer de testerlijst en deel de deelname-URL met die testers. |

In beide workflows is het buildnummer het aantal minuten sinds de Unix-epoch. Kies voor een nieuwe upload een latere minuut dan de vorige upload op dat platform. Wijzig de zichtbare appversie in `pubspec.yaml`, bijvoorbeeld van `version: 0.1.0+1` naar `version: 0.1.1+1`. CI vult het buildnummer achter het plusteken in met `--build-number`.

## Lokaal bouwen op een Mac

Gebruik Flutter 3.44.7, Node 22, pnpm 11.10.0, Rust en voor iOS Xcode 27.2 en CocoaPods. Android gebruikt JDK 17 en NDK 28.2.13676358. Installeer deze versie vóór de build. De Dart-hook voor `webcrypto` bouwt zelfstandig een native bibliotheek en kiest deze NDK via `pubspec.yaml`. Houd die instelling gelijk aan Gradle en de workflow. `android/verify_bundle.py` controleert de 16 kB-uitlijning van de uiteindelijke bibliotheken. Maak aparte worktrees onder dezelfde tijdelijke map, zodat het app-project de drie Flutter-pakketten via `../atomic-server` vindt. De bestaande checkout van de ontwikkelaar blijft buiten deze build.

```sh
beta=$(mktemp -d)
gh repo clone ontola/openmeeting "$beta/openmeeting.git" -- --bare
git clone --bare https://github.com/ontola/atomic-server.git "$beta/atomic-server.git"
git -C "$beta/openmeeting.git" worktree add --detach "$beta/openmeeting" main
git -C "$beta/atomic-server.git" worktree add --detach "$beta/atomic-server" \
  a38deb49f532facea9cbade6d9123665c4309374
cd "$beta/openmeeting"
export FLUTTER_SWIFT_PACKAGE_MANAGER=false
rustup target add aarch64-apple-ios aarch64-linux-android
bash scripts/build_embed.sh
flutter pub get
build_number=$(( $(date +%s) / 60 ))
flutter build ios --release --no-codesign --build-number="$build_number"
```

Voor een handmatige TestFlight-upload open je `ios/Runner.xcworkspace` in deze worktree. Kies bij Runner het Ontola-team en het generieke iOS-toestel, controleer versie en buildnummer en kies **Product → Archive**. Selecteer in Organizer **Distribute App → TestFlight Internal Only**. De CI-route gebruikt daarvoor [het tijdelijke certificaat en profiel](../ios/testflight.py) en [de exportstappen](../.github/workflows/ios-testflight.yml). Laat de teamkeuze lokaal. Een bestaande testinstallatie kan via de interne groep worden bijgewerkt.

Voor Android zet je in de genegeerde `android/key.properties` de vier velden `storeFile` (absoluut pad naar de OpenMeeting-keystore), `storePassword`, `keyAlias` en `keyPassword`. Beperk de leesrechten tot je eigen account. Met dezelfde editor-assets en pakketten als hierboven:

```sh
flutter build appbundle --release -Popenmeeting.storeRelease=true \
  --target-platform android-arm64 --build-number="$build_number"
bundle=build/app/outputs/bundle/release/app-release.aab
jarsigner -verify "$bundle"
python3 android/verify_bundle.py "$bundle"
keytool -printcert -jarfile "$bundle"
```

Vergelijk de SHA-256-vingerafdruk met het **uploadcertificaat** bij Play App Signing. Upload de AAB uitsluitend naar **Intern testen**. Verifieer op beide platforms de winkelinstallatie met de [praktijktest op iPhone en Android](store/vermelding-nl.md#wat-te-testen). Noteer de buildnummers, toestellen en resultaten. Bevestig de exportvragen voor de ingebouwde cryptografie en de distributielanden van deze build voordat Apple de build vrijgeeft.

## Zodra pushmeldingen deel uitmaken van de app

Na de samenvoeging van [OpenMeeting #3](https://github.com/ontola/openmeeting/pull/3) maakt Joep het Firebase-project voor OpenMeeting. Injecteer dan per build de Android- en iOS-configuratie vanuit secrets, activeer op iOS Push Notifications en de achtergrondmodus `remote-notification`, en koppel de APNs-sleutel aan Firebase. Werk de privacyantwoorden vóór de eerstvolgende distributie bij.
