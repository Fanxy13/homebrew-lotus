// lotus-radio – the player of /radio (lib/cmd/radio.zsh), built once by lotus_swift_build (lib/core.zsh).
//
//   lotus-radio play <stream URL> --dir <folder> [--name <station>] [--volume 0–100] [--favicon <URL>]
//                    [--sleep <epoch seconds>] [--lotus <path of bin/lotus>] [--field key=value …]
//   lotus-radio find [--api <URL>] [--cache <file>] [--agent <name>] [key=value …]
//                    stations of radio-browser.info, one per line, tab-separated: name, stream, uuid, country code,
//                    codec, bitrate, logo, homepage, tags, clicks, votes. The key=value pairs go to its search
//                    (name=, tag=, countrycode=, limit=, order= …); broken stations are left out, the most listened first.
//                    Exit status 3: no server of radio-browser.info answered.
//   lotus-radio click <uuid> [--api <URL>] [--cache <file>] [--agent <name>]
//                    tells radio-browser.info that the station was played (its list of the most listened needs that)
//   lotus-radio region [<country code> [<language>]]
//                    this Mac's region (two letters) – or the name of a country in a language: region CH de → Schweiz
//
// radio-browser.info is a free directory that its community keeps, with several servers that come and go: the one
// that answered last is kept in --cache and asked first, then the others in a random order. --api names one (tests).
//
// Plays one internet radio station with AVPlayer – MP3, AAC, Ogg Opus and Vorbis, FLAC and HLS, http and https, nothing
// to install – and keeps playing on its own when the terminal closes (it leaves the terminal's session and ignores
// SIGHUP). It tells macOS what is playing (MPNowPlayingInfoCenter): the song shows in Control Center, the media keys
// and AirPods play and pause it, and Lotus' own start screen and /np see it like any other player. The name there is
// the program's signing identifier – lib/cmd/radio.zsh signs the build as "Lotus Radio".
//
// The folder (--dir, $LOTUS_STATE/radio) is how it talks with lib/cmd/radio.zsh:
//   now          what it is doing, one key=value per line, written whole each time (pid state name title url since
//                volume sleep error, and every --field). state: connecting · playing · buffering · paused ·
//                reconnecting · error. Removed when it stops – a file whose pid is gone is stale.
//   cmd          commands, one per line, read on SIGUSR1: play · pause · toggle · volume <0–100> · sleep <epoch, 0 = off> · stop
//   history.tsv  the songs it played: <epoch> TAB <station> TAB <song>, the last 1000
// SIGTERM and SIGINT stop it (the sound fades out). A station that never plays gives up after three tries and leaves
// state=error with the reason; one that played and drops out is reconnected, with longer pauses each time, for about
// ten minutes. After the Mac wakes up, and after a pause of more than ten seconds, it starts again from the live stream.

import AppKit
import AVFoundation
import Foundation
import MediaPlayer

func now() -> Int { Int(Date().timeIntervalSince1970) }
func oneLine(_ s: String) -> String {
  s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\t", with: " ")
    .trimmingCharacters(in: .whitespaces)
}

final class Radio: NSObject, AVPlayerItemMetadataOutputPushDelegate {
  let dir: URL
  let url: URL
  let name: String
  let favicon: String
  let lotus: String
  let fields: [(String, String)]
  var volume: Float
  var sleepAt: Int

  let player = AVPlayer()
  var item: AVPlayerItem?
  var playerWatch: NSKeyValueObservation?
  var itemWatch: NSKeyValueObservation?
  var tokens: [NSObjectProtocol] = []
  var signals: [DispatchSourceSignal] = []
  var timer: DispatchSourceTimer?

  var state = "connecting"
  var song = ""
  var error = ""
  let since = now()
  var played = false            // this station has played at least once
  var failures = 0
  var connectedAt = Date()
  var stalledSince: Date?
  var pausedAt: Date?
  var userPaused = false
  var stopping = false
  var artwork: MPMediaItemArtwork?

