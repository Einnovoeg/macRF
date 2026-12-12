import SwiftUI
import MapKit
import SDRKit

struct AircraftView: View {
    @EnvironmentObject private var model: AppModel
    // No assumed position: the map opens automatically and only recentres on
    // a location the operator actually entered, or on decoded aircraft.
    @State private var camera: MapCameraPosition = .automatic
    @State private var selection: String?

    private var positioned: [PositionedAircraft] {
        model.aircraft.compactMap { plane in
            guard let coordinate = plane.coordinate else { return nil }
            return PositionedAircraft(track: plane,
                                      coordinate: CLLocationCoordinate2D(latitude: coordinate.latitude,
                                                                         longitude: coordinate.longitude))
        }
    }

    private var selected: AircraftTrack? {
        model.aircraft.first { $0.icao == selection }
    }

    var body: some View {
        HSplitView {
            Map(position: $camera) {
                ForEach(positioned) { plane in
                    Annotation(plane.track.displayName, coordinate: plane.coordinate) {
                        AircraftMarker(track: plane.track,
                                       highlighted: selection == plane.track.icao,
                                       onSelect: { selection = plane.track.icao })
                    }
                }
                if let location = model.receiverLocation {
                    Annotation("Receiver",
                               coordinate: CLLocationCoordinate2D(latitude: location.latitude,
                                                                  longitude: location.longitude)) {
                        ZStack {
                            Circle().fill(Palette.amber.opacity(0.2)).frame(width: 26, height: 26)
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Palette.amber)
                        }
                    }
                }
            }
            .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
            .frame(minWidth: 520)

            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AIRCRAFT")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .tracking(1.4)
                            .foregroundStyle(Palette.muted)
                        Text("\(model.aircraft.count) tracked")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.text)
                    }
                    Spacer()
                    Menu {
                        Button("CSV…") { model.exportData(.aircraft, as: .csv) }
                        Button("JSON…") { model.exportData(.aircraft, as: .json) }
                        Button("GeoJSON…") { model.exportData(.aircraft, as: .geoJSON) }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 86)
                    .controlSize(.small)
                    .disabled(model.aircraft.isEmpty)
                    .help("Write the tracked aircraft to a CSV, JSON or GeoJSON file")
                    if model.canTune(frequency: 1_090_000_000) {
                        Button("Tune SDR") { model.tuneADSB() }
                            .controlSize(.small)
                            .help("Tune the selected radio to 1090 MHz ADS-B")
                    }
                    Button {
                        recenter()
                    } label: {
                        Image(systemName: "location")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.muted)
                }
                .padding(14)

                Divider().overlay(Palette.stroke)

                if model.aircraft.isEmpty {
                    ContentUnavailableView("No aircraft yet",
                                           systemImage: "airplane",
                                           description: Text("Listening on 1090 MHz. Aircraft appear when a valid ADS-B message is decoded; the map is never filled with invented traffic."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(model.aircraft) { plane in
                                AircraftRow(track: plane, selected: selection == plane.icao)
                                    .onTapGesture { selection = plane.icao }
                                Divider().overlay(Palette.stroke.opacity(0.4))
                            }
                        }
                    }
                }

                if let selected {
                    Divider().overlay(Palette.stroke)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(selected.displayName)
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            Spacer()
                            Text(selected.icao)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                        }
                        HStack(spacing: 16) {
                            StatPill(label: "Altitude", value: selected.altitudeFeet.map { "\($0) ft" } ?? "—")
                            StatPill(label: "Speed", value: selected.groundSpeedKt.map { String(format: "%.0f kt", $0) } ?? "—")
                            StatPill(label: "Track", value: selected.trackDeg.map { String(format: "%.0f°", $0) } ?? "—")
                        }
                        HStack(spacing: 16) {
                            StatPill(label: "Vertical", value: selected.verticalRateFPM.map { String(format: "%.0f fpm", $0) } ?? "—")
                            StatPill(label: "Distance", value: selected.distanceNM.map { String(format: "%.1f NM", $0) } ?? "—")
                            StatPill(label: "Squawk", value: selected.squawk ?? "—")
                        }
                        if let source = selected.source {
                            Text("Heard by \(source)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(14)
                }
            }
            .frame(minWidth: 300, maxWidth: 380)
            .background(Palette.panel)
        }
        .onAppear(perform: recenter)
    }

    private func recenter() {
        if let location = model.receiverLocation {
            camera = .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude),
                span: MKCoordinateSpan(latitudeDelta: 1.6, longitudeDelta: 1.6)))
            return
        }
        // Without a receiver position, frame the aircraft that were actually
        // decoded; with none, leave MapKit's automatic framing alone.
        let coordinates = positioned.map(\.coordinate)
        guard let first = coordinates.first else {
            camera = .automatic
            return
        }
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)
        let minLat = latitudes.min() ?? first.latitude
        let maxLat = latitudes.max() ?? first.latitude
        let minLon = longitudes.min() ?? first.longitude
        let maxLon = longitudes.max() ?? first.longitude
        camera = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                           longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(latitudeDelta: max(0.4, (maxLat - minLat) * 1.8),
                                   longitudeDelta: max(0.4, (maxLon - minLon) * 1.8))))
    }
}

private struct PositionedAircraft: Identifiable {
    var track: AircraftTrack
    var coordinate: CLLocationCoordinate2D

    var id: String { track.icao }
}

struct AircraftMarker: View {
    var track: AircraftTrack
    var highlighted: Bool
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 2) {
                Image(systemName: "airplane")
                    .font(.system(size: 12, weight: .bold))
                    .rotationEffect(.degrees((track.trackDeg ?? 0) - 90))
                    .foregroundStyle(highlighted ? Palette.amber : Palette.accent)
                Text(track.displayName)
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 3)
                    .background(Palette.background.opacity(0.65))
                    .foregroundStyle(Palette.text)
            }
        }
        .buttonStyle(.plain)
    }
}

struct AircraftRow: View {
    var track: AircraftTrack
    var selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "airplane")
                .font(.system(size: 10))
                .rotationEffect(.degrees((track.trackDeg ?? 0) - 90))
                .foregroundStyle(selected ? Palette.amber : Palette.accent)
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.displayName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.text)
                Text(track.altitudeFeet.map { "\($0) ft" } ?? track.category)
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(track.distanceNM.map { String(format: "%.1f NM", $0) } ?? "—")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.text.opacity(0.8))
                Text(track.groundSpeedKt.map { String(format: "%.0f kt", $0) } ?? "—")
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(selected ? Palette.panelRaised : Color.clear)
        .contentShape(Rectangle())
    }
}
