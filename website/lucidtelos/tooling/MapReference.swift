import AppKit
import MapKit

// Render only the public map for the user's chosen demo POI, never app UI.
@main struct MapReference {
    static func main() {
        _ = NSApplication.shared
        let options = MKMapSnapshotter.Options()
        let parking = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "parking"
        options.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: parking ? 22.299734 : 22.303952, longitude: parking ? 114.160085 : 114.161569), span: MKCoordinateSpan(latitudeDelta: 0.020, longitudeDelta: 0.010))
        options.size = NSSize(width: 1206, height: 2622)
        options.appearance = NSAppearance(named: .aqua)
        options.mapType = .standard
        options.pointOfInterestFilter = .excludingAll
        options.showsBuildings = true
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        let snapshotter = MKMapSnapshotter(options: options)
        snapshotter.start(with: .main) { snapshot, error in
            guard let snapshot,
                  let tiff = snapshot.image.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:]) else {
                fputs("Map reference failed: \(String(describing: error))\n", stderr)
                exit(1)
            }
            do {
                try png.write(to: output)
                let point = snapshot.point(for: CLLocationCoordinate2D(latitude: 22.303952, longitude: 114.161569))
                let coordinates = try JSONSerialization.data(withJSONObject: ["x":point.x,"y":options.size.height - point.y,"origin":"top-left"], options:.sortedKeys)
                try coordinates.write(to: output.appendingPathExtension("json"))
                print("Saved public Elements map reference with the actual projected POI point")
                exit(0)
            }
            catch { fputs("\(error)\n", stderr); exit(1) }
        }
        RunLoop.main.run()
    }
}
