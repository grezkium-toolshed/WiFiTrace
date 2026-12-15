import CoreAudio
import XCTest
@testable import WiFiTrace

final class AudioPeripheralTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testConnectionsAndDefaultRoutesAreIndependent() {
        var sampler = AudioPeripherals()
        let builtIn: [AudioDeviceID: UInt32] = [1: kAudioDeviceTransportTypeBuiltIn]
        var attached = builtIn
        attached[2] = kAudioDeviceTransportTypeHDMI
        attached[3] = kAudioDeviceTransportTypeBluetooth
        XCTAssertEqual(sampler.changes(to: snapshot(builtIn), at: start), [])

        let plug = start.addingTimeInterval(2)
        XCTAssertEqual(sampler.changes(to: snapshot(attached), at: plug), [
            .init(time: plug, kind: .audioConnected, name: "Bluetooth audio"),
            .init(time: plug, kind: .audioConnected, name: "HDMI audio")
        ])
        let route = start.addingTimeInterval(4)
        XCTAssertEqual(sampler.changes(to: snapshot(attached, input: 3, output: 2), at: route), [
            .init(time: route, kind: .audioInput, name: "Bluetooth audio"),
            .init(time: route, kind: .audioOutput, name: "HDMI audio")
        ])
        let unplug = start.addingTimeInterval(6)
        XCTAssertEqual(sampler.changes(to: snapshot(builtIn), at: unplug), [
            .init(time: unplug, kind: .audioDisconnected, name: "Bluetooth audio"),
            .init(time: unplug, kind: .audioDisconnected, name: "HDMI audio"),
            .init(time: unplug, kind: .audioInput, name: "Built-in audio"),
            .init(time: unplug, kind: .audioOutput, name: "Built-in audio")
        ])
    }

    func testChangingIDsAndEndpointCountsWithinATransportIsSilent() {
        var sampler = AudioPeripherals()
        let pair = snapshot([1: kAudioDeviceTransportTypeBluetooth, 2: kAudioDeviceTransportTypeBluetoothLE])
        let other = snapshot([4: kAudioDeviceTransportTypeBluetoothLE], input: 4, output: 4)
        XCTAssertEqual(sampler.changes(to: pair, at: start), [])
        XCTAssertEqual(sampler.changes(to: other, at: start.addingTimeInterval(2)), [])
    }

    func testUnknownDefaultDoesNotInventRouteChange() {
        var sampler = AudioPeripherals()
        let devices: [AudioDeviceID: UInt32] = [1: kAudioDeviceTransportTypeUSB, 2: kAudioDeviceTransportTypeDisplayPort]
        XCTAssertEqual(sampler.changes(to: snapshot(devices, input: kAudioObjectUnknown), at: start), [])
        let time = start.addingTimeInterval(2)
        XCTAssertEqual(sampler.changes(to: snapshot(devices, output: 2), at: time), [
            .init(time: time, kind: .audioOutput, name: "DisplayPort audio")
        ])
    }

    func testIncompleteReadsResetAndLongGapsRequireFreshBaseline() {
        var sampler = AudioPeripherals()
        let first = snapshot([1: kAudioDeviceTransportTypeBuiltIn])
        let second = snapshot([1: kAudioDeviceTransportTypeUSB])
        let partial = AudioPeripherals.Snapshot(devices: [1, 2], input: 1, output: 1) {
            $0 == 1 ? kAudioDeviceTransportTypeBuiltIn : nil
        }
        XCTAssertNil(partial)
        XCTAssertNil(snapshot([1: kAudioDeviceTransportTypeUnknown]))
        XCTAssertNil(snapshot([1: kAudioDeviceTransportTypeUSB], output: 2))
        XCTAssertEqual(sampler.changes(to: first, at: start), [])
        XCTAssertEqual(sampler.changes(to: partial, at: start.addingTimeInterval(2)), [])
        XCTAssertEqual(sampler.changes(to: second, at: start.addingTimeInterval(4)), [])
        sampler.reset()
        XCTAssertEqual(sampler.changes(to: first, at: start.addingTimeInterval(6)), [])
        XCTAssertEqual(sampler.changes(to: second, at: start.addingTimeInterval(20)), [])
    }

    private func snapshot(_ devices: [AudioDeviceID: UInt32], input: AudioDeviceID = 1,
                          output: AudioDeviceID = 1) -> AudioPeripherals.Snapshot? {
        .init(devices: Array(devices.keys), input: input, output: output) { devices[$0] }
    }
}