  init(url: URL, dir: URL, name: String, volume: Int, favicon: String, sleepAt: Int, lotus: String, fields: [(String, String)]) {
    self.url = url; self.dir = dir; self.name = name; self.favicon = favicon; self.lotus = lotus; self.fields = fields
    self.volume = Float(max(0, min(100, volume))) / 100
    self.sleepAt = sleepAt
    super.init()
  }

  // ── Playing ────────────────────────────────────────────────

  func start() {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    trimHistory()
    player.automaticallyWaitsToMinimizeStalling = true
    playerWatch = player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
      DispatchQueue.main.async { self?.timeControl(p.timeControlStatus) }
    }
    remoteCommands()
    listen()
    tick()
    loadArtwork()
    let wake = NSWorkspace.shared.notificationCenter
    tokens.append(wake.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
      guard let self = self, !self.userPaused, !self.stopping else { return }
      self.failures = 0
      self.connect()            // the buffer is from before the sleep: back to the live stream
    })
    connect()
  }

  func connect() {
    guard !stopping else { return }
    if let old = item {
      NotificationCenter.default.removeObserver(self, name: nil, object: old)
    }
    // a plain asset: with own HTTP headers AVFoundation loads through a path where App Transport Security refuses http://
    // stations (and it asks for the song titles, Icy-MetaData, by itself)
    let next = AVPlayerItem(url: url)
    next.preferredForwardBufferDuration = 6
    let meta = AVPlayerItemMetadataOutput(identifiers: nil)
    meta.setDelegate(self, queue: .main)
    next.add(meta)
    itemWatch = next.observe(\.status, options: [.new]) { [weak self] it, _ in
      DispatchQueue.main.async {
        guard let self = self, it === self.item, it.status == .failed else { return }
        self.fail(it.error?.localizedDescription ?? "The station did not answer")
      }
    }
    let nc = NotificationCenter.default
    nc.addObserver(self, selector: #selector(ended(_:)), name: .AVPlayerItemDidPlayToEndTime, object: next)
    nc.addObserver(self, selector: #selector(failedToEnd(_:)), name: .AVPlayerItemFailedToPlayToEndTime, object: next)
    item = next
    connectedAt = Date()
    stalledSince = nil
    state = played ? "reconnecting" : "connecting"
    error = ""
    player.replaceCurrentItem(with: next)
    player.volume = volume
    player.play()
    write()
  }

  @objc func ended(_ n: Notification) { DispatchQueue.main.async { self.fail("The stream ended") } }
  @objc func failedToEnd(_ n: Notification) {
    let e = n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
    DispatchQueue.main.async { self.fail(e?.localizedDescription ?? "The stream broke off") }
  }

  func timeControl(_ s: AVPlayer.TimeControlStatus) {
    guard !stopping else { return }
    switch s {
    case .playing:
      played = true; failures = 0; stalledSince = nil; error = ""
      state = "playing"
    case .waitingToPlayAtSpecifiedRate:
      if played && !userPaused { state = "buffering"; if stalledSince == nil { stalledSince = Date() } }
    case .paused:
      if userPaused { state = "paused" }
    @unknown default: break
    }
    nowPlaying()
    write()
  }

  // A station that never played gets three tries; one that played is called again for about ten minutes
  func fail(_ why: String) {
    guard !stopping else { return }
    failures += 1
    error = oneLine(why)
    if (!played && failures >= 3) || failures > 14 {
      state = "error"
      write()
      clearNowPlaying()
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(1) }
      return
    }
    state = played ? "reconnecting" : "connecting"
    player.pause()
    write()
    let wait = played ? min(pow(2.0, Double(failures - 1)), 60) : 1.5
    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
      guard let self = self, !self.userPaused else { return }
      self.connect()
    }
  }

  func pause() {
    guard !userPaused else { return }
    userPaused = true
    pausedAt = Date()
    player.pause()
    state = "paused"
    nowPlaying(); write()
  }

  func resume() {
    guard userPaused || state == "error" else { return }
    userPaused = false
    // live radio: after a longer pause the old buffer would play – start again from now
    if let p = pausedAt, Date().timeIntervalSince(p) > 10 { failures = 0; connect() } else { player.play() }
    pausedAt = nil
    nowPlaying(); write()
  }

  func setVolume(_ v: Int) {
    volume = Float(max(0, min(100, v))) / 100
    player.volume = volume
    write()
  }

  func stop(fade: Double = 0.5) {
    guard !stopping else { return }
    stopping = true
    let steps = 10
    let from = player.volume
    for i in 1...steps {
      DispatchQueue.main.asyncAfter(deadline: .now() + fade * Double(i) / Double(steps)) { [weak self] in
        guard let self = self else { return }
        self.player.volume = from * Float(steps - i) / Float(steps)
        if i == steps { self.finish() }
      }
    }
  }

  func finish() {
    player.pause()
    clearNowPlaying()
    // the state file is ours to remove only while it still names this process (a new station may have taken over)
    let f = dir.appendingPathComponent("now")
    if let text = try? String(contentsOf: f, encoding: .utf8), text.hasPrefix("pid=\(getpid())\n") {
      try? FileManager.default.removeItem(at: f)
    }
    exit(0)
  }

  // ── Once a second: the sleep timer, and a stream that stopped sending ─────────

  func tick() {
    let t = DispatchSource.makeTimerSource(queue: .main)
    t.schedule(deadline: .now() + 1, repeating: 1)
    t.setEventHandler { [weak self] in
      guard let self = self, !self.stopping else { return }
      if self.sleepAt > 0 {
        let left = self.sleepAt - now()
        if left <= 0 { self.stop(fade: 1); return }
        if left <= 20 { self.player.volume = self.volume * Float(left) / 20 }    // the last 20 seconds get quieter
      }
      if !self.userPaused {
        if let s = self.stalledSince, Date().timeIntervalSince(s) > 20 { self.fail("No sound for 20 seconds") }
        else if !self.played && self.state == "connecting" && Date().timeIntervalSince(self.connectedAt) > 15 {
          self.fail("The station did not answer in time")
        }
      }
    }
    t.resume()
    timer = t
  }

  // ── What is playing ───────────────────────────────────────

  func metadataOutput(_ output: AVPlayerItemMetadataOutput, didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                      from track: AVPlayerItemTrack?) {
    var title = "", artist = "", icy = ""
    for g in groups {
      for m in g.items {
        guard let v = m.stringValue.map(oneLine), !v.isEmpty else { continue }
        let id = m.identifier?.rawValue ?? ""
        if id == "icy/StreamTitle" { icy = v }
        else if m.commonKey == .commonKeyTitle { title = v }
        else if m.commonKey == .commonKeyArtist { artist = v }
      }
    }
    var s = icy.isEmpty ? (artist.isEmpty ? title : (title.isEmpty ? artist : "\(artist) - \(title)")) : icy
    if isSlogan(s) { s = "" }
    guard s != song else { return }
    song = s
    nowPlaying()
    write()
    if !s.isEmpty { remember(s) }
  }

  // Many stations send their own name and web address between the songs ("Radio X - the best mix - radiox.com"):
  // that is no song
  func isSlogan(_ s: String) -> Bool {
    let fold: (String) -> String = { $0.lowercased().filter { $0.isLetter || $0.isNumber } }
    let a = fold(s), b = fold(name)
    if a.isEmpty || a == "unknown" || a == "untitled" { return true }
    return !b.isEmpty && (a.hasPrefix(b) || b.hasPrefix(a))
  }

  func nowPlaying() {
    var info: [String: Any] = [
      MPNowPlayingInfoPropertyIsLiveStream: true,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
      MPNowPlayingInfoPropertyPlaybackRate: userPaused ? 0.0 : 1.0,
      MPMediaItemPropertyTitle: song.isEmpty ? name : song,
    ]
    if !song.isEmpty { info[MPMediaItemPropertyArtist] = name }
    if let a = artwork { info[MPMediaItemPropertyArtwork] = a }
    let c = MPNowPlayingInfoCenter.default()
    c.nowPlayingInfo = info
    c.playbackState = userPaused ? .paused : .playing
  }

  func clearNowPlaying() {
    let c = MPNowPlayingInfoCenter.default()
    c.nowPlayingInfo = nil
    c.playbackState = .stopped
  }

  // The station's logo for Control Center (and Lotus' cover on the start screen) – small pictures only
  func loadArtwork() {
    guard let u = URL(string: favicon), u.scheme == "https" || u.scheme == "http" else { return }
    var req = URLRequest(url: u, timeoutInterval: 8)
    req.setValue("Lotus Radio", forHTTPHeaderField: "User-Agent")
    URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
      guard let data = data, data.count < 2_000_000, let img = NSImage(data: data), img.size.width > 0 else { return }
      DispatchQueue.main.async {
        guard let self = self else { return }
        self.artwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        self.nowPlaying()
      }
    }.resume()
  }

  func remoteCommands() {
    let c = MPRemoteCommandCenter.shared()
    c.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
    c.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
    c.togglePlayPauseCommand.addTarget { [weak self] _ in
      guard let self = self else { return .commandFailed }
      self.userPaused ? self.resume() : self.pause()
      return .success
    }
    c.stopCommand.addTarget { [weak self] _ in self?.stop(); return .success }
    // the next and the previous of your favorite stations – Lotus starts it (and this player stops)
    if !lotus.isEmpty && FileManager.default.isExecutableFile(atPath: lotus) {
      c.nextTrackCommand.addTarget { [weak self] _ in self?.lotusRadio("next"); return .success }
      c.previousTrackCommand.addTarget { [weak self] _ in self?.lotusRadio("previous"); return .success }
    } else {
      c.nextTrackCommand.isEnabled = false
      c.previousTrackCommand.isEnabled = false
    }
    for cmd in [c.changePlaybackPositionCommand, c.skipForwardCommand, c.skipBackwardCommand, c.seekForwardCommand,
                c.seekBackwardCommand, c.changeRepeatModeCommand, c.changeShuffleModeCommand] {
      cmd.isEnabled = false
    }
  }

  func lotusRadio(_ what: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: lotus)
    p.arguments = ["radio", what, "--quiet"]
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run()
  }

  // ── Talking with lib/cmd/radio.zsh ─────────────────────────

  func listen() {
    for s in [SIGTERM, SIGINT, SIGUSR1, SIGHUP] { signal(s, SIG_IGN) }
    func on(_ s: Int32, _ f: @escaping () -> Void) {
      let src = DispatchSource.makeSignalSource(signal: s, queue: .main)
      src.setEventHandler(handler: f)
      src.resume()
      signals.append(src)
    }
    on(SIGTERM) { [weak self] in self?.stop() }
    on(SIGINT) { [weak self] in self?.stop() }
    on(SIGUSR1) { [weak self] in self?.commands() }
  }

  func commands() {
    let f = dir.appendingPathComponent("cmd")
    guard let text = try? String(contentsOf: f, encoding: .utf8) else { return }
    try? FileManager.default.removeItem(at: f)
    for line in text.split(separator: "\n") {
      let w = line.split(separator: " ").map(String.init)
      guard let verb = w.first else { continue }
      switch verb {
      case "pause": pause()
      case "play", "resume": resume()
      case "toggle": userPaused ? resume() : pause()
      case "stop": stop()
      case "volume": if w.count > 1, let v = Int(w[1]) { setVolume(v) }
      case "sleep": if w.count > 1, let v = Int(w[1]) { sleepAt = v; if v == 0 { player.volume = volume }; write() }
      default: break
      }
    }
  }

  func write() {
    guard !stopping || state == "error" else { return }
    var lines = [
      "pid=\(getpid())", "state=\(state)", "name=\(oneLine(name))", "title=\(song)", "url=\(url.absoluteString)",
      "since=\(since)", "volume=\(Int((volume * 100).rounded()))", "sleep=\(sleepAt)", "error=\(error)",
    ]
    for (k, v) in fields { lines.append("\(k)=\(oneLine(v))") }
    let f = dir.appendingPathComponent("now")
    let tmp = dir.appendingPathComponent(".now.\(getpid())")
    do {
      try (lines.joined(separator: "\n") + "\n").write(to: tmp, atomically: false, encoding: .utf8)
      _ = rename(tmp.path, f.path)
    } catch {}
  }

  func remember(_ s: String) {
    let f = dir.appendingPathComponent("history.tsv")
    let line = "\(now())\t\(oneLine(name))\t\(s)\n"
    if let h = FileHandle(forWritingAtPath: f.path) {
      h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile()
    } else {
      try? line.write(to: f, atomically: true, encoding: .utf8)
    }
  }

  func trimHistory() {
    let f = dir.appendingPathComponent("history.tsv")
    guard let text = try? String(contentsOf: f, encoding: .utf8) else { return }
    let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
    guard lines.count > 1200 else { return }
    try? (lines.suffix(1000).joined(separator: "\n") + "\n").write(to: f, atomically: true, encoding: .utf8)
  }
}

