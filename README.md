# PaceTrack

PaceTrack is an open-source, privacy-first iOS app for recording and exploring your outdoor workouts and routes. It supports running, walking, hiking, cycling, and skating, with everything stored locally on your device.

PaceTrack is maintained by **agnoss** and is an independent fork of [OutRun](https://github.com/timfraedrich/OutRun), licensed under the GNU General Public License v3.0 (GPL-3.0).

## Features

- **Privacy-first & on-device:** Everything stays on your device with no accounts, ads, or tracking. Optional external map and community heatmap layers are strictly opt-in, with built-in cache clearing.
- **Workout recording:** Record running, walking, hiking, cycling, and skating sessions with GPS tracking, barometer elevation, manual workout entry, and selectable live pace/speed display (`Automatic`, `Pace`, or `Speed`).
- **Live Activities:** Follow active recordings on the Lock Screen and in the Dynamic Island with live duration, distance, and live pace/speed.
- **Explore Map & heatmaps:** Browse your personal on-device workout heatmap, optional community heatmap/trail overlays, and unified map styles shared seamlessly with the Training tab.
- **Route Builder & Follow Route:** Create custom routes directly on the map, import or export routes as GPX/JSON via the iOS share sheet, and follow a planned or recorded route during training.
- **Home feed, filter & analytics:** Filter your Home workout feed by workout type, inspect detailed charts, splits, and route maps, browse workouts in a calendar, and edit workouts afterwards.
- **Unified themes & dynamic icons:** Choose between `Emerald`, `Ice`, `Electric`, and `Fire` themes that adapt the entire app accent color, map heatmaps, theme-synced white app icons, and personalised empty-state illustrations.
- **Apple Health & backups:** Synchronise workouts in both directions with Apple Health and export or restore full GPX/JSON backups.

## Building from Source

1. Clone the repository:
   ```bash
   git clone https://github.com/breidenbach0/PaceTrack.git
   cd PaceTrack
   ```
2. Open `OutRun.xcodeproj` in Xcode (or build from the command line targeting an iOS Simulator):
   ```bash
   xcodebuild -project OutRun.xcodeproj -scheme OutRun -destination "platform=iOS Simulator,name=iPhone 17 Pro" build
   ```
3. To run the `OutRunCore` Swift package unit tests:
   ```bash
   xcodebuild test -project OutRun.xcodeproj -scheme OutRunCore -destination "platform=iOS Simulator,name=iPhone 17 Pro"
   ```

## Feedback & Contributions

PaceTrack is open-source and welcomes bug reports, feature ideas, and pull requests:

- **Report issues or suggest features:** Open an issue on [GitHub Issues](https://github.com/breidenbach0/PaceTrack/issues).
- **Contribute code:** Fork the repository and open a pull request targeting `main`.
- **Support:** Reach out via [support@agnoss.com](mailto:support@agnoss.com).

## Legal & Contact

**agnoss**  
Werkstr. 3  
22844 Norderstedt  
Germany  
Email: [support@agnoss.com](mailto:support@agnoss.com)

## License & Attribution

PaceTrack is free software published under the GNU General Public License, version 3 (GPL-3.0). The full license text can be found in [LICENSE.md](LICENSE.md).

```
PaceTrack (forked from OutRun)
Copyright (C) 2020-2026 Tim Fraedrich (Original OutRun author)
Modifications Copyright (C) 2026 agnoss

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
GNU General Public License for more details.

You should have received a copy of the GNU General Public License
along with this program. If not, see https://www.gnu.org/licenses/.
```

Third-party libraries used by PaceTrack are licensed under their own terms, which are listed in the acknowledgements in the app's settings.

### Name and Branding

In accordance with section 7(e) of the GPL-3.0, **PaceTrack** is an independent fork with its own name, logo, and app icons, and is neither affiliated with nor endorsed by the original OutRun project or its author. Likewise, the original name "OutRun", the OutRun logo, and the OutRun app icon remain excluded from GPL-3.0 licensing.
