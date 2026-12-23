import SwiftUI
import AVFoundation

struct ContentView: View {
    @State private var monitor = HeartRateBluetoothManager()
    @State private var photoStore = DistancePhotoStore()
    @State private var themeStore = BackgroundThemeStore()
    @State private var activePhotoSlot: DistancePhotoSlot?
    @State private var isShowingCamera = false
    @State private var isShowingClearConfirm = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                #if os(iOS)
                Text("RUN FUN")
                    .font(.largeTitle.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                #endif
                backgroundPicker
                heartRateSection
                    .padding(.top, 28)
                distancePhotoSection
                    .padding(.top, 28)
            }
            .padding(.horizontal)
            .padding(.bottom)
            .padding(.top, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeStore.selected.color.ignoresSafeArea())
            .navigationTitle("RUN FUN")
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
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
                .background(themeStore.selected.color.ignoresSafeArea())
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

    private var backgroundPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                ForEach(BackgroundTheme.allCases) { theme in
                    Button {
                        themeStore.selected = theme
                    } label: {
                        VStack(spacing: 6) {
                            Circle()
                                .fill(theme.color)
                                .frame(width: 34, height: 34)
                                .overlay {
                                    Circle()
                                        .strokeBorder(
                                            themeStore.selected == theme ? Color.primary.opacity(0.7) : Color.primary.opacity(0.18),
                                            lineWidth: themeStore.selected == theme ? 2.5 : 1
                                        )
                                }
                            Text(theme.name)
                                .font(.caption2)
                                .foregroundStyle(themeStore.selected == theme ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(theme.name)
                    .accessibilityAddTraits(themeStore.selected == theme ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                        .font(.system(size: 94, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(heartRateColor)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: monitor.heartRate)
                    heartRateZoneBar
                    Text("BPM")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)
                    blinkingHeartRateDot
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
            Text("중간에 한 번, 끝난 뒤 한 번 거리 화면을 찍어 저장하세요.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)

            if photoStore.firstImage != nil || photoStore.secondImage != nil {
                totalDistanceView
            }

            HStack(spacing: 16) {
                ForEach(DistancePhotoSlot.allCases) { slot in
                    photoSlotView(slot)
                }
            }

            if let message = photoStore.captureErrorMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else if photoStore.hasUnrecognizedPhoto {
                Text("사진에서 거리를 읽지 못했습니다.")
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
        let isActive = isShowingCamera && activePhotoSlot == slot

        return VStack(spacing: 8) {
            Button {
                startCapture(for: slot)
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.secondary.opacity(0.12))
                    if let image = photoStore.image(for: slot) {
                        Image(platformImage: image)
                            .resizable()
                            .scaledToFit()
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
                .frame(width: 144, height: 144)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(PhotoSlotButtonStyle(isActive: isActive))
            .sensoryFeedback(.impact(weight: .medium), trigger: isActive) { _, now in
                now
            }

            Text(slot.title)
                .font(.subheadline.weight(.semibold))
            Text(slotDistanceText(for: slot))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    private var totalDistanceView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("총 달린 거리")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(totalDistanceText)
                .font(.title2.weight(.bold))
                .monospacedDigit()
        }
    }

    private var totalDistanceText: String {
        if !photoStore.recognizingSlots.isEmpty && photoStore.totalDistance == nil {
            return "인식 중..."
        }
        if let total = photoStore.totalDistance {
            return distanceText(total)
        }
        return "-- km"
    }

    private func slotDistanceText(for slot: DistancePhotoSlot) -> String {
        if photoStore.recognizingSlots.contains(slot) {
            return "인식 중..."
        }
        if let distance = photoStore.distance(for: slot) {
            return distanceText(distance)
        }
        if photoStore.image(for: slot) != nil {
            return "인식 실패"
        }
        return " "
    }

    private func distanceText(_ value: Double) -> String {
        String(format: "%.2f km", value)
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
        .scrollContentBackground(.hidden)
        .background(themeStore.selected.color)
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
        guard AVCaptureDevice.default(for: .video) != nil else {
            photoStore.captureErrorMessage = "이 기기에서는 카메라를 사용할 수 없습니다."
            return
        }
        #endif
        photoStore.captureErrorMessage = nil
        activePhotoSlot = slot
        #if os(iOS)
        IOSCameraWarmup.prepare()
        #endif
        isShowingCamera = true
    }

    private var connectionSheetPresented: Binding<Bool> {
        Binding(
            get: { monitor.isShowingConnectionMenu && monitor.hasActiveConnection },
            set: { monitor.isShowingConnectionMenu = $0 }
        )
    }

    private var blinkingHeartRateDot: some View {
        TimelineView(.periodic(from: .now, by: 0.6)) { context in
            let isReceiving = monitor.isReceivingHeartRate(at: context.date)
            let isVisible = Int(context.date.timeIntervalSinceReferenceDate / 0.6).isMultiple(of: 2)
            Circle()
                .fill(Color.red)
                .frame(width: 10, height: 10)
                .opacity(isReceiving ? (isVisible ? 1 : 0.18) : 0)
                .accessibilityHidden(true)
        }
        .padding(.top, 6)
    }

    private var heartRateText: String {
        if let heartRate = monitor.heartRate {
            return "\(heartRate)"
        }
        return "--"
    }

    private var heartRateColor: Color {
        guard let zoneIndex = currentHeartRateZoneIndex else { return .primary }
        return heartRateZoneColors[zoneIndex]
    }

    private var heartRateZoneBar: some View {
        HStack(spacing: 6) {
            ForEach(heartRateZoneColors.indices, id: \.self) { index in
                Capsule()
                    .fill(heartRateZoneColors[index])
                    .frame(width: 28, height: currentHeartRateZoneIndex == index ? 8 : 3)
            }
        }
        .padding(.top, 2)
        .animation(.snappy, value: currentHeartRateZoneIndex)
        .accessibilityHidden(true)
    }

    private var currentHeartRateZoneIndex: Int? {
        guard let heartRate = monitor.heartRate else { return nil }
        switch heartRate {
        case ...130: return 0
        case ...140: return 1
        case ...150: return 2
        case ...160: return 3
        case ...170: return 4
        default: return 5
        }
    }

    private var heartRateZoneColors: [Color] {
        [
            Color(red: 0.16, green: 0.62, blue: 0.28),
            Color(red: 0.46, green: 0.68, blue: 0.16),
            Color(red: 0.84, green: 0.68, blue: 0.08),
            Color(red: 0.92, green: 0.48, blue: 0.08),
            Color(red: 0.90, green: 0.28, blue: 0.10),
            Color(red: 0.82, green: 0.12, blue: 0.14)
        ]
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

private struct PhotoSlotButtonStyle: ButtonStyle {
    var isActive: Bool

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed || isActive

        configuration.label
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.black.opacity(isPressed ? 0.32 : 0))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(
                        isPressed ? Color.primary : Color.primary.opacity(0.18),
                        lineWidth: isPressed ? 4 : 1
                    )
            }
            .scaleEffect(isPressed ? 0.9 : 1)
            .shadow(color: .black.opacity(isPressed ? 0.28 : 0), radius: isPressed ? 10 : 0, y: isPressed ? 4 : 0)
            .animation(.easeOut(duration: 0.12), value: isPressed)
    }
}

#Preview {
    ContentView()
}
