#if os(macOS)
import AppKit
#else
import AudioToolbox
#endif

/// A kitchen timer going off with the app in front and notifications turned
/// off, when nothing else will make a sound.
@MainActor
public enum TimerSound {
    public static func play() {
        #if os(macOS)
        if let glass = NSSound(named: "Glass") { glass.play() } else { NSSound.beep() }
        #else
        // The system's own alarm tone. `PlayAlertSound` also buzzes, and only
        // buzzes with the phone on silent.
        AudioServicesPlayAlertSound(SystemSoundID(1005))
        #endif
    }
}