// ── The directory: radio-browser.info ─────────────────────────

enum Directory {
  static let known = ["de1", "de2", "fi1", "at1", "nl1"].map { "https://\($0).api.radio-browser.info" }

  // One GET, waited for → (body, HTTP status; 0 when there was no answer)
  static func get(_ url: URL, agent: String, timeout: Double) -> (Data?, Int) {
    var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
    req.setValue(agent, forHTTPHeaderField: "User-Agent")
    let done = DispatchSemaphore(value: 0)
    var body: Data?
    var code = 0
    URLSession.shared.dataTask(with: req) { d, r, _ in
      body = d
      code = (r as? HTTPURLResponse)?.statusCode ?? 0
      done.signal()
    }.resume()
    if done.wait(timeout: .now() + timeout + 1) == .timedOut { return (nil, 0) }
    return (body, code)
  }

  static func servers(api: String, cache: String) -> [String] {
    if !api.isEmpty { return [api] }
    var list: [String] = []
    if !cache.isEmpty, let s = try? String(contentsOfFile: cache, encoding: .utf8) {
      let last = s.trimmingCharacters(in: .whitespacesAndNewlines)
      if last.hasPrefix("https://") && last.hasSuffix(".api.radio-browser.info") { list.append(last) }
    }
    for k in known.shuffled() where !list.contains(k) { list.append(k) }
    return list
  }

