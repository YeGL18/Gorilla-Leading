require 'fileutils'

repo = File.expand_path('..', __dir__)
source = File.read("#{repo}/GorillaTranslate/ContentView.swift")
settings = File.read("#{repo}/GorillaTranslate/Views/SettingsView.swift")
def extract(source, first, last)
  start = source.index(first) or abort "Missing #{first}"
  finish = source.index(last, start) or abort "Missing #{last}"
  source[start...finish]
end
photos = File.read("#{repo}/GorillaTranslate/Models/ParkingPhoto.swift")
status_source = extract(photos, 'enum ParkingPhotoLayout', 'struct ParkingPhoto:')
clock = File.read("#{repo}/GorillaTranslate/Models/AnimationClock.swift")
orb_motion = extract(clock, 'struct ParkingOrbMotion {', '// Ownership stays in the parent')
methods = extract(source, '    private func recognizeParkingWithLLM(', '    private func startParkingInfoSwitchTimer()') +
  extract(source, '    private func mergeAndDisplayParkingInfo(', '    private func saveParkingContributions()')
methods = methods.gsub('private func', 'func').gsub('{ @MainActor in', '{ @MainActor [self] in')
enum_source = extract(settings, 'enum ParkingRecognitionMethod:', "@available(iOS 27.0, *)\n@Generable")
native_prompt = extract(settings, '    static let instructions = """', '    static var isAvailable:')
shortcut_prompt = extract(settings, '    static func shortcutDescription(', '    static func recognize(')
{
  native_prompt => %w[地面噴塗 藍底 黑底 綠底 黃底 前白後黃 不要在識別邏輯抄錄車牌號碼 A365 地面色帶 區域填「-」 綠區],
  shortcut_prompt => %w[地面喷涂 蓝底 黑底 绿底 黄底 前白后黄 不要在识别逻辑抄录车牌号码 A365 地面色带 区域填「-」 绿区],
}.each do |prompt, rules|
  abort 'Missing parking plate exclusions' unless rules.all? { |rule| prompt.include?(rule) } && prompt.include?('填「-」')
