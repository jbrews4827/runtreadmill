import SwiftUI

struct ContentView: View {
    @State private var monitor = HeartRateBluetoothManager()

    var body: some View {
        NavigationStack {
            Group {
                if monitor.hasActiveConnection {
                    connectedView
                } else {
                    connectionMenu
                }
            }
            .navigationTitle("심박수")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("연결") {
                        monitor.openConnectionMenu()
                    }
                }
            }
            .sheet(isPresented: connectionSheetPresented) {
                NavigationStack {
                    connectionMenu
                        .navigationTitle("연결")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("닫기") {
                                    monitor.isShowingConnectionMenu = false
                                    monitor.stopScanning()
                                }
                            }
                        }
                }
                .onAppear {
                    monitor.startScanning()
                }
            }
        }
    }

    private var connectedView: some View {
        VStack(spacing: 28) {
            Spacer()

            VStack(spacing: 8) {
                Text(monitor.connectedDeviceName ?? "심박계")
                    .font(.title2.weight(.semibold))
                Text(monitor.statusMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 4) {
                Text(heartRateText)
                    .font(.system(size: 88, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: monitor.heartRate)
                Text("BPM")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 12) {
                Button("다른 장치 연결") {
                    monitor.openConnectionMenu()
                }
                .buttonStyle(.bordered)

                Button("연결 해제", role: .destructive) {
                    monitor.disconnect()
                }
                .buttonStyle(.bordered)
            }
            .padding(.bottom, 24)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var connectionMenu: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(monitor.statusMessage)
                        .font(.headline)
                    Text("목록에서 블루투스 심박계를 선택하세요.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section("블루투스 심박계") {
                if monitor.discoveredDevices.isEmpty {
                    HStack {
                        ProgressView()
                        Text(scanPlaceholder)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(monitor.discoveredDevices) { device in
                        Button {
                            monitor.connect(to: device)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(device.name)
                                        .foregroundStyle(.primary)
                                    Text(device.id.uuidString)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(device.rssi) dBm")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if monitor.connectionState == .scanning || monitor.connectionState == .reconnecting {
                Text("검색 중...")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 12)
            }
        }
    }

    private var connectionSheetPresented: Binding<Bool> {
        Binding(
            get: { monitor.isShowingConnectionMenu && monitor.hasActiveConnection },
            set: { monitor.isShowingConnectionMenu = $0 }
        )
    }

    private var heartRateText: String {
        if let heartRate = monitor.heartRate {
            return "\(heartRate)"
        }
        return "--"
    }

    private var scanPlaceholder: String {
        switch monitor.connectionState {
        case .bluetoothOff:
            return "블루투스를 켜 주세요."
        case .unauthorized:
            return "설정에서 블루투스 권한을 허용해 주세요."
        case .bluetoothUnavailable:
            return "블루투스를 사용할 수 없습니다."
        default:
            return "주변 심박계를 찾는 중..."
        }
    }
}

#Preview {
    ContentView()
}
