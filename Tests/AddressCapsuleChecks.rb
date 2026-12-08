require 'fileutils'
repo = File.expand_path('..', __dir__)
source = File.read("#{repo}/GorillaTranslate/ContentView.swift")
geometry = source[source.index('struct AddressCapsuleDragGeometry {')...source.index('struct ParkingPreviewBreathingPhase {')]
next_slot = source[source.index('    private func nextCompactSlot()')...source.index('    /// 每格時長')].sub('private func', 'func')
advance = source[source.index('    private func advanceCompactSlot(')...source.index('    private func nextCompactSlot()')].sub('private func', 'func')
map_source = File.read("#{repo}/GorillaTranslate/Views/MapView.swift")
map_layout = map_source[map_source.index('enum HomeMapSurfaceMotion {')...map_source.index('    static func frame(preview:')]
map_layout = map_layout.lines.reject { |line| line.include?('Animation.spring') }.join + "}\n"
guidance_source = File.read("#{repo}/GorillaTranslate/Models/RouteGuidance.swift")
guidance_layout = guidance_source[guidance_source.index('enum RouteGuidancePlacement {')..]
root = '/private/tmp/gorilla-address-capsule-checks'
FileUtils.mkdir_p(root)
File.write("#{root}/Checks.swift", "import Foundation\nimport CoreGraphics\n" + geometry + map_layout + guidance_layout + <<~SWIFT)
  struct TestAnimation {
      let duration: Double
      static func timingCurve(_ a: Double, _ b: Double, _ c: Double, _ d: Double, duration: Double) -> Self { Self(duration: duration) }
  }
  var lastDuration = 0.0
  func withAnimation(_ animation: TestAnimation, _ body: () -> Void) { lastDuration = animation.duration; body() }
  final class Carousel {
      enum CompactSlot { case speed, address, status }
      var compactSlot: CompactSlot = .speed
      var isCapsuleExpanded = false
      var isParkingMemoryExpanded = false
      var scheduled = 0
      var addressRestarts = 0
      func scheduleCompactSlot() { scheduled += 1 }
      func startAddressAlternatingIfNeeded(force: Bool) { precondition(force); addressRestarts += 1 }
      #{next_slot}
      #{advance}
  }
  let distances: [CGFloat] = [0, 35, 90, 35, 0, 138]
  let collapseHeights = distances.map { AddressCapsuleDragGeometry.height(fromExpanded: true, upwardDrag: -$0) }
  let expansionHeights = distances.map { AddressCapsuleDragGeometry.height(fromExpanded: false, upwardDrag: $0) }
  precondition(collapseHeights == [182, 147, 92, 147, 182, 44])
  precondition(expansionHeights == [44, 79, 134, 79, 44, 182])
  let compressed = AddressCapsuleDragGeometry.height(fromExpanded: true, upwardDrag: -180)
  let stretched = AddressCapsuleDragGeometry.height(fromExpanded: false, upwardDrag: 180)
  precondition(compressed == AddressCapsuleDragGeometry.height(fromExpanded: false, upwardDrag: -42))
  precondition(stretched == AddressCapsuleDragGeometry.height(fromExpanded: true, upwardDrag: 42))
  precondition(compressed < 44 && compressed > 44 * 5 / 6)
  precondition(stretched > 182 && stretched < 197)
  precondition(AddressCapsuleDragGeometry.layoutHeight(for: compressed) == 44)
  precondition(AddressCapsuleDragGeometry.layoutHeight(for: stretched) == 182)
  for expanded in [false, true] {
      let edge: CGFloat = expanded ? 182 : 44
      let sign: CGFloat = expanded ? 1 : -1
      let early = abs(AddressCapsuleDragGeometry.height(fromExpanded: expanded, upwardDrag: 20 * sign) - edge)
      let later = abs(AddressCapsuleDragGeometry.height(fromExpanded: expanded, upwardDrag: 40 * sign) - edge)
      precondition(early > 0 && later > early && later - early < early)
  }
  precondition(AddressCapsuleDragGeometry.expansion(at: 113) == 0.5)
  precondition(AddressCapsuleDragGeometry.commitsSwipe(distance: 60, projected: 60))
  precondition(AddressCapsuleDragGeometry.commitsSwipe(distance: 20, projected: 100))
  precondition(!AddressCapsuleDragGeometry.commitsSwipe(distance: 20, projected: 20))
  precondition(!AddressCapsuleDragGeometry.commitsSwipe(distance: 28, projected: 89))
  precondition(!AddressCapsuleDragGeometry.commitsSwipe(distance: 60, projected: 8))
  let innerScreen = CGRect(x: 22, y: 26, width: 860, height: 620)
  for addressX: CGFloat in [24, 480] {
      let address = CGRect(x: addressX, y: innerScreen.maxY + 9 - 182, width: 370, height: 182)
      let preview = HomeMapSurfaceMotion.adjacentPreview(in: innerScreen, beside: address, leadingInset: 16)!
      precondition(preview.maxY == address.maxY, "Both side-by-side Duo layouts share the address bottom edge")
      precondition(!preview.intersects(address))
  }
  let coverLandscape = CGRect(x: 0, y: 24, width: 606, height: 427)
  let landscapeAddress = CGRect(x: 200, y: 416, width: 280, height: 44)
  let landscapePreview = HomeMapSurfaceMotion.stackedPreview(in: coverLandscape, above: landscapeAddress,
      landscape: true, leadingInset: 16, alignWithAddress: true)
  precondition(landscapePreview.midX == landscapeAddress.midX)
  precondition(landscapePreview.maxY == landscapeAddress.minY - 16)
  let navigator = RouteGuidancePlacement.phoneLandscape(in: coverLandscape, below: 84, address: landscapeAddress,
      preview: landscapePreview, mapVisible: true, leadingInset: 16, expandedAddressWidth: 370,
      centerX: 340, keepsPreviewCentered: true)
  precondition(navigator.preview.midX == landscapeAddress.midX)
  precondition(!navigator.preview.intersects(navigator.capsule!))
  let coverPortrait = CGRect(x: 0, y: 55, width: 390, height: 715)
  let portraitAddress = CGRect(x: 56, y: 706, width: 270, height: 44)
  let portraitPreview = HomeMapSurfaceMotion.stackedPreview(in: coverPortrait, above: portraitAddress,
      landscape: false, leadingInset: 80, alignWithAddress: true)
  precondition(portraitPreview.midX == portraitAddress.midX)
  precondition(portraitPreview.minX >= 80 && portraitPreview.maxX <= coverPortrait.maxX - 16)
  let carousel = Carousel()
  carousel.advanceCompactSlot(manually: true)
  precondition(carousel.compactSlot == .address && carousel.addressRestarts == 1 && carousel.scheduled == 1)
  precondition(lastDuration == 0.8)
  carousel.advanceCompactSlot()
  precondition(carousel.compactSlot == .status && carousel.scheduled == 2)
  precondition(lastDuration == 1.6)
  carousel.advanceCompactSlot()
  precondition(carousel.compactSlot == .speed && carousel.scheduled == 3)
  carousel.isCapsuleExpanded = true
  carousel.advanceCompactSlot()
  precondition(carousel.compactSlot == .speed && carousel.scheduled == 3)
  carousel.isCapsuleExpanded = false
  carousel.isParkingMemoryExpanded = true
  carousel.advanceCompactSlot()
  precondition(carousel.compactSlot == .speed && carousel.scheduled == 3)
  print("PASS: Duo map alignment, reversible drag geometry, swipe projection, and manual/automatic carousel")
SWIFT
abort 'Compile failed' unless system('swiftc', '-module-cache-path', '/private/tmp/gorilla-swift-test-cache', "#{root}/Checks.swift", '-o', "#{root}/checks")
abort 'Checks failed' unless system("#{root}/checks")
