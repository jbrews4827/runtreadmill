import SwiftUI
#if os(iOS)
import UIKit
#endif

struct ContentView: View {
    @State private var monitor = HeartRateBluetoothManager()
    @State private var photoStore = DistancePhotoStore()
    @State private var activePhotoSlot: DistancePhotoSlot?
    @State private var isShowingCamera = false
    @State private var isShowingClearConfirm = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                heartRateSection
                distancePhotoSection
            }
            .padding()
            .navigationTitle("RUN FUN")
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
            #if os(iOS)
            .fullScreenCover(isPresented: $isShowingCamera) {
                cameraCaptureView
            }
            #else
            .sheet(isPresented: $isShowingCamera) {
                cameraCaptureView
            }
            #endif
            .confirmationDialog("저장된 거리 사진을 지울까요?", isPresented: $isShowingClearConfirm, titleVisibility: .visible) {
                Button("사진 지우기", role: .destructive) {
                    photoStore.clearAll()
                }
                Button("취소", role: .cancel) {}
            }
        }
    }

    private var heartRateSection: some View {
        VStack(spacing: 16) {
            if monitor.hasActiveConnection {
                VStack(spacing: 8) {
                    Text(monitor.connectedDeviceName ?? "심박계")
                        .font(.title3.weight(.semibold))
                    Text(monitor.statusMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 4) {
                    Text(heartRateText)
                        .font(.system(size: 72, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: monitor.heartRate)
                    Text("BPM")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)
                }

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
            } else {
                connectionMenu
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var distancePhotoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("달린 거리")
                .font(.headline)
            Text("트레드밀은 40분 단위입니다. 중간에 한 번, 끝난 뒤 한 번 거리 화면을 찍어 저장하세요.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                ForEach(DistancePhotoSlot.allCases) { slot in
                    photoSlotView(slot)
                }
            }

            if let message = photoStore.captureErrorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            if photoStore.firstImage != nil || photoStore.secondImage != nil {
                Button("사진 지우기", role: .destructive) {
                    isShowingClearConfirm = true
                }
                .font(.footnote)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func photoSlotView(_ slot: DistancePhotoSlot) -> some View {
        VStack(spacing: 8) {
            Button {
                startCapture(for: slot)
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.secondary.opacity(0.12))
                    if let image = photoStore.image(for: slot) {
                        Image(platformImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "camera")
                                .font(.title3)
                            Text("사진 찍기")
                                .font(.caption)
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)

            Text(slot.title)
                .font(.subheadline.weight(.semibold))
            Text(slot.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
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

    private var cameraCaptureView: some View {
        CameraPicker(
            onImage: { image in
                if let slot = activePhotoSlot {
                    photoStore.save(image, for: slot)
                }
                isShowingCamera = false
            },
            onCancel: {
                isShowingCamera = false
            }
        )
        .ignoresSafeArea()
    }

    private func startCapture(for slot: DistancePhotoSlot) {
        #if os(iOS)
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            photoStore.captureErrorMessage = "이 기기에서는 카메라를 사용할 수 없습니다."
            return
        }
        #endif
        photoStore.captureErrorMessage = nil
        activePhotoSlot = slot
        isShowingCamera = true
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
