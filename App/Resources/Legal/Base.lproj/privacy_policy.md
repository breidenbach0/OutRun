# Privacy Policy

For the iOS App **PaceTrack**, hereinafter referred to as the "App".

Last updated: 30.11.2026 (DD.MM.YYYY)

**This English version is a translation provided for your convenience. Only the [German version](https://github.com/breidenbach0/PaceTrack/blob/main/App/Resources/Legal/de.lproj/privacy_policy.md) is authoritative and takes priority if the two differ. It is also shown in the App when you use the App in German.**

---

PaceTrack is built so that your workouts and routes stay yours. The provider operates no servers and has **no access to the information you record or enter in the App**. Everything is stored on your device. Data only leaves your device through Apple services you choose to use, optional community map tile servers you explicitly enable, an Endurain server you set up yourself, through files you export yourself, or when you contact the provider.

## 1. Who is responsible

> **agnoss**\
> Werkstr. 3\
> 22844 Norderstedt\
> Germany\
> Email: [support@agnoss.com](mailto:support@agnoss.com)

The provider is the controller within the meaning of the EU General Data Protection Regulation (GDPR) only for the data that actually reaches the provider, which is described in sections 9 and 10. The data you record in the App is processed on your device and, if you set one up, on your own Endurain server (see section 7). It is not accessible to the provider.

## 2. Data stored on your device

To provide its features the App stores the following data **locally on your device**:

- **Profile:** your name, and optionally your date of birth, weight, and sex. These values are used to personalize the App and to estimate values such as the energy burned during a workout.
- **Workouts:** the type, start and end time, pauses, distance, burned energy, the route as a sequence of locations, altitude, and heart rate data.
- **Planned routes:** routes you draw or import on the Explore map, stored locally as coordinate lists and metadata.
- **Preferences:** your settings, such as units, app theme, and recording options.
- **Diagnostic logs:** technical log entries the App writes while it runs, for example when a recording starts, when workouts are synchronized with Apple Health, or when errors occur. They can contain details about your workouts and your device. These entries are kept in your device's system log, which is managed by iOS and removes older entries automatically.

The provider does not receive, transmit, or have access to this information unless you send it to the provider yourself, for example as an exported file (see sections 6 and 9). The App does not synchronize your data through iCloud. It only uploads workouts to an online service if you set up your own Endurain server (see section 7).

Please note that your device's own backups, such as an iCloud Backup or a backup on your computer, may include the App's data. These backups are created and managed by Apple and by you, not by the App.

## 3. Location and motion data

To record a workout the App requests access to your device's location and, where available, its motion sensors (for example the barometric altimeter). Location data is only recorded while you record a workout. Because recording continues while the App is in the background or your device is locked, the App uses location access in the background during an active recording. Your current location can also be displayed on the map tabs while the App is open if you grant location permission. The recorded workout data is stored on your device as described in section 2.

## 4. Apple Health

If you enable the integration with Apple Health, either during setup or later in the App's settings, the App:

- **saves** your workouts, including their routes, distance, burned energy, and related samples, to Apple Health, and
- **reads** workouts and related samples (routes, heart rate, distance, burned energy, and steps) from Apple Health and imports them into the App. Depending on your choice, this includes workouts recorded by other apps. Workouts that are imported and later deleted in Apple Health are also removed from the App.

The data you share with Apple Health is stored and managed by Apple under [Apple's Privacy Policy](https://www.apple.com/legal/privacy/). You can change which data the App may access at any time in the Health app or in your device's settings.

Data obtained from Apple Health is stored only on your device. It is **not** transmitted to the provider, **not** shared with third parties, and **not** used for advertising or any purpose other than providing the App's features.

## 5. Maps, route planning, and optional external tile servers

The App uses Apple Maps (MapKit) by default to display maps, create preview images of your routes, and calculate turn-snapped paths when you enable "Snap to Paths" in the route builder. To load the map material or compute path routing, your device contacts Apple's servers and transmits the requested map area or waypoint coordinates, along with technical information such as your IP address. This processing is carried out by Apple under [Apple's Privacy Policy](https://www.apple.com/legal/privacy/). The provider receives none of this information.

Your personal movement heatmap (**My Tracks**) is computed 100% on your device from your locally stored workouts. If you explicitly opt in to **Area Movement (OSM)**, **Marked Trails** (Waymarked Trails), or the **Trails & Topo** / **Outdoor & Paths** map styles, the App downloads public map tiles from external community servers (OpenStreetMap Foundation, OpenTopoMap, CyclOSM, Waymarked Trails). Those tile servers receive your IP address and the requested map tile coordinates, without any user identifiers or workout uploads.

Route preview images and downloaded map tiles are cached locally on your device. You can clear the cache at any time in the App's settings.

## 6. Backups, route transfers, and exports

The App lets you export your workouts and saved routes as JSON files or GPX files and import such files. Exports are only created when you explicitly start them, and they are saved or shared to the location you choose. Exported files are **not encrypted** and contain the selected workouts or routes. Once you save or share an exported file, the App has no control over it, and keeping it safe is your responsibility.

In the App's settings you can also export the App's diagnostic logs as a CSV file, for example to attach them to a support request. The file contains the log entries the App wrote since it was last launched, including their time, severity, and technical context, and may contain sensitive information such as details about your workouts or your device. The App asks you to confirm before it creates the file. Like other exports, the file is **not encrypted** and is **not transmitted to the provider automatically**. It only reaches the provider if you send it yourself, in which case section 9 applies.

## 7. Optional sync with your own Endurain server

The App can upload your workouts to a server running [Endurain](https://github.com/joaovitoriasilva/endurain), a self-hosted application for analyzing workouts. This feature is turned off by default and is only used if you enter the address of a server and your credentials for it in the App's settings. The server is chosen and operated by you or by someone you trust, not by the provider, and the provider has no access to it.

- **What is sent:** each uploaded workout as a GPX file, containing its route with timestamps and altitude, its heart rate data, and its type, name, and notes, together with your API key or your username and password for signing in. The server also receives your device's IP address.
- **When:** when you tap "Sync All Workouts Now", when you sync a single workout manually, and, if you turn on "Automatically Sync New Workouts", for workouts you record after turning it on. Workouts imported from Apple Health are never uploaded.
- **Credentials:** are stored only on your device, in the iOS Keychain. They are removed when you disconnect the server or use **Reset**. If you delete the App instead, iOS may keep them in the Keychain until the App is installed and opened again, at which point they are removed.
- **Connection:** the App requires an encrypted https:// connection. An unencrypted http:// connection is only possible for servers on your local network, and the App warns you when one is used.
- **Deletion:** workouts on the server are managed there. Deleting a workout in the App, disconnecting the server, using **Reset**, or deleting the App does **not** delete copies that were already uploaded to the server.

Whoever operates the server is responsible for the processing of your data on it.

## 8. Live Activities

While you record a workout, the App can show its progress, such as duration, distance, and live pace or speed, as a Live Activity on your lock screen and in the Dynamic Island. This information is visible to anyone who can see your device. You can turn Live Activities off in your device's settings.

## 9. Contacting the provider

If you contact the provider by email at [support@agnoss.com](mailto:support@agnoss.com), the provider processes your email address, your name if you provide it, the content of your message, and any attachments, such as an exported log file, in order to answer your request. The legal basis is Art. 6(1)(b) GDPR where your request relates to your use of the App, and otherwise the provider's legitimate interest in answering inquiries and improving the App (Art. 6(1)(f) GDPR).

The provider keeps your messages for as long as they are needed to handle your request and, where your feedback is relevant to the App's further development, for that purpose. They are deleted once they are no longer needed or upon request.

## 10. Beta testing via TestFlight

If you test pre-release versions of the App through Apple's TestFlight, Apple shares certain information with the provider. This includes crash logs and usage information of the beta builds (for example installations, sessions, and technical details such as your device model and operating system version), which Apple collects automatically, as well as the feedback, comments, and screenshots you choose to submit. If you were invited by email, this information is associated with your name and email address; if you joined through a public link, your name and email address are not visible to the provider. Details are described in [Apple's TestFlight privacy information](https://www.apple.com/legal/privacy/data/en/test-flight/).

The provider uses this information solely to test, fix, and improve the App. The legal basis is the provider's legitimate interest in testing the App before release (Art. 6(1)(f) GDPR). The information is kept for as long as it is needed for the App's development and is deleted once it is no longer needed. You can stop testing at any time by leaving the beta in the TestFlight app.

## 11. Analytics

The App contains **no third-party analytics, advertising, or tracking**. The open-source libraries it includes do not transmit any data. The only usage information available to the provider is the **aggregated, anonymized analytics and crash information that Apple may make available to developers**, if you have agreed to share it. This data does not identify you individually. You can turn it off in your device's settings (Settings → Privacy & Security → Analytics & Improvements → Share With App Developers).

## 12. Data the provider does *not* collect

Apart from what is described in sections 9 to 11, the provider does not collect your name, email address, location, health data, contacts, device identifiers, advertising identifiers, or any other personal data, and does not use cookies or similar technologies to track you.

## 13. Children

The App does not collect personal data from anyone, including children. Any data a child records or enters stays on the device, and is only shared with Apple Health or an Endurain server, or exported, if this is set up on that device.

## 14. Your rights

For the data you record in the App you remain in full control:

- To delete your profile, saved routes, map tile caches, and all workouts, use **Reset** in the App's settings or delete the App from your device. Map previews and downloaded map tiles can also be cleared separately in Cache settings.
- Data you saved to Apple Health can be managed and deleted in the Health app.
- Workouts uploaded to an Endurain server are not deleted by **Reset** or by deleting the App. They can be managed and deleted on the server.
- Diagnostic logs are not removed by **Reset** or by deleting the App. iOS removes them from your device's system log automatically after some time.
- Files you exported are not affected by deleting data in the App and have to be deleted by you.

For the data the provider processes as described in sections 9 and 10, you have the right to access (Art. 15 GDPR), rectification (Art. 16 GDPR), erasure (Art. 17 GDPR), restriction of processing (Art. 18 GDPR), and data portability (Art. 20 GDPR). Where processing is based on legitimate interests, you have the right to **object** to it at any time for reasons arising from your particular situation (Art. 21 GDPR). To exercise these rights, contact the provider at [support@agnoss.com](mailto:support@agnoss.com).

You also have the right to lodge a complaint with a data protection supervisory authority (Art. 77 GDPR), in particular in the EU member state of your habitual residence or place of work.

For requests concerning data held by Apple, for example in Apple Health, please contact Apple directly using the details in [Apple's Privacy Policy](https://www.apple.com/legal/privacy/).

## 15. Changes to this policy

The provider may update this Privacy Policy from time to time, for example when features of the App change. The current version is available in the App and on [GitHub](https://github.com/breidenbach0/PaceTrack/blob/main/App/Resources/Legal/Base.lproj/privacy_policy.md), and the date at the top reflects the latest revision.

The German version of this Privacy Policy is authoritative. Versions in other languages are translations provided for information only.