  // The first server that gives a JSON answer to path?query → that answer; nil when none did
  static func ask(_ path: String, _ query: [URLQueryItem], api: String, cache: String, agent: String) -> Any? {
    for base in servers(api: api, cache: cache) {
      guard var c = URLComponents(string: base + path) else { continue }
      if !query.isEmpty { c.queryItems = query }
      guard let u = c.url else { continue }
      let (d, code) = get(u, agent: agent, timeout: api.isEmpty ? 6 : 10)
      guard code == 200, let d = d, let json = try? JSONSerialization.jsonObject(with: d) else { continue }
      if !cache.isEmpty && api.isEmpty { try? (base + "\n").write(toFile: cache, atomically: true, encoding: .utf8) }
      return json
    }
    return nil
  }

  static func text(_ v: Any?) -> String {
    switch v {
    case let s as String: return oneLine(s)
    case let n as NSNumber: return n.stringValue
    default: return ""
    }
  }

  static func find(_ pairs: [(String, String)], api: String, cache: String, agent: String) -> Int32 {
    var params: [String: String] = ["hidebroken": "true", "order": "clickcount", "reverse": "true", "limit": "40"]
    for (k, v) in pairs { params[k] = v }
    if params["order"] == "name" && pairs.first(where: { $0.0 == "reverse" }) == nil { params["reverse"] = "false" }
    let query = params.keys.sorted().map { URLQueryItem(name: $0, value: params[$0]) }
    guard let json = ask("/json/stations/search", query, api: api, cache: cache, agent: agent) else { return 3 }
    var out = ""
    for s in (json as? [[String: Any]]) ?? [] {
      var stream = text(s["url_resolved"])
      if stream.isEmpty { stream = text(s["url"]) }
      guard stream.hasPrefix("http://") || stream.hasPrefix("https://") else { continue }
      let name = text(s["name"])
      let row = [name.isEmpty ? stream : name, stream, text(s["stationuuid"]), text(s["countrycode"]).uppercased(),
                 text(s["codec"]), text(s["bitrate"]), text(s["favicon"]), text(s["homepage"]),
                 text(s["tags"]).replacingOccurrences(of: ",", with: ", "), text(s["clickcount"]), text(s["votes"])]
      out += row.joined(separator: "\t") + "\n"
    }
    FileHandle.standardOutput.write(out.data(using: .utf8)!)
    return 0
  }

