# Famical

Famical is a native SwiftUI family calendar for iPad and iPhone, built for iOS/iPadOS 15 and later. It reads Apple Calendar events and Apple Reminders directly on the device through EventKit; calendar and reminder data is not sent to Famical servers.

The compact display is designed for a wall-mounted iPad, including iPad Air 2 on iPadOS 15, and adapts to iPhone. Choose Columns, People, or Timeline view; filter by family member; and configure the visible date range and calendars in Settings. The 3-day, 7-day, and week settings control how many columns fit across the screen; all three views scroll through a 14-day horizon.

## Features

- Read selected Apple calendars and reminder lists on-device, with controls to enable sources and assign default family members.
- Match people from calendar/list defaults and names, aliases, or tags in event and reminder titles and notes, including shared-reminder assignees. Filter the header by multiple family members and by events, reminders, or both.
- Display birthdays at the top of each day, show multi-day events on every day they span, and include start and end times.
- Highlight waste-bin events and reminders in orange. `Blaue Tonne`, `Gelbe Tonne`, and `Restabfalltonne` (`Schwarze Tonne`) show blue, yellow, and black bin icons respectively. `Tonne` and `Mülltonne` show a neutral icon. All names work in singular or plural, regardless of capitalization.
- Place timed reminders at their due time alongside calendar events. Date-only, overdue, and optionally undated reminders appear in the all-day area; undated reminders are off by default.
- Tint single-person and whole-family cards; show multi-person assignments with member labels.
- Show a daily weather forecast for the visible dates when optional location access is allowed. Famical uses Core Location and Open-Meteo; coordinates are sent to Open-Meteo to request the forecast.
- Keep the screen awake for wall display, refresh automatically, and switch between light and dark appearance.
- Run in demo mode before permissions are granted or when demo mode is enabled in Settings.

Default family members are Alle, Adrian, Keno, Papa, Mama, and Sienna. Names, colors, aliases, and order can be edited in Settings.

## Optional shopping budget

1. Create one **incomplete** Apple reminder titled `shopping` in a list synced to the Famical device. Leave it undated and put only the remaining balance in **Notes**, e.g. `127,35 €`, `50` or `0`.
2. Grant Famical Reminders access, enable that list under **Einstellungen → Apple Kalender & Erinnerungen** and turn on **Anzeige & Wand-Modus → Shopping-Budget anzeigen**. Demo mode must be off. You can leave **Erinnerungen ohne Datum anzeigen** off.
3. Update the same note each day. Once the change syncs, Famical refreshes via EventKit; use the refresh arrow to reload manually.

The card stays at the bottom right in every calendar view, independent of filters. It replaces the reminder's normal calendar entry. The card is green above €50, orange from €0.01 to €50, and red with **Aufgebraucht** at or below zero. Negative balances such as `-7,30 €` keep their minus sign. After 30 hours without an edit, the card turns gray and shows **Stand veraltet**. Missing, duplicate or invalid entries never count as zero. Famical does not reset the balance at month-end, connect to a bank or send messages.

## Optional heat pump status (Wolfmon)

In **Einstellungen → Wärmepumpe (Wolfmon)**, turn on **Wärmepumpenstatus anzeigen** and enter your Wolfmon web address with `http://` or `https://`. Demo mode must be off, and Wolfmon must provide `GET /api/badge`. Allow local network access if iPadOS asks.

The card sits at the bottom left: green when all is well, orange for data collection problems or an unreachable Wolfmon, and red for heat pump alerts. Tapping it opens Wolfmon in an in-app Safari sheet. The status refreshes about every 5 minutes. Plain `http://` works with IP addresses, `.local` and single-word host names.

## Install from scratch on iPad / iPhone (via TrollStore — recommended for iPadOS 15 wall displays)

