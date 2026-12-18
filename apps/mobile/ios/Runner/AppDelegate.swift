import CoreBluetooth
import AVFoundation
import Flutter
import UIKit
import Metal
import CoreImage
import WebRTC

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var nearby: NearbyScanner?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      var effects = [String: AVAudioPlayer]()
      for name in ["select","play","dice","marble","turn","win"] {
        let key = FlutterDartProject.lookupKey(forAsset: "assets/sounds/\(name).wav")
        if let path = Bundle.main.path(forResource: key, ofType: nil) {
          effects[name] = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
          effects[name]?.prepareToPlay()
        }
      }
      FlutterMethodChannel(name: "majlis/effects", binaryMessenger: controller.binaryMessenger)
        .setMethodCallHandler { call, reply in
          if let player = effects[call.method] {
            player.volume = (call.arguments as? Bool == true) ? 0.15 : 0.6
            player.currentTime = 0
            player.play()
          }
          reply(nil)
        }
      nearby = NearbyScanner(controller.binaryMessenger)
      let channel = FlutterMethodChannel(name: "majlis/privacy", binaryMessenger: controller.binaryMessenger)
      channel.setMethodCallHandler { call, reply in
        guard call.method == "blur", let id = call.arguments as? String,
              let track = FlutterWebRTCPlugin.sharedSingleton()?.localTracks?[id] as? LocalVideoTrack,
              let device = MTLCreateSystemDefaultDevice() else { reply(false); return }
        track.addProcessing(MajlisVideoProcessor(device))
        reply(true)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

final class MajlisVideoProcessor: NSObject, ExternalVideoProcessingDelegate {
  private let context: CIContext
  init(_ device: MTLDevice) {
    context = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
    super.init()
  }
  func onFrame(_ frame: RTCVideoFrame) -> RTCVideoFrame {
    let width = Int(frame.width), height = Int(frame.height)
    let attributes = [kCVPixelBufferMetalCompatibilityKey: true,
                      kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
    var destination: CVPixelBuffer?
    guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA,
                             attributes, &destination) == kCVReturnSuccess,
          let output = destination else {
      // Never hand the captured frame back to the encoder on allocation failure.
      let blank = RTCMutableI420Buffer(width: 2, height: 2)
      return RTCVideoFrame(buffer: blank, rotation: frame.rotation, timeStampNs: frame.timeStampNs)
    }
    let bounds = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
    var image = CIImage(color: .black).cropped(to: bounds)
    if let input = frame.buffer as? RTCCVPixelBuffer {
      image = CIImage(cvPixelBuffer: input.pixelBuffer).clampedToExtent()
        .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 18.0])
        .cropped(to: bounds)
    }
    context.render(image, to: output)
    return RTCVideoFrame(buffer: RTCCVPixelBuffer(pixelBuffer: output),
                         rotation: frame.rotation, timeStampNs: frame.timeStampNs)
  }
}

private final class NearbyScanner: NSObject, CBCentralManagerDelegate {
  private let channel: FlutterMethodChannel
  private var central: CBCentralManager?
  private var active = false
  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "majlis/ble", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self = self else { reply(false); return }
      switch call.method {
      case "scan":
        self.active = true
        if let manager = self.central { self.centralManagerDidUpdateState(manager) }
        else { self.central = CBCentralManager(delegate: self, queue: nil) }
        reply(true)
      case "stop":
        self.active = false
        self.central?.stopScan()
        reply(true)
      default: reply(FlutterMethodNotImplemented)
      }
    }
  }
  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    if active && central.state == .poweredOn {
      central.scanForPeripherals(withServices: [CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E")])
    }
  }
  func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                      advertisementData data: [String: Any], rssi RSSI: NSNumber) {
    guard active else { return }
    if let raw = data[CBAdvertisementDataManufacturerDataKey] as? Data, raw.count == 6,
       raw[0] == 255, raw[1] == 255 {
      let pin = Int(raw[2]) * 65536 + Int(raw[3]) * 256 + Int(raw[4])
      channel.invokeMethod("found", arguments: "\(pin)-\(raw[5])")
    } else if let name = data[CBAdvertisementDataLocalNameKey] as? String {
      channel.invokeMethod("found", arguments: name)
    }
  }
}
