// The Live captions page on this Mac. test.py puts this file behind AppleCaptionPanel.swift, so it can reach the page's private
// parts, and compiles it with the real MicrophoneInput.swift. The types below stand in for Apple's audio session, engine,
// permission and app state, for the recogniser, the converter and the translator: nothing listens.
// The page talks to the addon's own caption host (LocalTranslationEntry.m) and screen hold; CaptionHostStubs.m stands in for the rest.
import AVFAudio

final class FakePort { let uid: String, portName: String, portType: AVFAudio.AVAudioSession.Port
    init(_ uid: String, _ type: AVFAudio.AVAudioSession.Port) { self.uid = uid; portName = uid; portType = type } }
final class AVAudioSession {
    typealias Category = AVFAudio.AVAudioSession.Category
    typealias Mode = AVFAudio.AVAudioSession.Mode
    typealias CategoryOptions = AVFAudio.AVAudioSession.CategoryOptions
    typealias Port = AVFAudio.AVAudioSession.Port
    typealias InterruptionType = AVFAudio.AVAudioSession.InterruptionType
    static let routeChangeNotification = AVFAudio.AVAudioSession.routeChangeNotification
    static let interruptionNotification = AVFAudio.AVAudioSession.interruptionNotification
    struct Route { let inputs: [FakePort] }
    nonisolated(unsafe) static let one = AVAudioSession()
    static func sharedInstance() -> AVAudioSession { one }
    var category = Category.playback, mode = Mode.default, categoryOptions: CategoryOptions = []
    var preferredInput: FakePort?, availableInputs: [FakePort]? = [FakePort("phone", .builtInMic)]
    var prefersNoInterruptionsFromSystemAlerts = false, refusesActive = false
    var currentRoute: Route { Route(inputs: [availableInputs!.first!]) }
    func setCategory(_ value: Category, mode: Mode, options: CategoryOptions) throws { category = value; self.mode = mode; categoryOptions = options }
    enum ActiveOptions { case notifyOthersOnDeactivation }
    func setActive(_ on: Bool, options: ActiveOptions? = nil) throws { if on && refusesActive { throw CaptionFailure.unavailable } }
    func setPreferredInput(_ port: FakePort?) throws { preferredInput = port }
    func setPrefersNoInterruptionsFromSystemAlerts(_ on: Bool) throws { prefersNoInterruptionsFromSystemAlerts = on }
}
enum AVAudioApplication { static func requestRecordPermission(_ done: @escaping (Bool) -> Void) { DispatchQueue.main.async { done(true) } } }
final class AVAudioEngine {
    final class Input {
        func outputFormat(forBus: Int) -> AVAudioFormat { AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)! }
        func installTap(onBus: Int, bufferSize: Int, format: AVAudioFormat, block: @escaping AVAudioNodeTapBlock) {}
        func removeTap(onBus: Int) {}
    }
    let inputNode = Input()
    func start() throws {}
    func stop() {}
}
/// The conversion has its own test (local-translation/test.py).
@MainActor final class CaptionAudioPipeline {
    static var failure: ((String) -> Void)?
    init(source: AVAudioFormat, target: AVAudioFormat, deliver: @escaping @MainActor (AVAudioPCMBuffer) -> Void, failure: @escaping @MainActor (String) -> Void) throws { Self.failure = failure }
    func makeTap() -> AVAudioNodeTapBlock { { _, _ in } }
    func close() {}
}
@MainActor final class UIApplication {
    static let shared = UIApplication()
    nonisolated static let didEnterBackgroundNotification = UIKit.UIApplication.didEnterBackgroundNotification
    var applicationState = UIKit.UIApplication.State.active
}
@MainActor final class AppleLiveSpeech {
    static var refuses = false
    var onText: ((String, Bool) -> Void)?, onFailure: ((String) -> Void)?
    func prepare(locale: Locale) async throws -> AVAudioFormat { if Self.refuses { throw CaptionFailure.unavailable }; return AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)! }
    func offer(_ buffer: AVAudioPCMBuffer) {}
    func stop() {}
}
enum AppleSpeech {
    static func status(_ code: String, completion: @escaping (NSDictionary) -> Void) { completion(["installed": true]) }
    static func prepare(_ code: String, progress: @escaping (Double) -> Void, completion: @escaping (String?) -> Void) { completion(nil) }
}
/// Never answers, so a queue behind it fills up.
@MainActor final class CaptionLocalTranslation {
    func translate(_ text: String, source: String, target: String) async throws -> String { try await Task.sleep(nanoseconds: 60_000_000_000); return text }
    func cancel() {}
}

@available(iOS 26.0, *)
extension AppleCaptionPanel {
    static func wait(_ what: String, _ done: () -> Bool) async {
        for _ in 0..<1500 { if done() { return }; try? await Task.sleep(nanoseconds: 20_000_000) }
        fatalError("no " + what + " after 30 s")
    }
    static func post(_ name: Notification.Name, _ info: [AnyHashable: Any]? = nil) { NotificationCenter.default.post(name: name, object: nil, userInfo: info) }
    static func interruption(_ type: AVAudioSession.InterruptionType) { post(AVAudioSession.interruptionNotification, [AVAudioSessionInterruptionTypeKey: type.rawValue]) }
    var bar: String { footer.button.accessibilityLabel ?? footer.button.configuration?.title ?? footer.button.title(for: .normal) ?? "" }
    var idle: Bool { !active && !starting }

