import AVFoundation

/// Reports the selected audio route, not the list of paired Bluetooth devices.
/// Device names can be changed by the user and never prove sensor support.
struct ATHLTHAirPodsRoute: Equatable {
    let name: String?
    let uid: String?

    static func current() -> Self {
        let port = AVAudioSession.sharedInstance().currentRoute.outputs.first {
            [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType)
        }
        return Self(name: port?.portName, uid: port?.uid)
    }

    func isRecognized(rememberedUID: String) -> Bool {
        guard let uid, !uid.isEmpty else { return false }
        return name?.localizedCaseInsensitiveContains("AirPods") == true ||
            (!rememberedUID.isEmpty && uid == rememberedUID)
    }

    /// The picture that fits the name best. Only for show.
    var symbol: String {
        guard let name else { return "airpodspro" }
        if name.localizedCaseInsensitiveContains("Max") { return "airpodsmax" }
        if name.localizedCaseInsensitiveContains("Pro") { return "airpodspro" }
        return "airpods"
    }
}
