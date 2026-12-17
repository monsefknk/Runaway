import RunawayKit
import SwiftUI

struct MenuView: View {
    @Bindable var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(14)
            Divider()
            if store.hogs.isEmpty {
                calm.padding(14)
            } else {
                section("Running hot") {
                    ForEach(store.hogs) { HogRow(hog: $0, store: store) }
                }
            }
            Divider()
            section("Busiest right now") {
                if store.busiest.isEmpty {
                    Text("Everything is quiet.").font(.callout).foregroundStyle(.secondary)
                }
                ForEach(store.busiest) { BusyRow(hog: $0) }
            }
            Divider()
            settings.padding(14)
            Divider()
            HStack {
                Button("Quit Runaway") { NSApp.terminate(nil) }.keyboardShortcut("q")
                Spacer()
            }
            .buttonStyle(.borderless).padding(.horizontal, 14).padding(.vertical, 10)
        }
        .frame(width: 380)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: store.hogs.isEmpty ? "gauge.with.dots.needle.33percent" : "flame.fill")
                .font(.title2).foregroundStyle(store.hogs.isEmpty ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text("Runaway").font(.headline)
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var status: String {
        if !store.watching { return "Paused while on the power adapter" }
        return store.onBattery ? "Watching · on battery" : "Watching · always on"
    }

    private var calm: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(store.watching ? "Nothing is running hot." : "Watching starts when you unplug.")
                .font(.callout.weight(.medium))
            Text("You'll get a notification when a process averages over \(Words.percent(store.percent)) of a CPU core for \(Int(store.minutes)) minutes.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
        .padding(14)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Alert above")
                Picker("Percent", selection: $store.percent) {
                    ForEach([50.0, 80, 100, 200], id: \.self) { Text(Words.percent($0)).tag($0) }
                }
                .labelsHidden().fixedSize()
                Text("for")
                Picker("Minutes", selection: $store.minutes) {
                    ForEach([2.0, 5, 10, 20], id: \.self) { Text("\(Int($0)) min").tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            Picker("Watch", selection: $store.mode) {
                Text("On battery").tag(WatchMode.battery)
                Text("Always").tag(WatchMode.always)
            }
            .pickerStyle(.segmented)
            Toggle("Ignore the app I'm using", isOn: $store.ignoreFrontmost)
            if !store.ignored.isEmpty {
                HStack {
                    Text("Ignoring \(store.ignored.joined(separator: ", "))").lineLimit(1).truncationMode(.tail).foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear") { store.clearIgnored() }.buttonStyle(.borderless)
                }
                .font(.caption)
            }
            Toggle("Open at login", isOn: Binding(get: { store.opensAtLogin }, set: { store.opensAtLogin = $0 }))
        }
    }
}

struct HogRow: View {
    var hog: Hog
    var store: Store

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: Store.icon(for: hog)).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(hog.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Button(store.asked.contains(hog.pid) ? "Force Quit" : "Quit") { store.quit(hog.pid) }
                .controlSize(.small)
            Button { store.ignore(hog) } label: { Image(systemName: "eye.slash") }
                .buttonStyle(.borderless)
                .help("Never alert about \(Apps.key(name: hog.name, path: hog.path))")
        }
    }

    private var detail: String {
        let usage = "\(Words.percent(hog.percent)) for \(Words.duration(hog.seconds))"
        guard let app = hog.app, app != hog.name else { return usage }
        return "\(app) · \(usage)"
    }
}

struct BusyRow: View {
    var hog: Hog

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: Store.icon(for: hog)).resizable().frame(width: 18, height: 18)
            Text(hog.name).font(.callout).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Capsule().fill(.quaternary).frame(width: 60, height: 5)
                .overlay(alignment: .leading) {
                    Capsule().fill(hog.percent >= 80 ? Color.orange : Color.accentColor)
                        .frame(width: 60 * min(hog.percent / 100, 1), height: 5)
                }
            Text(Words.percent(hog.percent)).font(.callout.monospacedDigit()).frame(width: 44, alignment: .trailing)
        }
    }
}