    static func checkHold(_ on: Bool, _ when: String) {
        precondition(TIOScreenHeld("captions") == on && screenStaysOn == on, "the screen hold is " + (on ? "missing" : "left") + " " + when)
    }
    /// Every way captions end, from the page's side. "starting": while they still start.
    static let ways: [(name: String, starting: Bool, end: @MainActor (AppleCaptionPanel) -> Void)] = [
        ("Stop", false, { $0.toggleSession() }),
        ("Stop while starting", true, { $0.toggleSession() }),
        ("leaving the page", false, { $0.viewWillDisappear(false) }),
        ("leaving the page while starting", true, { $0.viewWillDisappear(false) }),
        ("the background", false, { _ in post(UIApplication.didEnterBackgroundNotification) }),
        ("the background while starting", true, { _ in post(UIApplication.didEnterBackgroundNotification) }),
        ("an interruption", false, { _ in interruption(.began) }),
        ("a route change", false, { _ in post(AVAudioSession.routeChangeNotification) }),
        ("a capture failure", false, { _ in CaptionAudioPipeline.failure?("capture_backpressure") }),
        ("a recogniser failure", false, { $0.speech.onFailure?("other") }),
        ("a full translation queue", false, { panel in for i in 0..<8 where panel.active { panel.receive("line \(i)", final: true) } }),
        ("the 20-minute limit", false, { $0.began = Date(timeIntervalSinceNow: -1201); $0.pump() }),
        ("the end of the glasses session", false, { $0.sid = "gone"; $0.pump() }),
        ("another feature's category", false, { panel in try! AVAudioSession.one.setCategory(.playback, mode: .default, options: []); panel.toggleSession() }),
        ("no recogniser", true, { _ in AppleLiveSpeech.refuses = true }),
        ("no audio session", true, { _ in AVAudioSession.one.refusesActive = true }),
        ("no glasses session", true, { _ in }),
    ]
    static func testEnds() async {
        let session = AVAudioSession.one
        for way in ways { for before in [false, true] {
            session.prefersNoInterruptionsFromSystemAlerts = before
            let panel = AppleCaptionPanel(style: .insetGrouped); panel.loadViewIfNeeded(); panel.glasses = false
            if way.name == "no glasses session" { panel.glasses = true }
            checkHold(false, "before the start")
            panel.start(); precondition(!panel.idle, way.name); checkHold(true, "after the start")
            if !way.starting {
                await wait("start before " + way.name) { panel.active }
                precondition(session.prefersNoInterruptionsFromSystemAlerts, "a ringing call may interrupt: " + way.name)
            }
            way.end(panel)
            await wait("end by " + way.name) { panel.idle }
            // A start that was still on its way must not take anything afterwards.
            if way.starting { try? await Task.sleep(nanoseconds: 400_000_000) }
            precondition(panel.idle && session.prefersNoInterruptionsFromSystemAlerts == before, "the audio preference is not back after " + way.name)
            precondition(session.category == .playback, way.name)
            checkHold(false, "after " + way.name)
            AppleLiveSpeech.refuses = false; session.refusesActive = false
        } }
    }
    static func testInterruption() async {
        for language in ["en", "zh"] {
            TAIL10n.language = language; let zh = language == "zh"
            let panel = AppleCaptionPanel(style: .insetGrouped); panel.loadViewIfNeeded(); panel.glasses = false; panel.start()
            await wait("start") { panel.active }
            // A call that rang out: iOS reports the end of an interruption, and captions go on.
            interruption(.ended); try? await Task.sleep(nanoseconds: 200_000_000); precondition(panel.active, "the end of an interruption stopped captions")
            interruption(.began); await wait("stop by a call") { panel.idle }
            precondition(panel.state.hasPrefix(zh ? "来电或其他 App 占用了麦克风" : "A call or another app took the microphone"), panel.state)
            precondition(panel.resumable && panel.bar == (zh ? "继续字幕" : "Resume captions"), panel.bar)
            // One tap starts them again.
            panel.toggleSession(); await wait("resume") { panel.active }
            post(AVAudioSession.routeChangeNotification); await wait("stop by the route") { panel.idle }
            precondition(!panel.resumable && panel.state.hasPrefix(zh ? "麦克风输入已改变" : "Microphone route changed"), panel.state)
        }
        TAIL10n.language = "en"
    }
}
nonisolated(unsafe) private var screenStaysOn = false
@available(iOS 26.0, *)
@main struct AppleCaptionPanelTests {
    static func main() async {
        TIOScreenHoldSetFlag({ screenStaysOn }, { screenStaysOn = $0 })
        TIOOpenLocalTranslation(nil)   // hands the page its host, as the Live captions tile does
        await AppleCaptionPanel.testInterruption()
        await AppleCaptionPanel.testEnds()
        print("PASS live captions page")
    }
}
