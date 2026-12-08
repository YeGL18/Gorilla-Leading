require 'fileutils'

repo = File.expand_path('..', __dir__)
map = File.read("#{repo}/GorillaTranslate/Views/MapView.swift")
model = File.read("#{repo}/GorillaTranslate/Models/LocationManager.swift")
abort 'Neighbour separation returned' if map.include?('displayOffset') || model.include?('enum ParkingLevelLayout')
start = map.index('        private func configureParkingMarker(') or abort 'Missing marker configuration'
finish = map.index('        func applyParkingSelection(', start) or abort 'Missing selection method'
configure = map[start...finish].sub('private func', 'func')
coordinates = model[model.index('enum MapRegionJudge {')...model.index('enum ParkingFloorMode:')]
root = '/private/tmp/gorilla-marker-position-checks'
FileUtils.mkdir_p(root)
File.write("#{root}/main.swift", <<~SWIFT)
  import Foundation
  import CoreGraphics
  import CoreLocation
  #{coordinates}
  enum UIColor { case systemOrange, systemTeal }
  final class ParkingPointAnnotation {
      var isAutomotive = true, isLatest = false
      var recordCount = 1
      var title: String?, subtitle: String?
      var groupID: Int?
  }
  final class ParkingRecordMarkerView {
      var centerOffset = CGPoint.zero
      var highlighted = false
      var playedMergeConfirmation = false
      var glyph: String?
      func showMergeTarget(_ highlighted: Bool) { self.highlighted = highlighted }
      func playMergeConfirmation() { playedMergeConfirmation = true }
      func configure(tint: UIColor, glyph: String, title: String?, subtitle: String?, scale: CGFloat) {
          self.glyph = glyph
      }
  }
  final class Coordinator {
      var highlightedMergeGroup: Int?
      var mergePulseGroup: Int?
  #{configure}
  }
  let coordinator = Coordinator()
  for previousOffset in [-96.0, -48, 0, 48, 96] {
      for automotive in [true, false] {
          let annotation = ParkingPointAnnotation()
          annotation.isAutomotive = automotive
          let view = ParkingRecordMarkerView()
          let nativeOffset = CGPoint(x: 0, y: previousOffset)
          view.centerOffset = nativeOffset
          for latest in [false, true] {
              annotation.isLatest = latest
              for mergeTarget in [false, true] {
                  annotation.groupID = 1
                  coordinator.highlightedMergeGroup = mergeTarget ? 1 : nil
                  for count in [1, 2, 10] {
                      annotation.recordCount = count
                      coordinator.configureParkingMarker(view, annotation: annotation)
                      precondition(view.centerOffset == nativeOffset,
                                   "The coordinator must preserve the native pin anchor")
                      precondition(view.glyph == (count > 1 ? String(count) : (automotive ? "P" : "S")))
                      precondition(view.highlighted == mergeTarget)
                  }
              }
          }
      }
  }
  print("PASS: 120 marker configurations preserve native anchoring, glyphs and merge highlights")

  let shenzhen = CLLocationCoordinate2D(latitude: 22.5431, longitude: 114.0579)
  let hongKong = CLLocationCoordinate2D(latitude: 22.316, longitude: 114.169)
  let mainlandFrame = MapCoordinateFrame(reference: shenzhen)
  let hongKongFrame = MapCoordinateFrame(reference: hongKong)
  precondition(mainlandFrame == .mainland && hongKongFrame == .regional)

  func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
      CLLocation(latitude: a.latitude, longitude: a.longitude)
          .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
  }

  let airport = try AirportDropOffCatalog.decode(Data(contentsOf: URL(
      fileURLWithPath: "#{repo}/GorillaTranslate/Resources/airport_drop_off.json")))
  let zones = (airport.zones ?? []).filter { $0.isValid }
  precondition(zones.count == 8)
  let landmarks = HKTaxiExamLocations.all.map { $0.coordinate }
  for coordinate in zones.map({ CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }) + landmarks {
      let display = mainlandFrame.display(coordinate)
      precondition(distance(coordinate, display) > 100)
      precondition(distance(coordinate, mainlandFrame.storage(display)) < 0.01)
      precondition(distance(coordinate, hongKongFrame.display(coordinate)) < 0.01)
  }
  let macau = CLLocationCoordinate2D(latitude: 22.19, longitude: 113.54)
  precondition(distance(macau, mainlandFrame.display(macau)) == 0)
  print("PASS:", zones.count, "airport drop-off zones and", landmarks.count,
        "Hong Kong landmarks use the selected display frame and round-trip", separator: " ")
SWIFT
abort 'Compilation failed' unless system('swiftc', '-module-cache-path', '/private/tmp/gorilla-swift-test-cache',
                                         "#{root}/main.swift",
                                         "#{repo}/GorillaTranslate/Models/AirportDropOff.swift",
                                         "#{repo}/GorillaTranslate/Models/HKTaxiExamLocations.swift",
                                         '-o', "#{root}/checks")
abort 'Tests failed' unless system("#{root}/checks")
