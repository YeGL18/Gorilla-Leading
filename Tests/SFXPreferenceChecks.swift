import Foundation
import AVFoundation

@main
struct SFXPreferenceChecks {
    static func main() throws {
        precondition(AudioHapticEnvelope.intensity(decibels: -160, volume: 1) == 0)
        precondition(AudioHapticEnvelope.intensity(decibels: -48, volume: 1) == 0)
        precondition(AudioHapticEnvelope.intensity(decibels: -12, volume: 0) == 0)
        precondition(AudioHapticEnvelope.intensity(decibels: .nan, volume: 1) == 0)
        precondition(AudioHapticEnvelope.intensity(decibels: -12, volume: .infinity) == 0)
        precondition(AudioHapticEnvelope.intensity(decibels: 0, volume: 1) <= 0.65)
        let quiet = AudioHapticEnvelope.intensity(decibels: -30, volume: 1)
        let loud = AudioHapticEnvelope.intensity(decibels: -12, volume: 1)
        precondition(loud > quiet && quiet > 0)
        precondition(abs(AudioHapticEnvelope.intensity(decibels: -12, volume: 0.5) - loud / 2) < 0.0001)
        let suite = "gorilla-sfx-checks-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        precondition(SFXPreferences.launchName(defaults: defaults) == "gorilla_launch3")
        precondition(SFXPreferences.movementVersion(defaults: defaults) == 2)
        precondition(SFXPreferences.recognitionVersion(defaults: defaults) == 1)
        let launchNames = ["gorilla_launch", "gorilla_launch2", "gorilla_launch3"]
        let movementSuffixes = ["", "_v2", "_v3"]
        for version in [0, 1, 2, 0, 2] {
            defaults.set(version, forKey: SFXPreferences.launchKey)
            defaults.set(version, forKey: SFXPreferences.movementKey)
            precondition(SFXPreferences.launchName(defaults: defaults) == launchNames[version])
            let pair = SFXPreferences.movementNames(version: SFXPreferences.movementVersion(defaults: defaults))
            precondition(pair.stationary == "sfx_enter_stationary" + movementSuffixes[version])
            precondition(pair.driving == "sfx_enter_driving" + movementSuffixes[version])
            let restored = UserDefaults(suiteName: suite)!
            precondition(SFXPreferences.launchName(defaults: restored) == SFXPreferences.launchName(defaults: defaults))
            precondition(SFXPreferences.movementVersion(defaults: restored) == version)
        }
        defaults.set(99, forKey: SFXPreferences.movementKey)
        precondition(SFXPreferences.movementVersion(defaults: defaults) == 2)
        let parkingArrive = SFXPreferences.parkingStatusFile(arrived: true, defaults: defaults)
        let parkingDepart = SFXPreferences.parkingStatusFile(arrived: false, defaults: defaults)
        precondition(parkingArrive == "gorilla_parking_arrived_v2.caf")
        precondition(parkingDepart == "gorilla_parking_departed_v2.caf")
        defaults.set(0, forKey: SFXPreferences.parkingStatusKey)
        let parkingV1 = SFXPreferences.parkingStatusFile(arrived: true, defaults: defaults)
        precondition(parkingV1 == "gorilla_parking_status_v1.caf")
        precondition(SFXPreferences.parkingStatusFile(arrived: false, defaults: defaults) == parkingV1)
        for version in [0, 1] {
            defaults.set(version, forKey: SFXPreferences.recognitionKey)
            let names = SFXPreferences.recognitionNames(version: SFXPreferences.recognitionVersion(defaults: defaults))
            let suffix = version == 0 ? "" : "_v2"
            precondition(names.loading == "gorilla_ai_loading" + suffix)
            precondition(names.done == "gorilla_ai_done" + suffix)
        }
        let audioRoot = URL(fileURLWithPath: CommandLine.arguments[1])
        for name in [parkingArrive, parkingDepart, parkingV1, SFXPreferences.parkingReminderFile,
                     SFXPreferences.liveActivityFile, "gorilla_parking_community.caf"] {
            let audio = try AVAudioFile(forReading: audioRoot.appendingPathComponent(name))
            let duration = Double(audio.length) / audio.processingFormat.sampleRate
            precondition(duration > 0 && duration < 30)
            precondition(audio.fileFormat.settings[AVFormatIDKey] as? UInt32 == kAudioFormatLinearPCM)
        }
        let movementNames = (0...2).flatMap { version in
            let names = SFXPreferences.movementNames(version: version)
            return [names.stationary, names.driving]
        }
        for name in launchNames + movementNames + [
            "gorilla_ai_loading", "gorilla_ai_done", "gorilla_ai_loading_v2", "gorilla_ai_done_v2",
            "sfx_acceleration_overlay", "sfx_destination_predict", "sfx_meter_destination",
            "sfx_navigation_prefix", "sfx_navigation_arrival", "sfx_floor_curve_appear", "sfx_floor_curve_locked"
        ] {
            let audio = try AVAudioFile(forReading: audioRoot.appendingPathComponent(name + ".mp3"))
            precondition(audio.length > 0)
        }
        print("PASS: V3 launch and movement, V2 parking and recognition, older choices, and playable alert resources")
    }
}
