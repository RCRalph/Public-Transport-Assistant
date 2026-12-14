# Public-Transport-Assistant

Project for mobile systems

## Requirements

### Must

- Wyświetlanie przystanków na przesuwanej mapie, na początek mapa jest wyśrodkowana na pozycji telefonu
- Kliknięcie przystanku wyznacza optymalną trasę do niego
- Można wybrać przystanki początkowe i końcowe z listy oraz wyszukać je za pomocą POI / wybrać na mapie.
- Przed przesiadką pojawia się powiadomienie, po naciśnięciu którego wyświetlają się instrukcje jak się przesiąść.
- Aplikacja powinna przechowywać historię podróży oraz pamiętać aktualnie wykonywaną podróż.

### Can

- Pokazanie opóźnienia aktualnego przejazdu na podstawie aktualnej lokalizacji telefonu.

## Project status updates
#### 19.10.2026 - 25.10.2026
- Worked on IDE and initial project setup

#### 26.10.2026 - 01.11.2026
- Performed final touches and tests for https://github.com/RCRalph/TravelTimer, which will serve as public transport routes dataset

#### 02.11.2026 - 08.11.2026
- Replaced default application with map screen
- Added stop groups to map screen as dots

#### 09.11.2026 - 15.11.2026
- Initial work on displaying device location and orientation

#### 16.11.2026 - 22.11.2026
- Added following user location with ability to manually browse the map

#### 23.11.2026 - 29.11.2026
- Added UI for selecting route

#### 30.11.2026 - 06.12.2026
- Updated stop listing to show actual stops
- Changed default origin stop to be the closest one

#### 07.12.2026 - 13.12.2026
- Added route searching
- Added route display on the map

#### 14.12.2026 - 20.12.2026
- Updated route search to accept neighboring stops
- Installed on mobile device

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