TrollStore is ideal for a wall-mounted iPad Air 2: Famical stays installed permanently, with no seven-day refresh, VPN, or Apple Account sign-in. TrollStore supports iOS/iPadOS 15.2–15.8.8, 16.0–16.6.1, the 16.7 release candidate, and 17.0 when installed with `TrollRestore`. See the [full TrollStore compatibility table](https://ios.cfw.guide/installing-trollstore/). Public iOS/iPadOS 16.7 and later, and 17.0.1 and later, are not supported by TrollStore; use SideStore instead.

1. **Requirements:** A supported iPad or iPhone, a Mac/Windows/Linux computer, a USB cable, and Apple's **Tips** app installed on the device. If Tips was removed, reinstall it from the App Store.
2. **Temporarily turn off Find My:** On the device, open **Settings → [Your Name] → Find My → Find My iPad/iPhone** and turn it off. If the Apple Account row is grayed out, allow account changes at **Settings → Screen Time → Content & Privacy Restrictions → Account Changes → Allow**, or temporarily disable the restrictions.
3. **Inject TrollHelper with `TrollRestore`:** Connect the device to the computer over USB, unlock it, accept **Trust This Computer**, and make sure Finder detects it (on Mac). Download [`TrollRestore`](https://github.com/JJTech0130/TrollRestore/releases), such as `TrollRestore_macOS_arm64.zip` for an Apple Silicon Mac, extract it, and run TrollRestore. If macOS blocks it, click **Done** (not **Move to Trash**) and allow it under **System Settings → Privacy & Security → Open Anyway**. Alternatively, in Terminal run `xattr -d com.apple.quarantine /path/to/TrollRestore`, replacing the path with the extracted executable's path. When prompted for the system app name, enter `Tips` and press Enter. Wait for the device to reboot automatically.
4. **Install TrollStore and its Persistence Helper:** After the reboot, open **Tips → Install TrollStore**; the device will respring. Then open **TrollStore → Settings → Install Persistence Helper → Tips** so installed apps can survive reboots.
5. **Turn Find My back on:** Re-enable Find My iPad/iPhone and restore any Screen Time restrictions you changed.
6. **Install Famical:** Open Safari on the device and download the latest [`Famical.ipa`](https://github.com/schdief/famical/releases/latest/download/Famical.ipa). Share the downloaded file to **TrollStore → Install**, or open **TrollStore → + → Install IPA File** and select `Famical.ipa` from Downloads. Open Famical, tap **Connect** (or **Verbinden**) to grant Calendar and Reminders access, then configure calendars and family members in Settings.
7. **Update Famical:** Download the latest `Famical.ipa` and install it through TrollStore without deleting Famical first. Your settings and permissions are preserved.

## Install from scratch on iPad / iPhone (via SideStore)

A Mac is needed for the initial SideStore setup. A free Apple Account is sufficient; a paid Apple Developer Program membership is not required.

1. **Requirements:** A Mac, USB cable, free Apple Account, and an iPhone or iPad running iOS/iPadOS 15 or later. If Screen Time or parental controls are enabled, you may need to disable them temporarily during setup.
2. **Install LocalDevVPN:** Install **LocalDevVPN** from the App Store on the device and allow its local VPN configuration when prompted.
3. **Install SideStore with `iloader`:** Download and open [`iloader`](https://sidestore.io/) on the Mac. Connect the device over USB, unlock it, and accept **Trust This Computer**. Follow `iloader` to install SideStore and create and transfer the pairing file.
4. **Trust the developer profile:** On the device, open **Settings → General → VPN & Device Management** and trust your Apple Account/developer profile. It appears after SideStore is installed. On iOS/iPadOS 16 and later, also enable **Settings → Privacy & Security → Developer Mode** and restart the device. iOS/iPadOS 15 has no Developer Mode switch and does not need it.
5. **Connect LocalDevVPN and sign in to SideStore:** Turn on LocalDevVPN. Keep it on whenever SideStore installs, updates, or refreshes apps. Open SideStore, select the transferred pairing file if prompted, and sign in with your Apple Account.

   **Anisette troubleshooting:** On older or low-RAM devices such as iPad Air 2, turn off **On-Device Anisette** before signing in to avoid login crashes. If SideStore reports `ADI native error (-45063)` or `HTTP error (401)`, open **SideStore → Settings → Anisette**, turn off **On-Device Anisette**, and enter an external Anisette server such as `https://mac-ani.jkcoxson.com`. If needed, run **Fetch & Save Overrides**. This uses a third-party service; only use one you trust.
6. **Add the Famical source:** In SideStore, go to **Sources → +**, add `https://schdief.github.io/famical/altstore-source.json`, open Famical in the source, and tap **Install**.
7. **Set up Famical:** Open Famical and tap **Connect** to grant Apple Calendar and Reminders access. Location access is optional and enables the weather forecast. Use the gear button to select calendars, assign default family members, and choose the view and date range.
8. **Updates and the seven-day refresh:** Turn on LocalDevVPN, open **SideStore → My Apps**, and pull down to refresh the list. Tap **Update** next to Famical when an update is available, or use **Refresh All**. Apps installed with a free Apple Account must be refreshed at least every seven days. You can optionally automate this refresh on the device.

## Other installation options

- **AltStore Classic:** Add `https://schdief.github.io/famical/altstore-source.json` under **Browse → Sources → +**, then install Famical. You can also import `Famical.ipa` from the GitHub Releases page.

The latest unsigned IPA is available from [GitHub Releases](https://github.com/schdief/famical/releases). The AltStore/SideStore source is published at <https://schdief.github.io/famical/altstore-source.json>.

## Build and release

The GitHub Actions workflow [Build iPad app and publish IPA](.github/workflows/ios-ipa.yml) runs on `macos-15`. It generates the Xcode project with XcodeGen, runs the iPad Simulator tests, builds an unsigned arm64 `Famical.ipa`, and publishes it as a GitHub Release. The Pages workflow publishes the AltStore/SideStore `altstore-source.json` at the source URL above. No local Xcode installation is needed to download and install a published release.

For local development on a Mac with Xcode installed:

```sh
cd ios
brew install xcodegen
xcodegen generate
xcodebuild test -project Famical.xcodeproj -scheme Famical \
  -destination 'platform=iOS Simulator,name=iPad (10th generation)' \
  CODE_SIGNING_ALLOWED=NO
```
