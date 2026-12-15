import SwiftUI
import PhotosUI
import UserNotifications
import UniformTypeIdentifiers
import AVFoundation

@main
struct PingApp: App {
    let delegate = Delegate()
    init() { UNUserNotificationCenter.current().delegate = delegate }
    var body: some Scene { WindowGroup { ContentView() } }
}

// Shows notifications even while the app is open
final class Delegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }
}

let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
let sounds = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Sounds")

struct Field: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(12).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ContentView: View {
    @State private var title = "Hello"
    @State private var message = "This is my notification"
    @State private var date = Date()
    @State private var count = 1
    @State private var gap = 5
    @State private var random = true
    @State private var nonstop = false
    @State private var perDay = 5
    @State private var from = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var to = Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var photo: PhotosPickerItem?
    @State private var imageURL: URL?
    @State private var soundName: String?
    @State private var pickingSound = false
    @State private var status = ""

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.09, green: 0.06, blue: 0.22), .black],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    Text("Ping").font(.system(size: 40, weight: .heavy, design: .rounded))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    preview
                    card("Message", "text.bubble.fill") {
                        TextField("Title", text: $title).modifier(Field())
                        TextField("Message", text: $message).modifier(Field())
                    }
                    card("Image and sound", "sparkles") {
                        HStack(spacing: 12) {
                            PhotosPicker(selection: $photo, matching: .images) {
                                tile(imageURL == nil ? "Add image" : "Image added", "photo.fill", imageURL != nil)
                            }
                            Button { pickingSound = true } label: {
                                tile(soundName == nil ? "Add sound" : "Sound added", "music.note", soundName != nil)
                            }
                        }
                    }
                    card("Schedule", "clock.fill") {
                        Toggle("Nonstop (64 an hour)", isOn: $nonstop)
                        if !nonstop {
                        Picker("Mode", selection: $random) {
                            Text("Random").tag(true)
                            Text("Exact time").tag(false)
                        }
                        .pickerStyle(.segmented)
                        if random {
                            Stepper("Times a day: \(perDay)", value: $perDay, in: 1...30)
                            DatePicker("From", selection: $from, displayedComponents: .hourAndMinute)
                            DatePicker("Until", selection: $to, displayedComponents: .hourAndMinute)
                        } else {
                            DatePicker("Start", selection: $date)
                            Stepper("How many: \(count)", value: $count, in: 1...64)
                            Stepper("Seconds apart: \(gap)", value: $gap, in: 1...3600)
                        }
                        }
                    }
                    Button { Task { await schedule() } } label: {
                        Label("Schedule", systemImage: "paperplane.fill").font(.headline)
                            .frame(maxWidth: .infinity).padding()
                            .background(LinearGradient(colors: [.purple, .blue], startPoint: .leading, endPoint: .trailing))
                            .clipShape(Capsule())
                    }
                    Button("Cancel all", role: .destructive) {
                        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
                        status = "All cancelled"
                    }
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .preferredColorScheme(.dark)
        .tint(.purple)
        .onChange(of: photo) { item in Task { await loadImage(item) } }
        .fileImporter(isPresented: $pickingSound, allowedContentTypes: [.audio]) { importSound($0) }
    }

    var preview: some View {
        HStack(spacing: 12) {
            Image(systemName: "bell.badge.fill").font(.title2).frame(width: 44, height: 44)
                .background(Color.purple).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading) {
                Text(title).bold()
                Text(message).font(.subheadline)
            }
            .lineLimit(2)
            Spacer()
            // photo changes force this to redraw with the new picture
            if photo != nil, let path = imageURL?.path, let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    func card<Content: View>(_ name: String, _ icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(name, systemImage: icon).font(.headline)
            content()
        }
        .padding()
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 22))
    }

    func tile(_ text: String, _ icon: String, _ done: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : icon).font(.title)
            Text(text).font(.subheadline)
        }
        .frame(maxWidth: .infinity, minHeight: 90)
        .background(Color.purple.opacity(done ? 0.35 : 0.15), in: RoundedRectangle(cornerRadius: 16))
    }

    func loadImage(_ item: PhotosPickerItem?) async {
        guard let data = try? await item?.loadTransferable(type: Data.self),
              let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.8) else { return }
        let url = docs.appendingPathComponent("image.jpg")
        do { try jpeg.write(to: url); imageURL = url } catch { status = "Couldn't save image" }
    }

    func importSound(_ result: Result<URL, Error>) {
        guard case .success(let source) = result else { return }
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.lowercased()
        guard ["wav", "caf", "aif", "aiff"].contains(ext) else { status = "Use a WAV, CAF or AIFF file"; return }
        guard let player = try? AVAudioPlayer(contentsOf: source), player.duration < 30 else {
            status = "Sound must be under 30 seconds"; return
        }
        do {
            try FileManager.default.createDirectory(at: sounds, withIntermediateDirectories: true)
            let name = UUID().uuidString + "." + ext
            try FileManager.default.copyItem(at: source, to: sounds.appendingPathComponent(name))
            soundName = name
            status = "Sound added"
        } catch { status = "Couldn't save sound" }
    }

    func schedule() async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            status = "Turn on notifications for Ping in Settings"; return
        }
        // nonstop needs all 64 slots, so clear anything already waiting
        if nonstop { center.removeAllPendingNotificationRequests() }
        let free = nonstop ? 64 : 64 - (await center.pendingNotificationRequests()).count
        guard free > 0 else { status = "Queue is full (64). Cancel some first."; return }
        var times: [Date] = []
        if nonstop {
            times = Array(repeating: Date(), count: 64)
        } else if random {
            let cal = Calendar.current
            let a = cal.dateComponents([.hour, .minute], from: from)
            let b = cal.dateComponents([.hour, .minute], from: to)
            let first = a.hour! * 60 + a.minute!
            let last = b.hour! * 60 + b.minute!
            guard last > first else { status = "Until must be later than From"; return }
            // fill the free slots, one day after another
            var day = cal.startOfDay(for: Date())
            while times.count < free {
                let today = (0..<perDay).compactMap { _ -> Date? in
                    let minute = Int.random(in: first...last)
                    return cal.date(bySettingHour: minute / 60, minute: minute % 60,
                                    second: Int.random(in: 0..<60), of: day)
                }
                times += today.filter { $0.timeIntervalSinceNow > 3 }.sorted()
                day = cal.date(byAdding: .day, value: 1, to: day)!
            }
            times = Array(times.prefix(free))
        } else {
            let start = max(date, Date().addingTimeInterval(3))
            times = (0..<min(count, free)).map { start.addingTimeInterval(Double($0 * gap)) }
        }
        var added = 0
        for (i, time) in times.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = message
            content.sound = soundName.map { UNNotificationSound(named: UNNotificationSoundName($0)) } ?? .default
            if let imageURL {
                // iOS moves attachment files, so each notification needs its own copy
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
                if (try? FileManager.default.copyItem(at: imageURL, to: copy)) != nil,
                   let file = try? UNNotificationAttachment(identifier: "img", url: copy) {
                    content.attachments = [file]
                }
            }
            let trigger: UNNotificationTrigger
            if nonstop {
                // 64 slots spread over an hour, each repeating every hour
                let offset = i * 3600 / 64
                trigger = UNCalendarNotificationTrigger(
                    dateMatching: DateComponents(minute: offset / 60, second: offset % 60), repeats: true)
            } else {
                trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(time.timeIntervalSinceNow, 1), repeats: false)
            }
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)
            if (try? await center.add(request)) != nil { added += 1 }
        }
        status = nonstop ? "Nonstop on: \(added) an hour. Tap Cancel all to stop." : "Scheduled \(added), last one \(times.last!.formatted(date: .abbreviated, time: .shortened))"
    }
}
