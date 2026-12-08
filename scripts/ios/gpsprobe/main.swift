// Minimal CoreLocation client for gps_probe.sh: prints every delegate fix and the
// cached .location with PUBLIC coordinates (locationd's own log redacts them).
// Restarts updates every 30 s like the driver app's watch restart, tagged so
// a "first fix after restart = boot point" replay shows up on its own.
import UIKit
import CoreLocation

setvbuf(stdout, nil, _IOLBF, 0)
func say(_ s: String) { print("GPSPROBE \(s)"); NSLog("GPSPROBE %@", s) }
func fmt(_ l: CLLocation) -> String {
  String(format: "%.5f,%.5f age=%.1f", l.coordinate.latitude, l.coordinate.longitude, -l.timestamp.timeIntervalSinceNow)
}

final class App: UIResponder, UIApplicationDelegate, CLLocationManagerDelegate {
  var window: UIWindow?
  let m = CLLocationManager()
  var sinceRestart = 0

  func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
    window = UIWindow(frame: UIScreen.main.bounds)
    window?.rootViewController = UIViewController()
    window?.makeKeyAndVisible()
    m.delegate = self
    m.desiredAccuracy = kCLLocationAccuracyBestForNavigation
    m.distanceFilter = kCLDistanceFilterNone
    m.requestAlwaysAuthorization()
    m.startUpdatingLocation()
    say("started")
    Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
      if let l = self.m.location { say("cached \(fmt(l))") }
    }
    Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
      self.m.stopUpdatingLocation(); self.sinceRestart = 0; self.m.startUpdatingLocation(); say("restart")
    }
    return true
  }

  func locationManager(_ m: CLLocationManager, didUpdateLocations ls: [CLLocation]) {
    for l in ls { sinceRestart += 1; say("delegate#\(sinceRestart) \(fmt(l))") }
  }
  func locationManager(_ m: CLLocationManager, didFailWithError e: Error) { say("error \(e)") }
  func locationManagerDidChangeAuthorization(_ m: CLLocationManager) { say("auth \(m.authorizationStatus.rawValue)") }
}

UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(App.self))
