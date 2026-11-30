//
// OutRun
// Copyright (C) 2026 Tim Fraedrich
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program. If not, see https://www.gnu.org/licenses/.
//

import CoreLocation
import SwiftUI

struct RouteThumbnailView: View {

    let coordinates: [CLLocationCoordinate2D]
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 8
            let drawRect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            guard coordinates.count > 1 else {
                let dot = Path(ellipseIn: CGRect(x: size.width / 2 - 4, y: size.height / 2 - 4, width: 8, height: 8))
                context.fill(dot, with: .color(tint))
                return
            }

            let lats = coordinates.map(\.latitude)
            let lons = coordinates.map(\.longitude)
            guard let minLat = lats.min(),
                  let maxLat = lats.max(),
                  let minLon = lons.min(),
                  let maxLon = lons.max()
            else { return }

            let midLatRad = ((minLat + maxLat) / 2) * .pi / 180
            let lonScale = max(0.1, cos(midLatRad))
            let spanLat = max(maxLat - minLat, 0.0005)
            let spanLon = max((maxLon - minLon) * lonScale, 0.0005)

            let scale = min(drawRect.width / spanLon, drawRect.height / spanLat)
            let contentWidth = spanLon * scale
            let contentHeight = spanLat * scale
            let offsetX = drawRect.minX + (drawRect.width - contentWidth) / 2
            let offsetY = drawRect.minY + (drawRect.height - contentHeight) / 2

            func project(_ coord: CLLocationCoordinate2D) -> CGPoint {
                let x = offsetX + (coord.longitude - minLon) * lonScale * scale
                let y = offsetY + (maxLat - coord.latitude) * scale
                return CGPoint(x: x, y: y)
            }

            var path = Path()
            for (index, coord) in coordinates.enumerated() {
                let point = project(coord)
                if index == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }

            context.stroke(
                path,
                with: .color(tint),
                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
            )

            if let first = coordinates.first {
                let p = project(first)
                let startDot = Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6))
                context.fill(startDot, with: .color(.green))
            }
        }
        .background(tint.opacity(0.12))
        .clipShape(.rect(cornerRadius: .small))
    }
}