end
root = '/private/tmp/gorilla-recognition-checks'
FileUtils.mkdir_p(root)
File.write("#{root}/Checks.swift", <<~SWIFT)
  import Foundation
  import SwiftUI
  #{enum_source}
  #{status_source}
  #{orb_motion}
  struct UIImage {
      var text = "車位：A123\\n樓層：2\\n區域：B"
      var delay = 20
      var fails = false
  }
  struct Photo {
      let id: UUID
      let image: UIImage?
  }
  @MainActor final class UIPasteboard {
      static let general = UIPasteboard()
      var image: UIImage? { didSet { changeCount += 1; string = nil } }
      var string: String? { didSet { changeCount += 1 } }
      private(set) var changeCount = 0
  }
  @MainActor enum ParkingImageRecognition {
      static var isAvailable = true
      static let status = "Unavailable"
      static func recognize(_ image: UIImage) async throws -> String {
          try await Task.sleep(for: .milliseconds(image.delay))
          if image.fails { throw NSError(domain: "Test", code: 1) }
          return image.text
      }
  }
  final class Sound {
      var starts = 0
      func playVLMLoading() { starts += 1 }
      func stopVLMLoadingImmediately() {}
      func stopVLMLoadingGracefully() {}
      func playVLMDone() {}
  }
  final class AnimationClock { var elapsed: TimeInterval = 0 }
  final class ParkingFloorStore {
      struct Point {
          let id = UUID()
          let coordinate: Int? = nil
          var llmSpotNumber: String? = nil
          var llmAreaCode: String? = nil
          var predictedFloorIndex: Int? = nil
          var llmFloorText: String? = nil
          var isFloorConfirmed = false
          var displayFloor: String? { llmFloorText ?? predictedFloorIndex.map(String.init) }
      }
      var currentPoint: Point?
      static func cleanFloorText(_ text: String, coordinate: Int? = nil) -> String? {
          text.replacingOccurrences(of: "/F", with: "")
      }
      static func parseFloorIndex(_ text: String, coordinate: Int? = nil) -> Int? { Int(text) }
      func updateLLMData(spotNumber: String?, areaCode: String?, floorText: String?, floorIndex: Int?,
                         userConfirmedFloor: Bool = false) {
          currentPoint?.llmSpotNumber = spotNumber
          currentPoint?.llmAreaCode = areaCode
          guard currentPoint?.isFloorConfirmed != true || userConfirmedFloor else { return }
          if let floorIndex { currentPoint?.predictedFloorIndex = floorIndex }
          currentPoint?.llmFloorText = floorText
          if userConfirmedFloor { currentPoint?.isFloorConfirmed = true }
      }
  }
  @MainActor final class Recognition {
      var isNonAutomotiveArrival = false, hasParkingSpotData = false
      var photoRecognitionStatuses: [UUID: ParkingPhotoRecognitionStatus] = [:]
      var nativePhotoRecognitionTasks: [UUID: Task<Void, Never>] = [:]
      var shortcutPhotoQueue: [UUID] = []
      var shortcutRunID: UUID?
      var shortcutClipboardBaseline = 0
      var shortcutIsPolling = false
      var shortcutPhotoID: UUID? { shortcutPhotoQueue.first }
      var pendingParkingRecognitionResults: [ParkingPhotoRecognitionResult] = []
      var parkingOverwrite: ParkingPhotoOverwrite?
      var showParkingOverwriteAlert = false
      var parkingOverwriteIsDismissing = false
      var showSpotEditor = false
      var parkingRecognitionMethod = "foundationModels"
      var llmRawResult: String?
      var hasLLMResult: Bool { llmRawResult != nil }
      var llmSoundStopTimer: Timer?, llmPollTimer: Timer?
      var showLLMActionPrompt = false, isRecognizing = false
      var llmSpotNumber: String?, llmAreaCode: String?, llmFloorText: String?, llmFloorIndex: Int?
      var parkingPhotoContributions: [UUID: [String: String]] = [:]
      var manualParkingFields: [String: String] = [:]
      var photoStorage = (photos: [Photo](), placeholder: false)
      let sfxPlayer = Sound(), parkingFloorStore = ParkingFloorStore()
      let animationClock = AnimationClock()
      var parkingOrbMotion = ParkingOrbMotion()
      func startParkingInfoSwitchTimer() {}
      func saveParkingContributions() {}
      static func parseFloorIndex(_ text: String) -> Int? { Int(text) }
      func capture(_ image: UIImage) -> UUID {
          let photo = Photo(id: UUID(), image: image)
          photoStorage.photos.append(photo)
          recognizeParkingWithLLM(image: image, photoID: photo.id)
          return photo.id
      }
      func waitForReview() async {
          while parkingOverwriteIsDismissing {
              try? await Task.sleep(for: .milliseconds(10))
          }
      }
  #{methods}
  }

  @main struct Checks {
      static func checkOrbContinuity() {
          var motion = ParkingOrbMotion()
          func transition(to mode: ParkingOrbMotion.Mode, at time: TimeInterval) {
              let before = motion.sample(at: time)
              motion.transition(to: mode, at: time)
              let after = motion.sample(at: time)
              precondition(before.phase == after.phase && before.speed == after.speed && before.colorMix == after.colorMix)
              let next = motion.sample(at: time + 0.001)
              precondition(abs((next.phase - after.phase) / 0.001 - before.speed) < 0.001)
          }

          transition(to: .recognizing, at: 120)
          precondition(motion.sample(at: 123).speed == 5)
          transition(to: .success, at: 123)
          let midFadeIn = motion.sample(at: 123.6)
          precondition(midFadeIn.colorMix > 0 && midFadeIn.colorMix < 1)
          transition(to: .recognizing, at: 123.6)
          precondition(motion.sample(at: 124).colorMix < midFadeIn.colorMix)
          precondition(motion.sample(at: 128).speed == 5, "The previous success must not end the retry ramp")
          transition(to: .success, at: 128)
          let midFadeOut = motion.sample(at: 133)
          precondition(midFadeOut.colorMix > 0 && midFadeOut.colorMix < 1)
          transition(to: .recognizing, at: 133)
          transition(to: .idle, at: 134)
          precondition(motion.sample(at: 137).speed == 1 && motion.sample(at: 137).colorMix == 0)
          print("PASS: parking orb phase, speed and color remain continuous through success, retry and cancellation")
      }

      @MainActor static func main() async {
          checkOrbContinuity()
          let r = Recognition()
          let first = r.capture(UIImage(text: "車位：A123", delay: 70))
          let second = r.capture(UIImage(text: "區域：B", delay: 40))
          let third = r.capture(UIImage(text: "樓層：2", delay: 10))
          precondition(r.isRecognizing && r.nativePhotoRecognitionTasks.count == 3)
          precondition([first, second, third].allSatisfy { r.photoRecognitionStatuses[$0] == .recognizing })
          await r.nativePhotoRecognitionTasks[third]?.value
          precondition(r.isRecognizing && r.parkingPhotoContributions[third]?["floor"] == "2")
          await r.nativePhotoRecognitionTasks[second]?.value
          await r.nativePhotoRecognitionTasks[first]?.value
          precondition(r.parkingPhotoContributions[first]?["spot"] == "A123")
          precondition(r.parkingPhotoContributions[second]?["area"] == "B")
          precondition(r.llmSpotNumber == "A123" && r.llmAreaCode == "B")
          precondition([first, second, third].allSatisfy { r.photoRecognitionStatuses[$0] == .complete })
          precondition(!r.isRecognizing && r.sfxPlayer.starts == 1 && r.parkingOverwrite == nil)
          precondition(r.parkingPhotoContributions[first]?["method"] == "foundationModels")

          r.recognizeParkingWithLLM(image: UIImage(text: "車位：A124"), photoID: first)
          await r.nativePhotoRecognitionTasks[first]?.value
          precondition(r.showParkingOverwriteAlert && r.photoRecognitionStatuses[first] == .awaitingOverwriteConfirmation)
          precondition(r.parkingPhotoContributions[first]?["spot"] == "A123" && r.llmSpotNumber == "A123")
          precondition(r.parkingOverwrite?.changes == [.init(field: "spot", previous: "A123", replacement: "A124")])
          r.resolveParkingOverwrite(r.parkingOverwrite!, accepting: false)
          await r.waitForReview()
          precondition(r.parkingPhotoContributions[first]?["spot"] == "A123")
          r.recognizeParkingWithLLM(image: UIImage(text: "車位：A124"), photoID: first)
          await r.nativePhotoRecognitionTasks[first]?.value
          r.resolveParkingOverwrite(r.parkingOverwrite!, accepting: true)
          await r.waitForReview()
          precondition(r.parkingPhotoContributions[first]?["spot"] == "A124" && r.llmSpotNumber == "A124")
          precondition(r.llmAreaCode == "B" && r.llmFloorText == "2")
          r.recognizeParkingWithLLM(image: UIImage(text: "車位：未識別"), photoID: first)
          await r.nativePhotoRecognitionTasks[first]?.value
          guard case .failed = r.photoRecognitionStatuses[first] else { preconditionFailure() }
          precondition(r.parkingPhotoContributions[first]?["spot"] == "A124")

          let stored = Recognition()
          stored.parkingFloorStore.currentPoint = .init(llmSpotNumber: "P100", llmAreaCode: "Zone A",
              predictedFloorIndex: 1, llmFloorText: "1", isFloorConfirmed: true)
          stored.showSpotEditor = true
          let proposal = stored.capture(UIImage(text: "車位：P200\\n區域：Zone B\\n樓層：2"))
          await stored.nativePhotoRecognitionTasks[proposal]?.value
          precondition(!stored.showParkingOverwriteAlert && stored.parkingPhotoContributions[proposal] == nil)
          stored.manualParkingFields["spot"] = "Edited in sheet"
          stored.parkingFloorStore.currentPoint?.llmSpotNumber = "Edited in sheet"
          stored.showSpotEditor = false
          stored.reviewParkingRecognitionResults()
          precondition(stored.parkingOverwrite?.changes.map { $0.previous } == ["Edited in sheet", "Zone A", "1"])
          precondition(stored.parkingFloorStore.currentPoint?.predictedFloorIndex == 1)
          let next = stored.capture(UIImage(text: "車位：P300"))
          await stored.nativePhotoRecognitionTasks[next]?.value
          precondition(stored.parkingOverwrite?.result.photoID == proposal)
          stored.resolveParkingOverwrite(stored.parkingOverwrite!, accepting: true)
          await stored.waitForReview()
          precondition(stored.parkingFloorStore.currentPoint?.llmSpotNumber == "P200")
          precondition(stored.parkingFloorStore.currentPoint?.llmAreaCode == "Zone B")
          precondition(stored.parkingFloorStore.currentPoint?.predictedFloorIndex == 2)
          precondition(stored.parkingOverwrite?.changes == [.init(field: "spot", previous: "P200", replacement: "P300")])
          stored.resolveParkingOverwrite(stored.parkingOverwrite!, accepting: false)
          await stored.waitForReview()
          precondition(stored.parkingPhotoContributions[next] == nil)
          let sameFloor = stored.capture(UIImage(text: "樓層：2/F"))
          await stored.nativePhotoRecognitionTasks[sameFloor]?.value
          precondition(stored.parkingOverwrite == nil && stored.photoRecognitionStatuses[sameFloor] == .complete)

          let stale = stored.capture(UIImage(text: "車位：OUTDATED"))
          await stored.nativePhotoRecognitionTasks[stale]?.value
          stored.parkingFloorStore.currentPoint = .init(llmSpotNumber: "New parking session")
          stored.resolveParkingOverwrite(stored.parkingOverwrite!, accepting: true)
          await stored.waitForReview()
          precondition(stored.parkingFloorStore.currentPoint?.llmSpotNumber == "New parking session")
          precondition(stored.parkingPhotoContributions[stale] == nil)

          let independent = Recognition()
          let cancelled = independent.capture(UIImage(text: "車位：Z999", delay: 80))
          let continued = independent.capture(UIImage(text: "車位：Y999"))
          let task = independent.nativePhotoRecognitionTasks[cancelled]
          independent.cancelRecognition(for: cancelled)
          await task?.value
          await independent.nativePhotoRecognitionTasks[continued]?.value
          precondition(independent.parkingPhotoContributions[cancelled] == nil &&
                       independent.photoRecognitionStatuses[cancelled] == nil)
          precondition(independent.parkingPhotoContributions[continued]?["spot"] == "Y999")

          let parser = Recognition()
          let formatted = parser.capture(UIImage(text: "**車位號：** ABC-12345\\n- 區域號：綠區\\n樓層：-\\n識別邏輯：大堂門口 3 不是樓層\\n樓層：3"))
          await parser.nativePhotoRecognitionTasks[formatted]?.value
          precondition(parser.parkingPhotoContributions[formatted]?["spot"] == "ABC-12345")
          precondition(parser.parkingPhotoContributions[formatted]?["area"] == "綠區")
          precondition(parser.parkingPhotoContributions[formatted]?["floor"] == nil)
          for color in ["綠", "綠色", "绿色", "黃", "黃色", "橙色", "Yellow", "黃／橙色", "yellow-orange"] {
              let reading = parser.parseParkingLLMResponse("車位：A365\\n區域：\\(color)\\n樓層：-")
              precondition(reading == ["spot": "A365"], "Color alone is not a zone label")
          }
          precondition(parser.parseParkingLLMResponse("車位：A365\\n區域：A365") == ["spot": "A365"])
          precondition(parser.parseParkingLLMResponse("車位：A365\\n區域：Green Zone") ==
                       ["spot": "A365", "area": "Green Zone"])
          let paintedBay = Recognition()
          paintedBay.parkingFloorStore.currentPoint = .init(llmSpotNumber: "365", llmAreaCode: "A")
          let bayPhoto = paintedBay.capture(UIImage(text: "車位：A365\\n區域：黃"))
          await paintedBay.nativePhotoRecognitionTasks[bayPhoto]?.value
          precondition(paintedBay.parkingOverwrite?.changes == [.init(field: "spot", previous: "365", replacement: "A365")])
          paintedBay.resolveParkingOverwrite(paintedBay.parkingOverwrite!, accepting: true)
          precondition(paintedBay.parkingFloorStore.currentPoint?.llmAreaCode == "A")
          for camera in [CGSize(width: 338, height: 235), CGSize(width: 304, height: 211)] {
              let photo = ParkingPhotoLayout.selectedSize(cameraHeight: camera.height)
              precondition(photo.height == camera.height - 24)
              precondition(photo.width < camera.width && camera.width - photo.width > 30)
              precondition(abs(photo.width / photo.height - ParkingPhotoLayout.previewAspectRatio) < 0.0001)
          }
          for result in [
              "車位：-\\n區域：-\\n樓層：-\\n識別邏輯：車牌排除，車位噴字被遮擋。\\n車位：TEST-4816",
              "車位：P128\\n區域：-\\n樓層：B\\n識別邏輯：只採用地面噴塗。\\n車位：TEST-4816",
          ] {
              let capture = Recognition()
              let plateExample = capture.capture(UIImage(text: result))
              await capture.nativePhotoRecognitionTasks[plateExample]?.value
              let expectedSpot = result.hasPrefix("車位：P128") ? "P128" : nil
              precondition(capture.parkingPhotoContributions[plateExample]?["spot"] == expectedSpot)
              precondition(capture.parkingPhotoContributions[plateExample]?["floor"] == nil)
          }
          ParkingImageRecognition.isAvailable = false
          let unavailable = parser.capture(UIImage())
          precondition(parser.photoRecognitionStatuses[unavailable] == .failed("Unavailable") &&
                       !parser.isRecognizing && !parser.showLLMActionPrompt)
          ParkingImageRecognition.isAvailable = true
          let failure = parser.capture(UIImage(fails: true))
          await parser.nativePhotoRecognitionTasks[failure]?.value
          guard case .failed = parser.photoRecognitionStatuses[failure] else { preconditionFailure() }

          let shortcuts = Recognition()
          shortcuts.parkingRecognitionMethod = "shortcut"
          let shortcutFirst = shortcuts.capture(UIImage(text: "First"))
          let shortcutSecond = shortcuts.capture(UIImage(text: "Second"))
          precondition(shortcuts.photoRecognitionStatuses[shortcutFirst] == .ready)
          precondition(shortcuts.photoRecognitionStatuses[shortcutSecond] == .queued)
          precondition(UIPasteboard.general.image?.text == "First")
          let run = shortcuts.shortcutRunID!
          shortcuts.startLLMPollingAfterAction()
          await shortcuts.waitForReview()
          UIPasteboard.general.string = "Unrelated clipboard data"
          shortcuts.pollParkingShortcut(runID: run, timeout: .distantFuture)
          precondition(shortcuts.shortcutPhotoID == shortcutFirst)
          UIPasteboard.general.string = "車位：S001"
          shortcuts.pollParkingShortcut(runID: run, timeout: .distantFuture)
          precondition(shortcuts.parkingPhotoContributions[shortcutFirst]?["spot"] == "S001")
          precondition(shortcuts.photoRecognitionStatuses[shortcutSecond] == .ready)
          precondition(UIPasteboard.general.image?.text == "Second")
          shortcuts.startLLMPollingAfterAction()
          await shortcuts.waitForReview()
          UIPasteboard.general.string = "車位：S002"
          shortcuts.pollParkingShortcut(runID: run, timeout: .distantFuture)
          precondition(shortcuts.parkingPhotoContributions[shortcutSecond] == nil)
          shortcuts.pollParkingShortcut(runID: shortcuts.shortcutRunID!, timeout: .distantFuture)
          precondition(shortcuts.parkingPhotoContributions[shortcutSecond] == nil)
          precondition(shortcuts.parkingOverwrite?.changes == [.init(field: "spot", previous: "S001", replacement: "S002")])
          shortcuts.resolveParkingOverwrite(shortcuts.parkingOverwrite!, accepting: true)
          await shortcuts.waitForReview()
          precondition(shortcuts.parkingPhotoContributions[shortcutSecond]?["spot"] == "S002")
          precondition(!shortcuts.isRecognizing && shortcuts.shortcutPhotoQueue.isEmpty)

          let timedOut = shortcuts.capture(UIImage(text: "Timeout"))
          let queued = shortcuts.capture(UIImage(text: "Queued"))
          shortcuts.startLLMPollingAfterAction()
          await shortcuts.waitForReview()
          shortcuts.pollParkingShortcut(runID: shortcuts.shortcutRunID!, timeout: .distantPast)
          guard case .failed = shortcuts.photoRecognitionStatuses[timedOut] else { preconditionFailure() }
          precondition(shortcuts.photoRecognitionStatuses[queued] == .cancelled)
          precondition(shortcuts.shortcutRunID == nil && !shortcuts.isRecognizing)
          shortcuts.isNonAutomotiveArrival = true
          shortcuts.hasParkingSpotData = false
          let stay = shortcuts.capture(UIImage())
          precondition(shortcuts.photoRecognitionStatuses[stay] == nil)
          print("PASS: independent jobs, overwrite review, manual edits, stored floors, session changes, retries, deletion and Shortcuts")
      }
  }
SWIFT
abort 'Compilation failed' unless system('swiftc', '-parse-as-library', '-module-cache-path', '/private/tmp/gorilla-swift-test-cache', "#{root}/Checks.swift", '-o', "#{root}/checks")
abort 'Tests failed' unless system("#{root}/checks")
