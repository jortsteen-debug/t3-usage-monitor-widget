# T3 Usage Monitor Widget

Je verbruik van vandaag en je limieten per provider, altijd zichtbaar in de zijbalk van [T3 Code](https://github.com/pingdotgg/t3code). Voor Windows en Mac.

| Donker | Licht |
| --- | --- |
| ![Donker](screenshots/card-dark.png) | ![Licht](screenshots/card-light.png) |

*Voorbeeldgegevens.* Klik op een percentage om te wisselen tussen percentage, tijd tot reset en weeklimiet. Het gestreepte deel van een balk is je marge ten opzichte van een gelijkmatig tempo.

## Installeren

Je hebt alleen T3 Code Desktop nodig. De installer downloadt ongeveer 80 MB en gebruikt 160 MB schijfruimte.

**[Download de nieuwste versie](../../releases/latest)**

### Windows

1. Open `T3-Usage-Monitor-Widget-Setup.exe`. Windows kan waarschuwen omdat de app niet is ondertekend: kies **Meer informatie → Toch uitvoeren**.
2. Kies een map en klik op **Installeren**.
3. Druk in T3 Code op **Alt**, kies **View → Use Custom Frontend…**, plak het gekopieerde pad en kies **Trust and Use**.

### Mac (macOS 13 of nieuwer)

1. Open `T3-Usage-Monitor-Widget.dmg`, sleep de app naar **Apps** en open hem.
2. macOS blokkeert hem de eerste keer omdat de app niet bij Apple is aangemeld. Ga naar **Systeeminstellingen → Privacy en beveiliging** en kies **Open toch**.
3. Klik op **Installeren**.
4. Kies in T3 Code **View → Use Custom Frontend…**, plak het gekopieerde pad en kies **Trust and Use**.

## Updates

De widget kijkt elke 15 minuten of T3 Code is bijgewerkt en downloadt dan de passende kaart. T3 Code herlaadt daarna zijn venster. Is er voor een nieuwe versie nog geen kaart, dan blijft de vorige staan. GitHub bouwt de kaart voor nieuwe stabiele versies en de nieuwste nightlies, vanaf T3 Code 0.1.18.

## Verwijderen

Kies eerst in T3 Code **View → Restore Bundled Frontend**.

- **Windows:** Instellingen → Apps → T3 Usage Monitor Widget → Verwijderen.
- **Mac:** open de app, klik op **Verwijderen** en gooi de app in de prullenmand.

## Veiligheid

Een custom frontend draait met de rechten van T3 Code: hij kan je gesprekken lezen en opdrachten uitvoeren. Installeer hem alleen als je de maker vertrouwt. De widget stuurt zelf geen gegevens door. De builds worden in het openbaar door GitHub Actions gemaakt van de code in deze repository.

## Voor ontwikkelaars

| Map | Inhoud |
| --- | --- |
| `card/` | De kaart, en het script dat hem in T3 Code zet |
| `scripts/` | Bouwen van de frontend voor één T3-versie |
| `windows/`, `mac/` | De installers en hun tests |

Een wijziging in `card/` op `main` wordt automatisch gebouwd en bij iedereen bijgewerkt. Mislukt een build, dan opent GitHub een issue. Sluit dat issue om het opnieuw te proberen.

## Licentie

[MIT](LICENSE). Gebaseerd op [t3-usage-card](https://github.com/augiefra/t3-usage-card) van Eric Cologni. Niet verbonden aan T3 Tools.