  static func click(_ uuid: String, api: String, cache: String, agent: String) -> Int32 {
    let ok = uuid.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "-" }
    guard ok, !uuid.isEmpty else { return 2 }
    return ask("/json/url/" + uuid, [], api: api, cache: cache, agent: agent) == nil ? 3 : 0
  }
}

@main
struct Main {
  static func usage() -> Never {
    FileHandle.standardError.write("""
      usage: lotus-radio play <stream URL> --dir <folder> [--name <station>] [--volume 0-100] [--favicon <URL>] [--sleep <epoch>] [--lotus <path>] [--field key=value …]
             lotus-radio find [--api <URL>] [--cache <file>] [--agent <name>] [key=value …]
             lotus-radio click <uuid> [--api <URL>] [--cache <file>] [--agent <name>]
             lotus-radio region [<country code> [<language>]]

      """.data(using: .utf8)!)
    exit(2)
  }

  static func main() {
    var args = Array(CommandLine.arguments.dropFirst())
    if let verb = args.first, ["find", "click", "region"].contains(verb) {
      args.removeFirst()
      var api = "", cache = "", agent = "Lotus", uuid = ""
      var pairs: [(String, String)] = []
      var words: [String] = []
      while !args.isEmpty {
        let a = args.removeFirst()
        if ["--api", "--cache", "--agent"].contains(a) {
          guard !args.isEmpty else { usage() }
          let v = args.removeFirst()
          if a == "--api" { api = v } else if a == "--cache" { cache = v } else { agent = v }
        } else if verb == "find", let eq = a.firstIndex(of: "="), eq != a.startIndex {
          pairs.append((String(a[..<eq]), String(a[a.index(after: eq)...])))
        } else if verb == "click" && uuid.isEmpty {
          uuid = a
        } else if verb == "region" && words.count < 2 {
          words.append(a)
        } else { usage() }
      }
      switch verb {
      case "find": exit(Directory.find(pairs, api: api, cache: cache, agent: agent))
      case "click": exit(Directory.click(uuid, api: api, cache: cache, agent: agent))
      default:
        // without a code: this Mac's region (System Settings → Language & Region); with one: its name in a language
        if let code = words.first?.uppercased() {
          let lang = words.count > 1 ? words[1] : "en"
          print(Locale(identifier: lang).localizedString(forRegionCode: code) ?? code)
        } else {
          print(Locale.current.regionCode ?? "")
        }
        exit(0)
      }
    }
    guard args.count >= 2, args.removeFirst() == "play", let url = URL(string: args.removeFirst()),
          let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { usage() }
    var dir = "", name = "", favicon = "", lotus = "", volume = 60, sleepAt = 0
    var fields: [(String, String)] = []
    while !args.isEmpty {
      let k = args.removeFirst()
      guard !args.isEmpty else { usage() }
      let v = args.removeFirst()
      switch k {
      case "--dir": dir = v
      case "--name": name = v
      case "--favicon": favicon = v
      case "--lotus": lotus = v
      case "--volume": volume = Int(v) ?? 60
      case "--sleep": sleepAt = Int(v) ?? 0
      case "--field":
        if let eq = v.firstIndex(of: "="), eq != v.startIndex {
          let key = String(v[..<eq])
          if !["pid", "state", "name", "title", "url", "since", "volume", "sleep", "error"].contains(key) {
            fields.append((key, String(v[v.index(after: eq)...])))
          }
        }
      default: usage()
      }
    }
    guard !dir.isEmpty else { usage() }
    // on its own: closing the terminal (SIGHUP to its session) does not stop the radio
    setsid()
    let radio = Radio(url: url, dir: URL(fileURLWithPath: dir), name: name.isEmpty ? (url.host ?? "Radio") : name,
                      volume: volume, favicon: favicon, sleepAt: sleepAt, lotus: lotus, fields: fields)
    radio.start()
    withExtendedLifetime(radio) { RunLoop.main.run() }
  }
}
