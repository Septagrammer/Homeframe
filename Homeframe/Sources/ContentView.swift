import HomeKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The settings control is anchored to the dashboard viewport rather than the
/// scrolling room content. Keep all visual metrics together so a calibration
/// is one intentional change instead of a collection of unrelated modifiers.
private enum SettingsControlLayout {
    static let glyphSize: CGFloat = 21
    static let diameter: CGFloat = 48
    static let topInset: CGFloat = 16
    static let trailingInset: CGFloat = 16
    static let horizontalNudge: CGFloat = 2
    static let verticalNudge: CGFloat = -45
}

/// Aligns the custom product title with the Catalyst title-bar controls while
/// retaining app-controlled typography.
private enum WindowTitleLayout {
    static let fontSize: CGFloat = 22
    static let verticalNudge: CGFloat = -49
}

/// Scene controls use the same softened rectangular language as cards and
/// sheets. Avoid capsules: their fully rounded silhouette makes a row of
/// scene names look like unrelated tags rather than actionable controls.
private enum SceneButtonLayout {
    static let cornerRadius: CGFloat = 12
    static let symbolName = "wand.and.stars"
}

/// State arriving from a scene refresh must animate only the affected visual
/// values. A global dashboard animation would also animate layout and cause
/// visible jumps while a room has many lamps.
private enum DashboardStateAnimation {
    static let card = Animation.easeInOut(duration: 0.34)
    static let control = Animation.spring(response: 0.34, dampingFraction: 0.86, blendDuration: 0.08)
}

struct ContentView: View {
    @EnvironmentObject private var homeStore: HomeStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("showSourceBadges") private var showSourceBadges = true
    @AppStorage("sceneUseCounts") private var sceneUseCountsData = "{}"
    @AppStorage("hueGroupRoomLinks") private var hueGroupRoomLinksData = "{}"
    @AppStorage("accentColor") private var accentColor = AppAccent.orange.rawValue
    @State private var isShowingSettings = false
    @State private var connectionSetupProvider: IntegrationProvider?
    @State private var isShowingIntegrationSetup = false
    @State private var requestsIntegrationSetupAfterSettingsDismissal = false
    @State private var selectedDevice: DeviceSelection?
    @State private var selectedSceneRoomRoute: RoomRoute?
    @State private var selectedRoomRoute: RoomRoute?
    @State private var sceneUseCounts: [String: Int] = [:]
    /// The dashboard's shortcut order is intentionally a stable snapshot.
    /// Running a scene updates the persisted count immediately, but its button
    /// must not jump beneath the pointer on the currently visible screen.
    @State private var sceneOrderingCounts: [String: Int] = [:]
    @State private var hueGroupRoomLinks: [String: String] = [:]
    private let gridColumns = [GridItem(.adaptive(minimum: 290, maximum: 420), spacing: 16)]
    private let cardHeight: CGFloat = 160
    private let homeAssistantOnlyHomeID = "home-assistant-only"

    /// True only on Mac Catalyst. iPhone and iPad use native navigation and
    /// toolbars instead of the floating Catalyst title/settings geometry.
    private var isCatalyst: Bool {
        #if targetEnvironment(macCatalyst)
        return true
        #else
        return false
        #endif
    }

    private var isCompactSizeClass: Bool {
        horizontalSizeClass == .compact
    }

    private func isCompact(containerWidth: CGFloat) -> Bool {
        AdaptivePresentation.isCompact(
            containerWidth: Double(containerWidth),
            horizontalSizeClassIsCompact: isCompactSizeClass ? true : nil
        )
    }

    private func contentMargin(containerWidth: CGFloat) -> CGFloat {
        CGFloat(AdaptivePresentation.horizontalMargin(
            containerWidth: Double(containerWidth),
            horizontalSizeClassIsCompact: isCompactSizeClass ? true : nil
        ))
    }

    /// Equal-width dashboard columns. Compact uses two dense columns whenever
    /// both 136pt cards plus spacing fit, with a one-column safety fallback for
    /// narrower containers. Regular keeps the existing adaptive minimum and
    /// maximum so Catalyst visuals are unchanged.
    private func dashboardColumns(containerWidth: CGFloat) -> [GridItem] {
        if isCompact(containerWidth: containerWidth) {
            // The dense two-column card treatment is an iOS presentation.
            // A restored narrow Catalyst window keeps its established single
            // flexible column and full desktop card contents.
            let usesCompactCardGrid = AdaptivePresentation.usesCompactTwoColumnCards(
                isCatalyst: isCatalyst,
                isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
            )
            let count = usesCompactCardGrid
                ? AdaptivePresentation.dashboardColumnCount(
                    containerWidth: Double(containerWidth),
                    horizontalSizeClassIsCompact: isCompactSizeClass ? true : nil
                )
                : 1
            return Array(
                repeating: GridItem(
                    .flexible(minimum: usesCompactCardGrid
                        ? CGFloat(AdaptivePresentation.compactCardMinimumWidth)
                        : 0),
                    spacing: CGFloat(AdaptivePresentation.compactCardSpacing)
                ),
                count: count
            )
        }
        return [GridItem(
            .adaptive(
                minimum: CGFloat(AdaptivePresentation.cardMinimumWidth),
                maximum: CGFloat(AdaptivePresentation.cardMaximumWidth)
            ),
            spacing: CGFloat(AdaptivePresentation.cardSpacing)
        )]
    }
    fileprivate struct DisplayDevice: Identifiable {
        let id: String
        var accessories: [AccessorySnapshot]
        let homeAssistantDevice: HomeAssistantDevice?
        let requiresHomeAssistantHealth: Bool

        var name: String {
            homeAssistantDevice?.name ?? accessories[0].name
        }
    }

    /// Only visual inputs belong here. This keeps a colour-only scene change
    /// animatable even when the card stays in the `.active` presentation.
    private struct CardVisualState: Equatable {
        let presentation: DeviceCardPresentation
        let lightingAccent: SceneAccent?
    }

    private struct DisplayRoom: Identifiable {
        let id: String
        let name: String
        let appleRoomIDs: Set<String>
        let homeAssistantAreaIDs: Set<String>
        let homeAssistantAreaNames: Set<String>
    }

    private struct DeviceSelection: Equatable, Identifiable {
        let id: String
        let homeID: String
        let appleAccessoryIDs: Set<String>
        let homeAssistantDeviceID: String?
    }

    private struct SceneShortcut: Identifiable {
        enum Source: Equatable { case appleHome, hue }

        let source: Source
        let appleScene: SceneSnapshot?
        let hueScene: HueBridgeScene?

        var id: String {
            switch source {
            case .appleHome: "apple-\(appleScene!.id)"
            case .hue: "hue-\(hueScene!.id)"
            }
        }

        var name: String { appleScene?.name ?? hueScene!.name }

        var accent: SceneAccent {
            palette.first ?? SceneAccent.fallback(named: name)
        }

        var palette: [SceneAccent] {
            SceneAccent.palette(
                saved: appleScene?.accents ?? hueScene?.accents ?? [],
                fallbackName: name
            )
        }

        static func apple(_ scene: SceneSnapshot) -> Self {
            Self(source: .appleHome, appleScene: scene, hueScene: nil)
        }

        static func hue(_ scene: HueBridgeScene) -> Self {
            Self(source: .hue, appleScene: nil, hueScene: scene)
        }
    }

    private struct RoomSceneContext: Identifiable {
        let displayRoomID: String
        let roomName: String
        let appleRoomIDs: Set<String>
        let appleLightAccessoryIDs: Set<String>
        let homeID: String
        let appleScenes: [SceneSnapshot]
        let hueScenes: [HueBridgeScene]
        let hueSceneNamePrefix: String?
        let canCreate: Bool

        var id: String { "\(homeID)-\(displayRoomID)" }
    }

    /// A stable, value-only route keeps navigation local to the dashboard and
    /// rebuilds the room screen from fresh inventory snapshots.
    private struct RoomRoute: Identifiable, Equatable, Hashable {
        let homeID: String
        let roomID: String

        var id: String { "\(homeID)-\(roomID)" }
    }

    private var dashboardHomes: [HomeSnapshot] {
        var homes = homeStore.homes
        guard !homeStore.homeAssistantDevices.isEmpty,
              homeStore.homeAssistantBackedHomeID == nil else { return homes }
        homes.append(HomeSnapshot(
            id: homeAssistantOnlyHomeID,
            name: "Home Assistant",
            rooms: [],
            accessories: [],
            scenes: []
        ))
        return homes
    }

    /// HA inventory belongs to one dashboard namespace. Injecting it into
    /// every Apple home would duplicate the same device and make a mutation's
    /// target depend on whichever duplicate card was tapped.
    private func includesHomeAssistant(_ home: HomeSnapshot) -> Bool {
        home.id == homeAssistantOnlyHomeID || home.id == homeStore.homeAssistantBackedHomeID
    }

    private var rootPresentation: DashboardRootPresentation {
        DashboardRootPresentation.resolve(
            appleInventoryReady: homeStore.ready,
            appleAuthorizationDetermined: homeStore.appleHomeAuthorizationDetermined,
            appleAuthorized: homeStore.appleHomeAuthorized,
            appleConnectionEnabled: homeStore.appleHomeConnectionEnabled,
            homeAssistantInitialLoadSettled: homeStore.homeAssistantInitialLoadSettled,
            visibleAppleDeviceCount: homeStore.homes
                .flatMap(\.accessories)
                .filter { !isInfrastructureAccessory($0) }
                .count,
            visibleHomeAssistantDeviceCount: homeStore.homeAssistantDevices
                .filter { !isInfrastructureDevice($0) }
                .count
        )
    }

    var body: some View {
        GeometryReader { geometry in
            let containerWidth = geometry.size.width
            Group {
                if isCatalyst {
                    catalystBody(containerWidth: containerWidth)
                } else {
                    iosBody(containerWidth: containerWidth)
                }
            }
        }
        // The calibrated desktop window keeps its historical minimum. iPhone
        // landscape may be shorter than 480 pt, so it must accept the native
        // safe-area height instead of clipping the dashboard.
        .frame(minHeight: isCatalyst ? 480 : 0)
        .onAppear {
            restoreSceneUseCounts()
            restoreHueGroupRoomLinks()
            reconcileHueGroupRoomLinks()
        }
        .onChange(of: selectedRoomRoute) { previousRoute, currentRoute in
            if previousRoute != nil && currentRoute == nil {
                applyDeferredSceneOrdering()
            }
        }
        .onChange(of: selectedSceneRoomRoute?.id) { previousID, currentID in
            if previousID != nil && currentID == nil {
                applyDeferredSceneOrdering()
            }
        }
        .onChange(of: homeStore.homes) { _, _ in
            reconcileSelectedDevice()
            reconcileHueGroupRoomLinks()
            reconcileSelectedSceneRoomRoute()
        }
        .onChange(of: homeStore.homeAssistantDevices) { _, _ in
            reconcileSelectedDevice()
            reconcileHueGroupRoomLinks()
            reconcileSelectedSceneRoomRoute()
        }
        .onChange(of: homeStore.homeAssistantAreas) { _, _ in
            reconcileHueGroupRoomLinks()
            reconcileSelectedSceneRoomRoute()
        }
        .onChange(of: homeStore.hueScenes) { _, _ in reconcileHueGroupRoomLinks() }
        .onChange(of: homeStore.hueBridgeConnectionState) { _, _ in reconcileHueGroupRoomLinks() }
    }

    @ViewBuilder
    private func catalystBody(containerWidth: CGFloat) -> some View {
        ZStack {
            switch rootPresentation {
            case .loading:
                ContentUnavailableView(
                    L10n.homeAccessWaiting,
                    systemImage: "house",
                    description: Text(L10n.homeAccessDescription)
                )
                .transition(.opacity)
            case .permissionDenied:
                ContentUnavailableView(
                    L10n.homeAccessDenied,
                    systemImage: "house.badge.exclamationmark",
                    description: Text(L10n.homeAccessDeniedDescription)
                )
            case .empty:
                ContentUnavailableView(
                    L10n.noDevicesTitle,
                    systemImage: "house",
                    description: Text(L10n.noDevicesDescription)
                )
            case .dashboard:
                if let route = selectedRoomRoute {
                    roomDetailView(route, containerWidth: containerWidth)
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .trailing).combined(with: .opacity)
                        ))
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 28) {
                        ForEach(dashboardHomes) { home in
                            let homeRooms = rooms(in: home)
                            let homeDevices = allDisplayDevices(in: home)
                            ForEach(homeRooms) { room in
                                let roomDevices = devices(in: room, from: homeDevices)
                                if !roomDevices.isEmpty {
                                    roomSection(
                                        room,
                                        devices: roomDevices,
                                        home: home,
                                        columns: dashboardColumns(containerWidth: containerWidth),
                                        isCompact: isCompact(containerWidth: containerWidth)
                                    )
                                }
                            }
                            let unassigned = unassignedDevices(from: homeDevices, rooms: homeRooms)
                            if !unassigned.isEmpty {
                                roomSection(
                                    L10n.unassignedRoom,
                                    devices: unassigned,
                                    homeID: home.id,
                                    columns: dashboardColumns(containerWidth: containerWidth),
                                    isCompact: isCompact(containerWidth: containerWidth)
                                )
                            }
                        }
                        }
                        .padding(.horizontal, contentMargin(containerWidth: containerWidth))
                        .padding(.vertical, 24)
                    }
                    .transition(.asymmetric(
                        insertion: .move(edge: .leading).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
                }
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.9, blendDuration: 0.12), value: selectedRoomRoute)
        // Do not impose a content width here. A Catalyst window can be restored
        // narrower than this constraint, which would place overlays outside the
        // visible window.
        // A viewport overlay keeps this window-level action independent of the
        // room list and preserves its position while the dashboard scrolls.
        .overlay(alignment: .top) {
            Text("Homeframe")
                .font(.system(size: WindowTitleLayout.fontSize, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
                .padding(.top, SettingsControlLayout.topInset)
                .offset(y: WindowTitleLayout.verticalNudge)
        }
        .overlay(alignment: .topTrailing) {
            Button {
                isShowingSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: SettingsControlLayout.glyphSize, weight: .semibold))
                    .frame(width: SettingsControlLayout.diameter, height: SettingsControlLayout.diameter)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.settings)
            .help(L10n.settings)
            .padding(.trailing, SettingsControlLayout.trailingInset)
            .padding(.top, SettingsControlLayout.topInset)
            .offset(x: SettingsControlLayout.horizontalNudge, y: SettingsControlLayout.verticalNudge)
        }
        .overlay {
            if let selection = selectedDevice,
               let device = displayDevice(for: selection) {
                ZStack {
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { selectedDevice = nil }

                    DeviceDetailsSheet(
                        device: device,
                        homeID: selection.homeID == homeAssistantOnlyHomeID ? nil : selection.homeID,
                        capabilities: displayCapabilities(for: device),
                        details: displayDetails(for: device),
                        onClose: { selectedDevice = nil }
                    )
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.28), radius: 24, y: 10)
                    .padding(24)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
                .animation(.easeInOut(duration: 0.18), value: selectedDevice?.id)
            }
        }
        .overlay(alignment: .top) {
            if let error = homeStore.actionError ?? homeStore.homeAssistantRefreshError {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(error)
                        .lineLimit(2)
                    if homeStore.actionError == nil {
                        switch homeStore.homeAssistantRecoveryAction {
                        case .retry:
                            Button(L10n.retry) {
                                homeStore.retryHomeAssistantRefresh()
                            }
                            .buttonStyle(.bordered)
                        case .openSystemSettings:
                            Button(L10n.openSystemSettings) {
                                openSystemSettings()
                            }
                            .buttonStyle(.bordered)
                        case .reconfigure:
                            Button(L10n.reconnect) {
                                connectionSetupProvider = .homeAssistant
                                isShowingIntegrationSetup = true
                            }
                            .buttonStyle(.bordered)
                        }
                    } else {
                        Button {
                            homeStore.clearActionError()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.bold))
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.close)
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().stroke(.red.opacity(0.45), lineWidth: 1))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                .padding(.top, 46)
                .padding(.horizontal, 24)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay {
            if let route = selectedSceneRoomRoute,
               let context = sceneContext(for: route) {
                let sceneCreationInProgress = homeStore.isSceneCreationInProgress(
                    homeID: context.homeID,
                    targetAccessoryIDs: context.appleLightAccessoryIDs
                )
                ZStack {
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if !sceneCreationInProgress { selectedSceneRoomRoute = nil }
                        }

                    SceneLibrarySheet(
                        context: context,
                        onRun: runScene,
                        onClose: {
                            if !sceneCreationInProgress { selectedSceneRoomRoute = nil }
                        }
                    )
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .shadow(color: .black.opacity(0.28), radius: 28, y: 12)
                    .padding(24)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
                .animation(.easeInOut(duration: 0.18), value: selectedSceneRoomRoute?.id)
            }
        }
        .overlay {
            if isShowingSettings {
                ZStack {
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { isShowingSettings = false }

                    SettingsView(
                        homeStore: homeStore,
                        onOpenConnectionSetup: { provider in
                            isShowingSettings = false
                            connectionSetupProvider = provider
                            isShowingIntegrationSetup = true
                        },
                        onClose: { isShowingSettings = false }
                    )
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: .black.opacity(0.28), radius: 24, y: 10)
                        .padding(24)
                        .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
                .animation(.easeInOut(duration: 0.18), value: isShowingSettings)
            }
        }
        .overlay {
            if isShowingIntegrationSetup {
                IntegrationSetupView(
                    homeStore: homeStore,
                    mode: .reconfigure,
                    initialProvider: connectionSetupProvider,
                    onFinish: {
                        isShowingIntegrationSetup = false
                        connectionSetupProvider = nil
                    }
                )
                .background(Color.black.opacity(0.42).ignoresSafeArea())
                .transition(.opacity)
                .zIndex(20)
            }
        }

    }

    @ViewBuilder
    private func iosBody(containerWidth: CGFloat) -> some View {
        NavigationStack {
            iosDashboard(containerWidth: containerWidth)
                .navigationTitle("Homeframe")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            isShowingSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(L10n.settings)
                    }
                }
                .navigationDestination(item: $selectedRoomRoute) { route in
                    iosRoomDetail(route, containerWidth: containerWidth)
                }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            iosErrorBanner(containerWidth: containerWidth)
        }
        .sheet(item: Binding(get: { isCatalyst ? nil : selectedDevice }, set: { selectedDevice = $0 })) { selection in
            if let device = displayDevice(for: selection) {
                DeviceDetailsSheet(
                    device: device,
                    homeID: selection.homeID == homeAssistantOnlyHomeID ? nil : selection.homeID,
                    capabilities: displayCapabilities(for: device),
                    details: displayDetails(for: device),
                    onClose: { selectedDevice = nil }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .sheet(item: Binding(get: { isCatalyst ? nil : selectedSceneRoomRoute }, set: { selectedSceneRoomRoute = $0 })) { route in
            if let context = sceneContext(for: route) {
                SceneLibrarySheet(
                    context: context,
                    onRun: runScene,
                    onClose: { selectedSceneRoomRoute = nil }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .sheet(
            isPresented: Binding(get: { !isCatalyst && isShowingSettings }, set: { isShowingSettings = $0 }),
            onDismiss: {
                // A second sheet may only be requested after Settings has
                // actually finished dismissing. This prevents a dropped or
                // overlapping presentation during integration reconfiguration.
                guard requestsIntegrationSetupAfterSettingsDismissal else { return }
                requestsIntegrationSetupAfterSettingsDismissal = false
                isShowingIntegrationSetup = true
            }
        ) {
            SettingsView(
                homeStore: homeStore,
                onOpenConnectionSetup: { provider in
                    connectionSetupProvider = provider
                    requestsIntegrationSetupAfterSettingsDismissal = true
                    isShowingSettings = false
                },
                onClose: { isShowingSettings = false }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(
            isPresented: Binding(get: { !isCatalyst && isShowingIntegrationSetup }, set: { isShowingIntegrationSetup = $0 }),
            onDismiss: { connectionSetupProvider = nil }
        ) {
            IntegrationSetupView(
                homeStore: homeStore,
                mode: .reconfigure,
                initialProvider: connectionSetupProvider,
                onFinish: {
                    isShowingIntegrationSetup = false
                    connectionSetupProvider = nil
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private func iosDashboard(containerWidth: CGFloat) -> some View {
        switch rootPresentation {
        case .loading:
            ContentUnavailableView(
                L10n.homeAccessWaiting,
                systemImage: "house",
                description: Text(L10n.homeAccessDescription)
            )
        case .permissionDenied:
            ContentUnavailableView(
                L10n.homeAccessDenied,
                systemImage: "house.badge.exclamationmark",
                description: Text(L10n.homeAccessDeniedDescription)
            )
        case .empty:
            ContentUnavailableView(
                L10n.noDevicesTitle,
                systemImage: "house",
                description: Text(L10n.noDevicesDescription)
            )
        case .dashboard:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    ForEach(dashboardHomes) { home in
                        let homeRooms = rooms(in: home)
                        let homeDevices = allDisplayDevices(in: home)
                        ForEach(homeRooms) { room in
                            let roomDevices = devices(in: room, from: homeDevices)
                            if !roomDevices.isEmpty {
                                roomSection(
                                    room,
                                    devices: roomDevices,
                                    home: home,
                                    columns: dashboardColumns(containerWidth: containerWidth),
                                    isCompact: isCompact(containerWidth: containerWidth)
                                )
                            }
                        }
                        let unassigned = unassignedDevices(from: homeDevices, rooms: homeRooms)
                        if !unassigned.isEmpty {
                            roomSection(
                                L10n.unassignedRoom,
                                devices: unassigned,
                                homeID: home.id,
                                columns: dashboardColumns(containerWidth: containerWidth),
                                isCompact: isCompact(containerWidth: containerWidth)
                            )
                        }
                    }
                }
                .padding(.horizontal, contentMargin(containerWidth: containerWidth))
                .padding(.vertical, 20)
            }
        }
    }

    @ViewBuilder
    private func iosRoomDetail(_ route: RoomRoute, containerWidth: CGFloat) -> some View {
        // System back chevron owns navigation here; the custom header back
        // button stays hidden so there is exactly one dismissal path.
        roomDetailView(route, containerWidth: containerWidth)
            .navigationTitle(dashboardHomes.first(where: { $0.id == route.homeID })
                .flatMap { home in rooms(in: home).first(where: { $0.id == route.roomID }) }?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func iosErrorBanner(containerWidth: CGFloat) -> some View {
        if let error = homeStore.actionError ?? homeStore.homeAssistantRefreshError {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(error)
                    .lineLimit(2)
                if homeStore.actionError == nil {
                    switch homeStore.homeAssistantRecoveryAction {
                    case .retry:
                        Button(L10n.retry) {
                            homeStore.retryHomeAssistantRefresh()
                        }
                        .buttonStyle(.bordered)
                    case .openSystemSettings:
                        Button(L10n.openSystemSettings) {
                            openSystemSettings()
                        }
                        .buttonStyle(.bordered)
                    case .reconfigure:
                        Button(L10n.reconnect) {
                            connectionSetupProvider = .homeAssistant
                            isShowingIntegrationSetup = true
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    Button {
                        homeStore.clearActionError()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.close)
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(.red.opacity(0.45), lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .padding(.top, 8)
            .padding(.horizontal, contentMargin(containerWidth: containerWidth))
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    @ViewBuilder
    private func roomDetailView(_ route: RoomRoute, containerWidth: CGFloat? = nil) -> some View {
        if let home = dashboardHomes.first(where: { $0.id == route.homeID }),
           let room = rooms(in: home).first(where: { $0.id == route.roomID }) {
            let roomDevices = devices(in: room, from: allDisplayDevices(in: home))
            let width = containerWidth ?? 800
            let compact = isCompact(containerWidth: width)
            ScrollView {
                roomSection(
                    room,
                    devices: roomDevices,
                    home: home,
                    isDetail: true,
                    columns: containerWidth.map(dashboardColumns(containerWidth:)),
                    isCompact: compact,
                    hidesCustomBackButton: !isCatalyst,
                    hidesRoomName: !isCatalyst
                )
                .padding(.horizontal, containerWidth.map(contentMargin(containerWidth:)) ?? 24)
                .padding(.vertical, 24)
            }
        } else {
            VStack(alignment: .leading, spacing: 20) {
                Button {
                    selectedRoomRoute = nil
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.back)

                ContentUnavailableView(
                    L10n.roomUnavailable,
                    systemImage: "door.left.hand.closed",
                    description: Text(L10n.roomUnavailableDescription)
                )
            }
            .padding(containerWidth.map(contentMargin(containerWidth:)) ?? 24)
        }
    }

    private func rooms(in home: HomeSnapshot) -> [DisplayRoom] {
        let includesHomeAssistant = includesHomeAssistant(home)
        let appleRooms = home.rooms.map { RoomReconciler.AppleRoom(id: $0.id, name: $0.name) }
        let appleDevices = home.accessories.compactMap { accessory -> RoomReconciler.Device? in
            guard let roomID = accessory.roomID else { return nil }
            return .init(
                id: accessory.id,
                roomID: roomID,
                name: accessory.name,
                manufacturer: accessory.manufacturer,
                model: accessory.model
            )
        }
        let homeAssistantDevices = (includesHomeAssistant ? self.homeStore.homeAssistantDevices : []).compactMap { device -> RoomReconciler.Device? in
            guard let areaID = device.areaID else { return nil }
            return .init(
                id: device.id,
                roomID: areaID,
                name: device.name,
                manufacturer: device.manufacturer,
                model: device.model
            )
        }
        var areasByID = Dictionary(uniqueKeysWithValues: (includesHomeAssistant ? homeStore.homeAssistantAreas : []).map {
            ($0.id, RoomReconciler.HomeAssistantArea(id: $0.id, name: $0.name))
        })
        for device in includesHomeAssistant ? homeStore.homeAssistantDevices : [] {
            guard let areaID = device.areaID, let areaName = device.area else { continue }
            areasByID[areaID] = RoomReconciler.HomeAssistantArea(id: areaID, name: areaName)
        }
        return RoomReconciler.reconcile(
            appleRooms: appleRooms,
            homeAssistantAreas: Array(areasByID.values),
            appleDevices: appleDevices,
            homeAssistantDevices: homeAssistantDevices
        ).map {
            DisplayRoom(
                id: $0.id,
                name: $0.name,
                appleRoomIDs: $0.appleRoomIDs,
                homeAssistantAreaIDs: $0.homeAssistantAreaIDs,
                homeAssistantAreaNames: $0.homeAssistantAreaNames
            )
        }
    }

    private func devices(in room: DisplayRoom, from devices: [DisplayDevice]) -> [DisplayDevice] {
        sortedDevices(devices.filter { belongs($0, to: room) })
    }

    private func unassignedDevices(from devices: [DisplayDevice], rooms: [DisplayRoom]) -> [DisplayDevice] {
        sortedDevices(devices.filter { device in
            !rooms.contains { belongs(device, to: $0) }
        })
    }

    private func allDisplayDevices(in home: HomeSnapshot) -> [DisplayDevice] {
        let appleDevices = appleDisplayDevices(in: home)
        var devices = appleDevices
        if includesHomeAssistant(home) {
            let matchedHomeAssistantIDs = Set(appleDevices.compactMap { $0.homeAssistantDevice?.id })
            devices += unmatchedHomeAssistantDevices(matchedIDs: matchedHomeAssistantIDs).map {
                DisplayDevice(
                    id: "home-assistant:\($0.id)",
                    accessories: [],
                    homeAssistantDevice: $0,
                    requiresHomeAssistantHealth: true
                )
            }
        }
        return sortedDevices(devices)
    }

    private func displayDevice(for selection: DeviceSelection) -> DisplayDevice? {
        guard let home = dashboardHomes.first(where: { $0.id == selection.homeID }) else { return nil }
        let candidates = allDisplayDevices(in: home).filter { device in
            PhysicalDeviceSelectionResolver.matches(
                selectedAppleIDs: selection.appleAccessoryIDs,
                selectedHomeAssistantID: selection.homeAssistantDeviceID,
                currentAppleIDs: Set(device.accessories.map(\.id)),
                currentHomeAssistantID: device.homeAssistantDevice?.id
            )
        }
        if let exact = candidates.first(where: { $0.id == selection.id }) { return exact }
        return candidates.count == 1 ? candidates[0] : nil
    }

    private func reconcileSelectedDevice() {
        guard let selection = selectedDevice else { return }
        if displayDevice(for: selection) == nil { selectedDevice = nil }
    }

    private func reconcileSelectedSceneRoomRoute() {
        guard let route = selectedSceneRoomRoute else { return }
        if sceneContext(for: route) == nil { selectedSceneRoomRoute = nil }
    }

    private func appleDisplayDevices(in home: HomeSnapshot) -> [DisplayDevice] {
        let visibleAccessories = home.accessories.filter { !isInfrastructureAccessory($0) }
        let groups = homeStore.dashboardPhysicalGroups(in: home)
        var accessoriesByID: [String: AccessorySnapshot] = [:]
        var conflictingAccessoryIDs = Set<String>()
        for accessory in visibleAccessories {
            guard !conflictingAccessoryIDs.contains(accessory.id) else { continue }
            guard accessoriesByID[accessory.id] == nil else {
                accessoriesByID.removeValue(forKey: accessory.id)
                conflictingAccessoryIDs.insert(accessory.id)
                continue
            }
            accessoriesByID[accessory.id] = accessory
        }
        return sortedDevices(groups.compactMap { group in
            let accessories = group.appleAccessoryIDs.compactMap { accessoriesByID[$0] }
            guard !accessories.isEmpty else { return nil }
            let homeAssistantDevice = group.liveHomeAssistantDeviceID.flatMap { id in
                homeStore.homeAssistantDevices.first(where: { $0.id == id })
            }
            return DisplayDevice(
                id: group.id,
                accessories: accessories,
                homeAssistantDevice: homeAssistantDevice,
                requiresHomeAssistantHealth: group.requiresHomeAssistantHealth
            )
        })
    }

    private func belongs(_ device: DisplayDevice, to room: DisplayRoom) -> Bool {
        switch placement(for: device) {
        case .appleHome(let roomID): return room.appleRoomIDs.contains(roomID)
        case .homeAssistant(let areaID): return room.homeAssistantAreaIDs.contains(areaID)
        case nil: return false
        }
    }

    private func placement(for device: DisplayDevice) -> PhysicalDevicePlacementResolver.Placement? {
        PhysicalDevicePlacementResolver.resolve(
            accessories: device.accessories.map { accessory in
                PhysicalDevicePlacementResolver.Candidate(
                    accessoryID: accessory.id,
                    appleRoomID: accessory.roomID,
                    isHomeAssistantProxy: accessory.isHomeAssistantProxy,
                    controlWeight: (accessory.hasPowerControl ? 1 : 0)
                        + (accessory.hasCoverControl ? 2 : 0)
                        + (accessory.hasBrightnessControl ? 1 : 0)
                )
            },
            linkedHomeAssistantAreaID: device.homeAssistantDevice?.areaID
        )
    }

    private func unmatchedHomeAssistantDevices(matchedIDs: Set<String>) -> [HomeAssistantDevice] {
        return homeStore.homeAssistantDevices.filter {
            !matchedIDs.contains($0.id)
                && !homeStore.homeAssistantPresentationShadowDeviceIDs.contains($0.id)
                && !isInfrastructureDevice($0)
        }
    }

    private func normalized(_ value: String) -> String {
        value.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func roomSection(
        _ title: String,
        devices: [DisplayDevice],
        homeID: String,
        columns: [GridItem]? = nil,
        isCompact: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title3.weight(.semibold))
                .frame(minHeight: isCompact ? 44 : 0, alignment: .leading)
            LazyVGrid(columns: columns ?? gridColumns, alignment: .leading, spacing: 16) {
                ForEach(devices) { device in
                    deviceRow(
                        device,
                        homeID: homeID,
                        isCompactCard: isCompact && AdaptivePresentation.usesCompactTwoColumnCards(
                            isCatalyst: isCatalyst,
                            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
                        )
                    )
                }
            }
        }
    }

    private func roomSection(
        _ room: DisplayRoom,
        devices: [DisplayDevice],
        home: HomeSnapshot,
        isDetail: Bool = false,
        columns: [GridItem]? = nil,
        isCompact: Bool = false,
        hidesCustomBackButton: Bool = false,
        hidesRoomName: Bool = false
    ) -> some View {
        let roomLights = roomLightAccessories(from: devices)
        let homeAssistantLights = roomHomeAssistantLights(from: devices)
        let homeAssistantLightingCount = devices.compactMap(\.homeAssistantDevice)
            .flatMap(\.controls)
            .filter { $0.domain == "light" }
            .count
        let context = makeSceneContext(room: room, devices: devices, home: home)
        let appleScenes = context.appleScenes
        let hueScenes = context.hueScenes
        let showsScenes = RoomScenePresentation.shouldShowScenes(
            appleLightingCount: roomLights.count,
            homeAssistantLightingCount: homeAssistantLightingCount
        )
        let usesExpandedHeader = RoomHeaderPresentation.requiresExpandedHeader(
            isDetail: isDetail,
            showsScenes: showsScenes,
            hasLightingControls: !roomLights.isEmpty || !homeAssistantLights.isEmpty
        )
        let shortcuts = frequentScenes(from: appleScenes.map(SceneShortcut.apple) + hueScenes.map(SceneShortcut.hue))
        return VStack(alignment: .leading, spacing: 12) {
            if usesExpandedHeader {
                RoomHeader(
                    roomName: room.name,
                    displayRoomID: room.id,
                    homeID: home.id,
                    shortcuts: shortcuts,
                    hueSceneNamePrefix: sharedHueSceneNamePrefix(in: hueScenes),
                    showsScenes: showsScenes,
                    isDetail: isDetail,
                    lights: roomLights,
                    homeAssistantLights: homeAssistantLights,
                    onOpenRoom: {
                        selectedRoomRoute = RoomRoute(homeID: home.id, roomID: room.id)
                    },
                    onBack: { selectedRoomRoute = nil },
                    onOpenScenes: {
                        selectedSceneRoomRoute = RoomRoute(homeID: home.id, roomID: room.id)
                    },
                    onRun: runScene,
                    isCompact: isCompact,
                    hidesCustomBackButton: hidesCustomBackButton,
                    hidesRoomName: hidesRoomName
                )
            } else {
                Button {
                    selectedRoomRoute = RoomRoute(homeID: home.id, roomID: room.id)
                } label: {
                    Text(room.name)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                        .frame(minHeight: isCompact ? 44 : 0, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(room.name)
            }
            if isDetail && showsScenes {
                RoomScenesSection(context: context, onRun: runScene, isCompact: isCompact)
            }
            LazyVGrid(columns: columns ?? gridColumns, alignment: .leading, spacing: 16) {
                ForEach(devices) { device in
                    deviceRow(
                        device,
                        homeID: home.id,
                        isCompactCard: isCompact && AdaptivePresentation.usesCompactTwoColumnCards(
                            isCatalyst: isCatalyst,
                            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
                        )
                    )
                }
            }
        }
    }

    private func sceneContext(for route: RoomRoute) -> RoomSceneContext? {
        guard let home = dashboardHomes.first(where: { $0.id == route.homeID }),
              let room = rooms(in: home).first(where: { $0.id == route.roomID }) else { return nil }
        return makeSceneContext(
            room: room,
            devices: devices(in: room, from: allDisplayDevices(in: home)),
            home: home
        )
    }

    private func makeSceneContext(
        room: DisplayRoom,
        devices: [DisplayDevice],
        home: HomeSnapshot
    ) -> RoomSceneContext {
        let roomLights = roomLightAccessories(from: devices)
        let appleScenes = home.scenes.filter { scene in
            !room.appleRoomIDs.isDisjoint(with: Set(scene.roomIDs))
        }
        let linkedHueNames = linkedHueRoomNames(for: room)
        let hueScenes = (includesHomeAssistant(home) ? homeStore.hueScenes : []).filter { scene in
            if let groupID = scene.groupID,
               let linkedRoomID = hueGroupRoomLinks[groupID] {
                return linkedRoomID == room.id
            }
            if scene.groupID != nil { return false }
            return HueSceneRoomMatcher.matches(
                hueRoomName: scene.roomName,
                displayRoomName: room.name,
                homeAssistantAreaNames: room.homeAssistantAreaNames,
                linkedHueRoomNames: linkedHueNames
            )
        }
        return RoomSceneContext(
            displayRoomID: room.id,
            roomName: room.name,
            appleRoomIDs: room.appleRoomIDs,
            appleLightAccessoryIDs: Set(roomLights.map(\.id)),
            homeID: home.id,
            appleScenes: appleScenes,
            hueScenes: hueScenes,
            hueSceneNamePrefix: sharedHueSceneNamePrefix(in: hueScenes),
            canCreate: !room.appleRoomIDs.isEmpty && !roomLights.isEmpty
        )
    }

    private func roomLightAccessories(from devices: [DisplayDevice]) -> [AccessorySnapshot] {
        let targetIDs = SceneLightTargetAuthority.accessoryIDs(in: devices.map { device in
            SceneLightDeviceCandidates(
                hasHomeAssistantDevice: device.homeAssistantDevice != nil,
                accessories: device.accessories.map { accessory in
                    SceneLightCandidate(
                        id: accessory.id,
                        isHomeAssistantProxy: accessory.isHomeAssistantProxy,
                        isReachable: accessory.reachable,
                        isLighting: isLightingAccessory(accessory)
                    )
                }
            )
        })
        return devices.flatMap(\.accessories).filter { targetIDs.contains($0.id) }
    }

    private func roomHomeAssistantLights(from devices: [DisplayDevice]) -> [HomeAssistantControl] {
        guard homeStore.homeAssistantControlSnapshotFresh else { return [] }
        return devices.flatMap { device -> [HomeAssistantControl] in
            guard device.homeAssistantDevice?.available == true else { return [] }
            let hasIndependentAppleLight = device.accessories.contains {
                !$0.isHomeAssistantProxy && $0.reachable && isLightingAccessory($0)
            }
            guard !hasIndependentAppleLight else { return [] }
            return device.homeAssistantDevice?.controls.filter { $0.domain == "light" && $0.available } ?? []
        }
    }

    private func isLightingAccessory(_ accessory: AccessorySnapshot) -> Bool {
        guard accessory.hasPowerControl else { return false }
        return accessory.services.contains(HMServiceTypeLightbulb)
            || accessory.hasBrightnessControl
            || isLikelyLightingName(accessory.name)
    }

    private func isLikelyLightingName(_ name: String) -> Bool {
        let normalizedName = normalized(name)
        let lightingTerms = [
            "light", "hue", "lamp", "luster", "candle", "downlight", "spot", "strip",
            "ламп", "люстр", "свет", "гирлянд",
        ]
        return lightingTerms.contains { normalizedName.contains($0) }
    }

    private func frequentScenes(from scenes: [SceneShortcut]) -> [SceneShortcut] {
        return scenes.sorted {
            let leftCount = sceneOrderingCounts[$0.id] ?? 0
            let rightCount = sceneOrderingCounts[$1.id] ?? 0
            if leftCount != rightCount { return leftCount > rightCount }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func sharedHueSceneNamePrefix(in scenes: [HueBridgeScene]) -> String? {
        guard scenes.count >= 2 else { return nil }
        let names = scenes.map { $0.name.split(separator: " ").map(String.init) }
        guard var common = names.first, !common.isEmpty else { return nil }
        for name in names.dropFirst() {
            common = Array(zip(common, name).prefix { $0.0.caseInsensitiveCompare($0.1) == .orderedSame }.map(\.0))
            guard !common.isEmpty else { return nil }
        }
        return common.joined(separator: " ")
    }

    private func linkedHueRoomNames(for room: DisplayRoom) -> Set<String> {
        Set(homeStore.homeAssistantDevices.compactMap { device -> String? in
            guard DeviceCardPresentation.isHueRoomAggregate(
                manufacturer: device.manufacturer,
                model: device.model
            ), device.areaID.map(room.homeAssistantAreaIDs.contains) == true else { return nil }
            return device.name
        })
    }

    private func restoreHueGroupRoomLinks() {
        hueGroupRoomLinks = (try? JSONDecoder().decode(
            [String: String].self,
            from: Data(hueGroupRoomLinksData.utf8)
        )) ?? [:]
    }

    private func reconcileHueGroupRoomLinks() {
        // Startup snapshots arrive independently. Do not interpret a temporary
        // lack of Hue scenes or rooms as authoritative deletion and erase the
        // stable group-to-room links before both sources have finished loading.
        guard homeStore.hueBridgeConnectionState == .ready,
              rootPresentation != .loading else { return }
        let candidateRooms = dashboardHomes.filter(includesHomeAssistant).flatMap { home in
            rooms(in: home).map { room in
                HueGroupRoomLinkReconciler.CandidateRoom(
                    id: room.id,
                    displayName: room.name,
                    homeAssistantAreaNames: room.homeAssistantAreaNames,
                    linkedHueRoomNames: linkedHueRoomNames(for: room)
                )
            }
        }
        let groups = homeStore.hueScenes.compactMap { scene -> HueGroupRoomLinkReconciler.SceneGroup? in
            guard let groupID = scene.groupID else { return nil }
            return .init(id: groupID, roomName: scene.roomName)
        }
        let reconciled = HueGroupRoomLinkReconciler.reconcile(
            existing: hueGroupRoomLinks,
            sceneGroups: groups,
            candidateRooms: candidateRooms,
            preserveMissingAppleRooms: !homeStore.appleHomeAuthorized,
            preserveMissingHomeAssistantAreas: !homeStore.homeAssistantInventoryReady
        )
        guard reconciled != hueGroupRoomLinks else { return }
        hueGroupRoomLinks = reconciled
        if let data = try? JSONEncoder().encode(reconciled),
           let encoded = String(data: data, encoding: .utf8) {
            hueGroupRoomLinksData = encoded
        }
    }

    private func runScene(_ scene: SceneShortcut, homeID: String) {
        let recordSuccess: (Bool) -> Void = { succeeded in
            guard succeeded else { return }
            sceneUseCounts[scene.id, default: 0] += 1
            if let data = try? JSONEncoder().encode(sceneUseCounts),
               let encoded = String(data: data, encoding: .utf8) {
                sceneUseCountsData = encoded
            }
        }
        switch scene.source {
        case .appleHome:
            homeStore.runScene(sceneID: scene.appleScene!.id, inHomeID: homeID, completion: recordSuccess)
        case .hue:
            homeStore.runHueScene(scene.hueScene!, completion: recordSuccess)
        }
    }

    private func restoreSceneUseCounts() {
        let savedCounts = (try? JSONDecoder().decode([String: Int].self, from: Data(sceneUseCountsData.utf8))) ?? [:]
        sceneUseCounts = savedCounts
        sceneOrderingCounts = savedCounts
    }

    private func applyDeferredSceneOrdering() {
        guard sceneOrderingCounts != sceneUseCounts else { return }
        sceneOrderingCounts = sceneUseCounts
    }

    private func deviceRow(
        _ device: DisplayDevice,
        homeID: String,
        isCompactCard: Bool = false
    ) -> some View {
        Group {
            if isCompactCard {
                compactDeviceCardContents(device, homeID: homeID)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: CGFloat(AdaptivePresentation.compactCardHeight),
                        maxHeight: CGFloat(AdaptivePresentation.compactCardHeight),
                        alignment: .topLeading
                    )
            } else {
                regularDeviceCardContents(device, homeID: homeID)
                    .padding(16)
                    .frame(
                        maxWidth: .infinity,
                        minHeight: cardHeight,
                        maxHeight: cardHeight,
                        alignment: .topLeading
                    )
            }
        }
        .background(cardBackground(for: device), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            if !isCompactCard && isOffline(device) {
                Text(L10n.offline)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.red.opacity(0.62))
                    .padding(.trailing, 16)
                    .padding(.bottom, 14)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .gesture(
            TapGesture().onEnded {
                selectedDevice = DeviceSelection(
                    id: device.id,
                    homeID: homeID,
                    appleAccessoryIDs: Set(device.accessories.map(\.id)),
                    homeAssistantDeviceID: device.homeAssistantDevice?.id
                )
            },
            including: .gesture
        )
        .accessibilityAddTraits(.isButton)
        .animation(DashboardStateAnimation.card, value: cardVisualState(for: device))
    }

    private func regularDeviceCardContents(_ device: DisplayDevice, homeID: String) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: iconName(for: device))
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .frame(width: 30, height: 32)
                    Text(device.name)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .allowsTightening(true)
                    Spacer(minLength: 0)
                }
                if showSourceBadges {
                    sourceBadges(for: device)
                }
                if let brightness = displayedLightingBrightness(for: device) {
                    Label("\(brightness)%", systemImage: "sun.max.fill")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(L10n.brightness): \(brightness)%")
                }
                let readings = compactReadings(for: device)
                if !readings.isEmpty {
                    Text(readings.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
                if let projection = appleAccessoryControlProjection(
                    in: device,
                    homeAssistantPresentationIsFresh: homeStore.homeAssistantPresentationSnapshotFresh,
                    homeAssistantMutationsAreFresh: homeStore.homeAssistantControlSnapshotFresh,
                    homeAssistantDomains: ["cover"],
                    supports: { $0.hasCoverControl }
                ) {
                    CoverControl(
                        accessory: projection.accessory,
                        homeID: homeID,
                        mutationAllowed: projection.mutationAllowed,
                        isCompact: false,
                        statusText: nil
                    )
                    .id("apple-cover:\(projection.accessory.id)")
                }
            }
            Spacer(minLength: 0)
            powerControl(for: device, homeID: homeID, isCompact: false)
        }
    }

    private func compactDeviceCardContents(_ device: DisplayDevice, homeID: String) -> some View {
        let brightness = displayedLightingBrightness(for: device)
        let readings = compactReadings(for: device)
        let hasPowerControl = hasPowerControlPresentationCandidate(device)
        let footerDetails: [String] = {
            if isOffline(device) { return [L10n.offline] }
            var details = readings
            if let brightness { details.insert("\(brightness)%", at: 0) }
            return details
        }()

        return Group {
            if let projection = appleAccessoryControlProjection(
                in: device,
                homeAssistantPresentationIsFresh: homeStore.homeAssistantPresentationSnapshotFresh,
                homeAssistantMutationsAreFresh: homeStore.homeAssistantControlSnapshotFresh,
                homeAssistantDomains: ["cover"],
                supports: { $0.hasCoverControl }
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    compactDeviceTitle(device, reservesTrailingControl: false)
                    if showSourceBadges {
                        compactSourceBadges(for: device)
                    }
                    Spacer(minLength: 0)
                    CoverControl(
                        accessory: projection.accessory,
                        homeID: homeID,
                        mutationAllowed: projection.mutationAllowed,
                        isCompact: true,
                        statusText: isOffline(device) ? L10n.offline : nil
                    )
                    .id("apple-cover:\(projection.accessory.id)")
                }
            } else {
                ZStack(alignment: .topTrailing) {
                    VStack(alignment: .leading, spacing: 4) {
                        compactDeviceTitle(device, reservesTrailingControl: hasPowerControl)
                        Spacer(minLength: 0)
                        HStack(alignment: .center, spacing: 4) {
                            if showSourceBadges {
                                compactSourceBadges(for: device)
                            }
                            Spacer(minLength: 0)
                            if !footerDetails.isEmpty {
                                Text(footerDetails.joined(separator: " · "))
                                    .font(.caption2.monospacedDigit().weight(.medium))
                                    .foregroundStyle(isOffline(device) ? Color.red.opacity(0.62) : .secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.68)
                                    .allowsTightening(true)
                                    .accessibilityLabel(footerDetails.joined(separator: ", "))
                            }
                        }
                    }
                    if hasPowerControl {
                        powerControl(for: device, homeID: homeID, isCompact: true)
                    }
                }
            }
        }
    }

    private func compactDeviceTitle(
        _ device: DisplayDevice,
        reservesTrailingControl: Bool
    ) -> some View {
        HStack(alignment: .center, spacing: 7) {
            Image(systemName: iconName(for: device))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 24, height: 26)
            Text(device.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .allowsTightening(true)
            Spacer(minLength: 0)
        }
        .padding(.trailing, reservesTrailingControl ? 46 : 0)
    }

    private func hasPowerControlPresentationCandidate(_ device: DisplayDevice) -> Bool {
        if device.accessories.contains(where: \.hasPowerControl) { return true }
        return device.homeAssistantDevice?.controls.contains {
            ["fan", "humidifier", "light", "switch"].contains($0.domain)
        } == true
    }

    @ViewBuilder
    private func powerControl(
        for device: DisplayDevice,
        homeID: String,
        isCompact: Bool
    ) -> some View {
        let direct = device.accessories.filter { $0.hasPowerControl && !$0.isHomeAssistantProxy }
        let proxies = device.accessories.filter { $0.hasPowerControl && $0.isHomeAssistantProxy }
        let supportedHomeAssistantControls = device.homeAssistantDevice?.controls.filter {
            ["fan", "humidifier", "light", "switch"].contains($0.domain)
        } ?? []
        let homeAssistantControl = UnambiguousControlResolver.resolve(supportedHomeAssistantControls)
        let authority = DeviceControlAuthority.resolve(
            independentAppleAccessoryIDs: direct.map(\.id),
            reachableIndependentAppleAccessoryIDs: Set(direct.filter(\.reachable).map(\.id)),
            homeAssistantEntityID: homeAssistantControl?.entityID,
            homeAssistantAvailable: homeStore.homeAssistantControlSnapshotFresh
                && device.homeAssistantDevice?.available == true
                && homeAssistantControl?.available == true,
            homeAssistantHealthRequired: device.requiresHomeAssistantHealth,
            fallbackProxyAccessoryIDs: device.homeAssistantDevice == nil ? proxies.map(\.id) : [],
            reachableProxyAccessoryIDs: device.homeAssistantDevice == nil
                ? Set(proxies.filter(\.reachable).map(\.id))
                : []
        )
        switch authority {
        case .appleAccessory(let id):
            if let accessory = device.accessories.first(where: { $0.id == id }) {
                PowerControl(accessory: accessory, homeID: homeID, isCompact: isCompact)
                    .id("apple-power:\(id)")
            }
        case .homeAssistant(_, let available):
            if let homeAssistantControl {
                HomeAssistantPowerControl(
                    control: homeAssistantControl,
                    name: device.name,
                    available: available,
                    isCompact: isCompact
                )
                    .id("ha-power:\(homeAssistantControl.entityID)")
            }
        case .unavailable:
            EmptyView()
        }
    }

    private struct RoomHeader: View {
        let roomName: String
        let displayRoomID: String
        let homeID: String
        let shortcuts: [SceneShortcut]
        let hueSceneNamePrefix: String?
        let showsScenes: Bool
        let isDetail: Bool
        let lights: [AccessorySnapshot]
        let homeAssistantLights: [HomeAssistantControl]
        let onOpenRoom: () -> Void
        let onBack: () -> Void
        let onOpenScenes: () -> Void
        let onRun: (SceneShortcut, String) -> Void
        var isCompact: Bool = false
        var hidesCustomBackButton: Bool = false
        var hidesRoomName: Bool = false

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                if isCompact {
                    if !hidesRoomName {
                        compactTitleRow
                    }
                    if showsScenes && !isDetail {
                        compactScenesRow
                    }
                } else if !hidesRoomName || (showsScenes && !isDetail) {
                    HStack(spacing: 12) {
                        if !hidesRoomName {
                            titleContent
                        }
                        if showsScenes && !isDetail {
                            Divider().frame(height: 24)
                            scenesButton
                            if !shortcuts.isEmpty {
                                Divider().frame(height: 24)
                                ViewThatFits(in: .horizontal) {
                                    SceneShortcutButtons(scenes: Array(shortcuts.prefix(3)), roomName: roomName, hueSceneNamePrefix: hueSceneNamePrefix, homeID: homeID, onRun: onRun)
                                    SceneShortcutButtons(scenes: Array(shortcuts.prefix(2)), roomName: roomName, hueSceneNamePrefix: hueSceneNamePrefix, homeID: homeID, onRun: onRun)
                                    SceneShortcutButtons(scenes: Array(shortcuts.prefix(1)), roomName: roomName, hueSceneNamePrefix: hueSceneNamePrefix, homeID: homeID, onRun: onRun)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }

                if !lights.isEmpty || !homeAssistantLights.isEmpty {
                    RoomLightControls(
                        lights: lights,
                        homeAssistantLights: homeAssistantLights,
                        homeID: homeID,
                        displayRoomID: displayRoomID,
                        roomName: roomName,
                        isCompact: isCompact
                    )
                }
            }
        }

        @ViewBuilder
        private var titleContent: some View {
            if isDetail {
                if !hidesCustomBackButton {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.title3.weight(.semibold))
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.back)
                    .help(L10n.back)

                    Text(roomName)
                        .font(.title2.weight(.semibold))
                        .lineLimit(1)
                } else {
                    Text(roomName)
                        .font(.title2.weight(.semibold))
                        .lineLimit(1)
                }
            } else {
                Button(action: onOpenRoom) {
                    Text(roomName)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(roomName)
            }
        }

        @ViewBuilder
        private var compactTitleRow: some View {
            HStack(spacing: 8) {
                if isDetail {
                    if !hidesCustomBackButton {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left")
                                .font(.title3.weight(.semibold))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.back)
                        .help(L10n.back)
                    }
                    Text(roomName)
                        .font(.title2.weight(.semibold))
                        .lineLimit(1)
                } else {
                    Button(action: onOpenRoom) {
                        Text(roomName)
                            .font(.title3.weight(.semibold))
                            .lineLimit(1)
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(roomName)
                }
                Spacer(minLength: 0)
            }
        }

        @ViewBuilder
        private var compactScenesRow: some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    scenesButton
                    if !shortcuts.isEmpty {
                        SceneShortcutButtons(
                            scenes: Array(shortcuts.prefix(3)),
                            roomName: roomName,
                            hueSceneNamePrefix: hueSceneNamePrefix,
                            homeID: homeID,
                            onRun: onRun,
                            isCompact: true
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }

        @ViewBuilder
        private var scenesButton: some View {
            Button(action: onOpenScenes) {
                Label(L10n.scenes, systemImage: SceneButtonLayout.symbolName)
                    .padding(.horizontal, 12)
                    .padding(.vertical, isCompact ? 12 : 8)
                    .background(.tint.opacity(0.20), in: RoundedRectangle(cornerRadius: SceneButtonLayout.cornerRadius, style: .continuous))
                    .frame(minHeight: isCompact ? 44 : 0)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.scenes)
        }
    }

    private struct RoomLightControls: View {
        @EnvironmentObject private var homeStore: HomeStore
        @EnvironmentObject private var controlState: ControlState
        @AppStorage("accentColor") private var accentColor = AppAccent.orange.rawValue

        let lights: [AccessorySnapshot]
        let homeAssistantLights: [HomeAssistantControl]
        let homeID: String
        let displayRoomID: String
        let roomName: String
        var isCompact: Bool = false
        @State private var previewPower: Bool?
        @State private var draftBrightness = 0.0
        @State private var isEditingBrightness = false
        @State private var powerCommandGeneration = CommandAttemptGeneration()
        @State private var brightnessCommandGeneration = CommandAttemptGeneration()
        @State private var hasBrightnessPreview = false

        private var powerRetryKey: RoomLightRetryKey {
            RoomLightRetryKey(homeID: homeID, displayRoomID: displayRoomID, kind: .power)
        }

        private var brightnessRetryKey: RoomLightRetryKey {
            RoomLightRetryKey(homeID: homeID, displayRoomID: displayRoomID, kind: .brightness)
        }

        private var powerRetry: RoomLightRetryTransaction? {
            homeStore.roomLightRetryRegistry.transactions[powerRetryKey]
        }

        private var brightnessRetry: RoomLightRetryTransaction? {
            homeStore.roomLightRetryRegistry.transactions[brightnessRetryKey]
        }

        private var controllableLights: [AccessorySnapshot] {
            lights.filter(\.reachable)
        }

        private var brightnessLights: [AccessorySnapshot] {
            controllableLights.filter(\.hasBrightnessControl)
        }

        private var homeAssistantBrightnessLights: [HomeAssistantControl] {
            homeAssistantLights.filter { $0.brightness != nil }
        }

        private var actualPower: Bool {
            let states = controllableLights.map { $0.powerState == true }
                + homeAssistantLights.map { $0.state == "on" }
            // A room is lit when any lamp is on. This makes the master switch
            // useful for a partially lit room: one tap turns everything off.
            return states.contains(true)
        }

        private var displayedPower: Bool {
            previewPower ?? actualPower
        }

        private var hasEnabledLight: Bool {
            if let previewPower { return previewPower }
            return controllableLights.contains { $0.powerState == true }
                || homeAssistantLights.contains { $0.state == "on" }
        }

        private var actualBrightness: Double {
            let values = brightnessLights.compactMap(\.brightness)
                + homeAssistantBrightnessLights.compactMap(\.brightness)
            guard !values.isEmpty else { return 0 }
            return values.reduce(0, +) / Double(values.count)
        }

        private var hasBrightnessControl: Bool {
            !brightnessLights.isEmpty || !homeAssistantBrightnessLights.isEmpty
        }

        private var hasPendingControl: Bool {
            controllableLights.contains { controlState.pendingAccessoryIDs.contains($0.id) }
                || homeAssistantLights.contains { controlState.pendingHomeAssistantEntityIDs.contains($0.entityID) }
        }

        private var accent: Color {
            AppAccent(rawValue: accentColor)?.color ?? .orange
        }

        private var brightnessTint: Color {
            hasEnabledLight ? accent : Color.primary.opacity(0.28)
        }

        var body: some View {
            Group {
                if isCompact {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Label(L10n.roomLights, systemImage: "lightbulb.fill")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            powerToggle
                            retryButtons
                        }
                        if hasBrightnessControl {
                            HStack(spacing: 10) {
                                brightnessSlider
                                brightnessValueLabel
                            }
                        }
                    }
                } else {
                    HStack(spacing: 12) {
                        Label(L10n.roomLights, systemImage: "lightbulb.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        powerToggle

                        if hasBrightnessControl {
                            brightnessSlider
                            brightnessValueLabel
                        }

                        retryButtons
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(maxWidth: 546, alignment: .leading)
            .onAppear { draftBrightness = actualBrightness }
            .onChange(of: actualBrightness) { _, value in
                guard !isEditingBrightness else { return }
                if hasBrightnessPreview {
                    guard abs(value - draftBrightness) <= 1 else { return }
                    hasBrightnessPreview = false
                }
                withAnimation(DashboardStateAnimation.control) {
                    draftBrightness = value
                }
            }
            .onChange(of: actualPower) { _, value in
                if previewPower == value { previewPower = nil }
            }
        }

        @ViewBuilder
        private var powerToggle: some View {
            Button {
                let requestedPower = !displayedPower
                performPowerCommand(
                    accessoryIDs: controllableLights.map(\.id),
                    controls: homeAssistantLights,
                    requestedValue: requestedPower
                )
            } label: {
                ZStack(alignment: displayedPower ? .trailing : .leading) {
                    Capsule()
                        .fill(displayedPower ? accent : Color.primary.opacity(0.18))
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                        .padding(3)
                }
                .frame(width: 44, height: 28)
                .animation(DashboardStateAnimation.control, value: displayedPower)
            }
            .buttonStyle(.plain)
            .frame(minWidth: isCompact ? 44 : 0, minHeight: isCompact ? 44 : 0)
            .contentShape(Rectangle())
            .disabled((controllableLights.isEmpty && homeAssistantLights.isEmpty) || hasPendingControl)
            .accessibilityLabel(L10n.roomPowerLabel(roomName))
            .accessibilityValue(displayedPower ? L10n.powerOn : L10n.powerOff)
        }

        @ViewBuilder
        private var brightnessSlider: some View {
            Slider(
                value: $draftBrightness,
                in: 0...100,
                step: 1,
                onEditingChanged: { editing in
                    isEditingBrightness = editing
                    guard !editing else { return }
                    let value = draftBrightness
                    performBrightnessCommand(
                        accessoryIDs: brightnessLights.map(\.id),
                        controls: homeAssistantBrightnessLights,
                        requestedValue: value
                    )
                }
            )
            .tint(brightnessTint)
            .animation(DashboardStateAnimation.control, value: draftBrightness)
            .disabled(hasPendingControl)
            .accessibilityLabel(L10n.roomBrightnessLabel(roomName))
        }

        private var brightnessValueLabel: some View {
            let valueText = AdaptivePresentation.roomBrightnessValueText(draftBrightness)
            return Text(valueText)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(
                    minWidth: CGFloat(AdaptivePresentation.roomBrightnessValueMinimumWidth),
                    alignment: .trailing
                )
                .accessibilityLabel("\(L10n.brightness): \(valueText)")
        }

        @ViewBuilder
        private var retryButtons: some View {
            if let retry = powerRetry,
               case .power = retry.requestedValue {
                Button {
                    retryPowerCommand(retry)
                } label: {
                    Image(systemName: "arrow.clockwise.circle")
                        .frame(width: isCompact ? 44 : 20, height: isCompact ? 44 : 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(hasPendingControl)
                .accessibilityLabel(L10n.retry)
                .help(L10n.retry)
            }

            if let retry = brightnessRetry,
               case .brightness = retry.requestedValue {
                Button {
                    retryBrightnessCommand(retry)
                } label: {
                    Image(systemName: "sun.max.circle")
                        .frame(width: isCompact ? 44 : 20, height: isCompact ? 44 : 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(hasPendingControl)
                .accessibilityLabel(L10n.retry)
                .help(L10n.retry)
            }
        }

        private func performPowerCommand(
            accessoryIDs: [String],
            controls: [HomeAssistantControl],
            requestedValue: Bool
        ) {
            let requestedValueModel = RoomLightRequestedValue.power(requestedValue)
            let tokenCandidate = homeStore.beginRoomLightCommand(
                key: powerRetryKey,
                requestedValue: requestedValueModel
            )
            guard let attempt = powerCommandGeneration.accept(tokenCandidate) else { return }
            let token = attempt.token
            let generation = attempt.generation
            withAnimation(DashboardStateAnimation.control) {
                previewPower = requestedValue
            }
            homeStore.setRoomPower(
                accessoryIDs: accessoryIDs,
                homeAssistantControls: controls,
                inHomeID: homeID,
                isOn: requestedValue
            ) { result in
                let isCurrentCommand = homeStore.finishRoomLightCommand(
                    key: powerRetryKey,
                    token: token,
                    requestedValue: requestedValueModel,
                    result: result
                )
                guard isCurrentCommand else { return }
                guard powerCommandGeneration.isCurrent(generation) else { return }
                if result.isCompleteSuccess {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        guard powerCommandGeneration.isCurrent(generation) else { return }
                        withAnimation(DashboardStateAnimation.control) { previewPower = nil }
                    }
                    return
                }
                withAnimation(DashboardStateAnimation.control) { previewPower = nil }
            }
        }

        private func retryPowerCommand(_ retry: RoomLightRetryTransaction) {
            guard case .power(let requestedValue) = retry.requestedValue else { return }
            let currentAppleIDs = Set(controllableLights.map(\.id))
            let currentHomeAssistantIDs = Set(homeAssistantLights.map(\.entityID))
            let accessoryIDs = BatchRetryScope.currentTargetIDs(
                failedIDs: retry.failedAppleAccessoryIDs,
                currentIDs: currentAppleIDs
            )
            let homeAssistantIDs = Set(BatchRetryScope.currentTargetIDs(
                failedIDs: retry.failedHomeAssistantEntityIDs,
                currentIDs: currentHomeAssistantIDs
            ))
            let controls = homeAssistantLights.filter {
                homeAssistantIDs.contains($0.entityID)
            }
            guard !accessoryIDs.isEmpty || !controls.isEmpty else {
                homeStore.clearRoomLightRetry(powerRetryKey)
                return
            }
            performPowerCommand(
                accessoryIDs: accessoryIDs,
                controls: controls,
                requestedValue: requestedValue
            )
        }

        private func performBrightnessCommand(
            accessoryIDs: [String],
            controls: [HomeAssistantControl],
            requestedValue: Double
        ) {
            let requestedValueModel = RoomLightRequestedValue.brightness(requestedValue)
            let tokenCandidate = homeStore.beginRoomLightCommand(
                key: brightnessRetryKey,
                requestedValue: requestedValueModel
            )
            guard let attempt = brightnessCommandGeneration.accept(tokenCandidate) else { return }
            let token = attempt.token
            let generation = attempt.generation
            hasBrightnessPreview = true
            homeStore.setRoomBrightness(
                accessoryIDs: accessoryIDs,
                homeAssistantControls: controls,
                inHomeID: homeID,
                value: requestedValue
            ) { result in
                let isCurrentCommand = homeStore.finishRoomLightCommand(
                    key: brightnessRetryKey,
                    token: token,
                    requestedValue: requestedValueModel,
                    result: result
                )
                guard isCurrentCommand else { return }
                guard brightnessCommandGeneration.isCurrent(generation) else { return }
                if result.isCompleteSuccess {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        guard brightnessCommandGeneration.isCurrent(generation),
                              !isEditingBrightness else { return }
                        hasBrightnessPreview = false
                        withAnimation(DashboardStateAnimation.control) {
                            draftBrightness = actualBrightness
                        }
                    }
                    return
                }
                hasBrightnessPreview = false
                withAnimation(DashboardStateAnimation.control) {
                    draftBrightness = actualBrightness
                }
            }
        }

        private func retryBrightnessCommand(_ retry: RoomLightRetryTransaction) {
            guard case .brightness(let requestedValue) = retry.requestedValue else { return }
            let currentAppleIDs = Set(brightnessLights.map(\.id))
            let currentHomeAssistantIDs = Set(homeAssistantBrightnessLights.map(\.entityID))
            let accessoryIDs = BatchRetryScope.currentTargetIDs(
                failedIDs: retry.failedAppleAccessoryIDs,
                currentIDs: currentAppleIDs
            )
            let homeAssistantIDs = Set(BatchRetryScope.currentTargetIDs(
                failedIDs: retry.failedHomeAssistantEntityIDs,
                currentIDs: currentHomeAssistantIDs
            ))
            let controls = homeAssistantBrightnessLights.filter {
                homeAssistantIDs.contains($0.entityID)
            }
            guard !accessoryIDs.isEmpty || !controls.isEmpty else {
                homeStore.clearRoomLightRetry(brightnessRetryKey)
                return
            }
            performBrightnessCommand(
                accessoryIDs: accessoryIDs,
                controls: controls,
                requestedValue: requestedValue
            )
        }
    }

    private struct SceneShortcutButtons: View {
        @Environment(\.colorScheme) private var colorScheme
        @EnvironmentObject private var controlState: ControlState
        @EnvironmentObject private var homeStore: HomeStore
        let scenes: [SceneShortcut]
        let roomName: String
        let hueSceneNamePrefix: String?
        let homeID: String
        let onRun: (SceneShortcut, String) -> Void
        var isCompact: Bool = false

        var body: some View {
            HStack(spacing: 8) {
                ForEach(scenes) { scene in
                    Button {
                        onRun(scene, homeID)
                    } label: {
                        HStack(spacing: 5) {
                            if isPending(scene) {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: SceneButtonLayout.symbolName)
                            }
                            Text(displayName(scene))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, isCompact ? 12 : 8)
                        .background(
                            scene.palette.gradient(for: colorScheme).opacity(0.30),
                            in: RoundedRectangle(cornerRadius: SceneButtonLayout.cornerRadius, style: .continuous)
                        )
                        .frame(minHeight: isCompact ? 44 : 0)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isPending(scene))
                    .accessibilityLabel(displayName(scene))
                }
            }
        }

        private func isPending(_ scene: SceneShortcut) -> Bool {
            switch scene.source {
            case .appleHome: return controlState.pendingSceneIDs.contains(scene.appleScene!.id)
            case .hue:
                return controlState.pendingHueSceneIDs.contains(scene.hueScene!.id)
                    || homeStore.hueBridgeConnectionState == .discovering
            }
        }

        private func displayName(_ scene: SceneShortcut) -> String {
            if case .hue = scene.source,
               let hueSceneNamePrefix,
               scene.name.hasPrefix(hueSceneNamePrefix + " ") {
                return String(scene.name.dropFirst(hueSceneNamePrefix.count + 1))
            }
            let prefix = roomName + " "
            return scene.name.hasPrefix(prefix) ? String(scene.name.dropFirst(prefix.count)) : scene.name
        }
    }

    /// Full scene library for a dedicated room screen. Keeping it inline means
    /// the room is an actionable space rather than a dashboard that opens a
    /// second, redundant modal just to reveal the rest of its lighting.
    private struct RoomScenesSection: View {
        @EnvironmentObject private var homeStore: HomeStore

        let context: RoomSceneContext
        let onRun: (SceneShortcut, String) -> Void
        var isCompact: Bool = false
        @State private var isCreating = false
        @State private var name = ""
        @State private var isSaving = false

        private var hasScenes: Bool {
            !context.hueScenes.isEmpty || !context.appleScenes.isEmpty
        }

        private var canSaveCurrentLighting: Bool {
            context.canCreate && homeStore.canSaveCurrentLightingScene(
                accessoryIDs: context.appleLightAccessoryIDs,
                roomIDs: context.appleRoomIDs,
                inHomeID: context.homeID
            )
        }

        private var sceneCreationInProgress: Bool {
            homeStore.isSceneCreationInProgress(
                homeID: context.homeID,
                targetAccessoryIDs: context.appleLightAccessoryIDs
            )
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                if hasScenes {
                    if !context.hueScenes.isEmpty {
                        SceneGroup(
                            title: "Philips Hue",
                            scenes: context.hueScenes.map(SceneShortcut.hue),
                            context: context,
                            onRun: onRun
                        )
                    }
                    if !context.appleScenes.isEmpty {
                        SceneGroup(
                            title: "Apple Home",
                            scenes: context.appleScenes.map(SceneShortcut.apple),
                            context: context,
                            onRun: onRun
                        )
                    }
                    sceneCreationControl
                } else {
                    if isCompact {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                Image(systemName: SceneButtonLayout.symbolName)
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L10n.noScenesTitle)
                                        .font(.headline)
                                    Text(L10n.noScenesDescription)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            sceneCreationControl
                        }
                    } else {
                        HStack(spacing: 12) {
                            Image(systemName: SceneButtonLayout.symbolName)
                                .font(.title3)
                                .foregroundStyle(.secondary)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.noScenesTitle)
                                    .font(.headline)
                                Text(L10n.noScenesDescription)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 12)
                            sceneCreationControl
                        }
                    }
                }
            }
            .padding(18)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(.primary.opacity(0.12), lineWidth: 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
        }

        @ViewBuilder
        private var sceneCreationControl: some View {
            if context.canCreate {
                if isCompact, isCreating, !sceneCreationInProgress {
                    VStack(spacing: 10) {
                        TextField(L10n.sceneName, text: $name)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(save)
                        HStack(spacing: 10) {
                            Button(action: save) {
                                if isSaving { ProgressView().controlSize(.small) }
                                else { Label(L10n.save, systemImage: "checkmark") }
                            }
                            .buttonStyle(.borderedProminent)
                            .frame(minHeight: 44)
                            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                            Button {
                                isCreating = false
                            } label: {
                                Label(L10n.cancel, systemImage: "xmark")
                            }
                            .buttonStyle(.bordered)
                            .frame(minHeight: 44)
                            .disabled(isSaving)
                            Spacer(minLength: 0)
                        }
                    }
                } else {
                    HStack(spacing: 10) {
                        if sceneCreationInProgress {
                            ProgressView().controlSize(.small)
                            Text(L10n.sceneCreationInProgress)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else if isCreating {
                            TextField(L10n.sceneName, text: $name)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(save)
                            Button(action: save) {
                                if isSaving { ProgressView().controlSize(.small) }
                                else { Image(systemName: "checkmark") }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                            .accessibilityLabel(L10n.save)
                            Button { isCreating = false } label: { Image(systemName: "xmark") }
                                .buttonStyle(.bordered)
                                .disabled(isSaving)
                                .accessibilityLabel(L10n.cancel)
                        } else {
                            Spacer(minLength: 0)
                            Button {
                                name = ""
                                isCreating = true
                            } label: {
                                Label(L10n.saveCurrentLighting, systemImage: "plus")
                            }
                            .buttonStyle(.borderedProminent)
                            .frame(minHeight: isCompact ? 44 : 0)
                            .disabled(!canSaveCurrentLighting)
                        }
                    }
                }
            }
        }

        private func save() {
            guard canSaveCurrentLighting,
                  !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !isSaving else { return }
            isSaving = true
            homeStore.saveCurrentLightingScene(
                name: name,
                accessoryIDs: context.appleLightAccessoryIDs,
                roomIDs: context.appleRoomIDs,
                inHomeID: context.homeID
            ) { succeeded in
                isSaving = false
                if succeeded { isCreating = false }
            }
        }
    }

    /// Shared scene tiles make the modal library and the dedicated room screen
    /// render exactly the same palette, pending state, and source semantics.
    private struct SceneGroup: View {
        @EnvironmentObject private var controlState: ControlState
        @EnvironmentObject private var homeStore: HomeStore
        @Environment(\.colorScheme) private var colorScheme

        let title: String
        let scenes: [SceneShortcut]
        let context: RoomSceneContext
        let onRun: (SceneShortcut, String) -> Void

        private let columns = [GridItem(.adaptive(minimum: 170, maximum: 240), spacing: 12)]

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.headline)
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(scenes) { scene in
                        Button {
                            onRun(scene, context.homeID)
                        } label: {
                            HStack(spacing: 9) {
                                if isPending(scene) {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: SceneButtonLayout.symbolName)
                                        .font(.headline)
                                }
                                Text(displayName(scene))
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(.white)
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .background(
                                scene.palette.gradient(for: colorScheme).opacity(0.28),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isPending(scene))
                    }
                }
            }
        }

        private func isPending(_ scene: SceneShortcut) -> Bool {
            switch scene.source {
            case .appleHome: return controlState.pendingSceneIDs.contains(scene.appleScene!.id)
            case .hue:
                return controlState.pendingHueSceneIDs.contains(scene.hueScene!.id)
                    || homeStore.hueBridgeConnectionState == .discovering
            }
        }

        private func displayName(_ scene: SceneShortcut) -> String {
            guard case .hue = scene.source,
                  let prefix = context.hueSceneNamePrefix,
                  scene.name.hasPrefix(prefix + " ") else { return scene.name }
            return String(scene.name.dropFirst(prefix.count + 1))
        }
    }

    private struct SceneLibrarySheet: View {
        @EnvironmentObject private var homeStore: HomeStore
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass

        let context: RoomSceneContext
        let onRun: (SceneShortcut, String) -> Void
        let onClose: () -> Void
        @State private var isCreating = false
        @State private var name = ""
        @State private var isSaving = false

        private var isCompact: Bool {
            horizontalSizeClass == .compact
        }

        private var canSaveCurrentLighting: Bool {
            context.canCreate && homeStore.canSaveCurrentLightingScene(
                accessoryIDs: context.appleLightAccessoryIDs,
                roomIDs: context.appleRoomIDs,
                inHomeID: context.homeID
            )
        }

        private var sceneCreationInProgress: Bool {
            homeStore.isSceneCreationInProgress(
                homeID: context.homeID,
                targetAccessoryIDs: context.appleLightAccessoryIDs
            )
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(context.roomName)
                            .font(.title2.weight(.semibold))
                        Text(L10n.scenes)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .frame(width: isCompact ? 44 : 32, height: isCompact ? 44 : 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .disabled(sceneCreationInProgress)
                    .accessibilityLabel(L10n.close)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if !context.hueScenes.isEmpty {
                            sceneGroup("Philips Hue", scenes: context.hueScenes.map(SceneShortcut.hue))
                        }
                        if !context.appleScenes.isEmpty {
                            sceneGroup("Apple Home", scenes: context.appleScenes.map(SceneShortcut.apple))
                        }
                        if context.canCreate {
                            Divider()
                            if sceneCreationInProgress {
                                HStack(spacing: 10) {
                                    ProgressView().controlSize(.small)
                                    Text(L10n.sceneCreationInProgress)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                            } else {
                                if isCompact {
                                    VStack(alignment: .trailing, spacing: 10) {
                                        if !isCreating {
                                            Button {
                                                name = ""
                                                isCreating = true
                                            } label: {
                                                Label(L10n.saveCurrentLighting, systemImage: "plus")
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .frame(minHeight: 44)
                                            .disabled(!canSaveCurrentLighting)
                                        }
                                        if isCreating {
                                            compactCreationForm
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                                } else {
                                    HStack {
                                        Spacer()
                                        if !isCreating {
                                            Button {
                                                name = ""
                                                isCreating = true
                                            } label: {
                                                Label(L10n.saveCurrentLighting, systemImage: "plus")
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .disabled(!canSaveCurrentLighting)
                                        }
                                    }
                                    if isCreating {
                                        HStack(spacing: 8) {
                                            TextField(L10n.sceneName, text: $name)
                                                .textFieldStyle(.roundedBorder)
                                                .onSubmit(save)
                                            Button(action: save) {
                                                if isSaving { ProgressView().controlSize(.small) }
                                                else { Image(systemName: "checkmark") }
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                                            .accessibilityLabel(L10n.save)
                                            Button { isCreating = false } label: { Image(systemName: "xmark") }
                                                .buttonStyle(.bordered)
                                                .disabled(isSaving)
                                                .accessibilityLabel(L10n.cancel)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 420)
            }
            .padding(isCompact ? 20 : 24)
            .frame(maxWidth: CGFloat(AdaptivePresentation.sceneLibraryModalWidth))
            .fixedSize(horizontal: false, vertical: !isCompact)
        }

        @ViewBuilder
        private var compactCreationForm: some View {
            VStack(spacing: 10) {
                TextField(L10n.sceneName, text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                HStack(spacing: 10) {
                    Button(action: save) {
                        if isSaving { ProgressView().controlSize(.small) }
                        else { Label(L10n.save, systemImage: "checkmark") }
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                    Button {
                        isCreating = false
                    } label: {
                        Label(L10n.cancel, systemImage: "xmark")
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .disabled(isSaving)
                    Spacer(minLength: 0)
                }
            }
        }

        @ViewBuilder
        private func sceneGroup(_ title: String, scenes: [SceneShortcut]) -> some View {
            SceneGroup(title: title, scenes: scenes, context: context, onRun: onRun)
        }

        private func save() {
            guard canSaveCurrentLighting,
                  !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !isSaving else { return }
            isSaving = true
            homeStore.saveCurrentLightingScene(
                name: name,
                accessoryIDs: context.appleLightAccessoryIDs,
                roomIDs: context.appleRoomIDs,
                inHomeID: context.homeID
            ) { succeeded in
                isSaving = false
                if succeeded { isCreating = false }
            }
        }
    }

    private func hasDetailContent(_ device: DisplayDevice) -> Bool {
        !displayDetails(for: device).isEmpty
            || !displayCapabilities(for: device).isEmpty
            || appleAccessoryControlProjection(
                in: device,
                homeAssistantPresentationIsFresh: homeStore.homeAssistantPresentationSnapshotFresh,
                homeAssistantMutationsAreFresh: homeStore.homeAssistantControlSnapshotFresh,
                homeAssistantDomains: ["light"],
                supports: {
                    $0.hasBrightnessControl || $0.hasColorControl || $0.hasColorTemperatureControl
                }
            ) != nil
    }

    private struct PowerControl: View {
        @EnvironmentObject private var homeStore: HomeStore
        @EnvironmentObject private var controlState: ControlState
        @AppStorage("accentColor") private var accentColor = AppAccent.orange.rawValue

        let accessory: AccessorySnapshot
        let homeID: String
        let isCompact: Bool
        @State private var previewState: Bool?
        @State private var renderedState: Bool?
        @State private var commandGeneration = 0

        private var accent: Color {
            AppAccent(rawValue: accentColor)?.color ?? .orange
        }

        var body: some View {
            if let confirmedState = accessory.powerState {
                let displayedState = previewState ?? renderedState ?? confirmedState
                Button {
                    let requestedState = !displayedState
                    commandGeneration += 1
                    let generation = commandGeneration
                    withAnimation(DashboardStateAnimation.control) {
                        previewState = requestedState
                    }
                    homeStore.setPower(
                        accessoryID: accessory.id,
                        inHomeID: homeID,
                        isOn: requestedState
                    ) { succeeded in
                        guard generation == commandGeneration else { return }
                        if succeeded {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                guard generation == commandGeneration else { return }
                                withAnimation(DashboardStateAnimation.control) {
                                    previewState = nil
                                }
                            }
                        } else {
                            withAnimation(DashboardStateAnimation.control) {
                                previewState = nil
                            }
                        }
                    }
                } label: {
                    ZStack(alignment: displayedState ? .top : .bottom) {
                        Capsule()
                            .fill(displayedState ? accent : Color.primary.opacity(0.18))
                        Circle()
                            .fill(.white)
                            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                            .padding(4)
                            .scaleEffect(displayedState ? 1 : 0.94)
                    }
                    .frame(width: isCompact ? 26 : 34, height: isCompact ? 40 : 64)
                    .clipped()
                    .animation(DashboardStateAnimation.control, value: displayedState)
                    .overlay {
                        if controlState.pendingAccessoryIDs.contains(accessory.id) {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .frame(width: isCompact ? 44 : 34, height: isCompact ? 44 : 64)
                .buttonStyle(.plain)
                .disabled(!accessory.reachable || controlState.pendingAccessoryIDs.contains(accessory.id))
                .accessibilityLabel(L10n.powerLabel(accessory.name))
                .accessibilityValue(displayedState ? L10n.powerOn : L10n.powerOff)
                .onAppear {
                    renderedState = confirmedState
                }
                .onChange(of: confirmedState) { _, actualState in
                    withAnimation(DashboardStateAnimation.control) {
                        renderedState = actualState
                        if actualState == previewState {
                            previewState = nil
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(L10n.powerLoading)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private struct HomeAssistantPowerControl: View {
        @EnvironmentObject private var homeStore: HomeStore
        @EnvironmentObject private var controlState: ControlState
        @AppStorage("accentColor") private var accentColor = AppAccent.orange.rawValue

        let control: HomeAssistantControl
        let name: String
        let available: Bool
        let isCompact: Bool
        @State private var previewState: Bool?
        @State private var renderedState: Bool?
        @State private var commandGeneration = 0

        private var accent: Color {
            AppAccent(rawValue: accentColor)?.color ?? .orange
        }

        private var confirmedState: Bool { control.state == "on" }

        var body: some View {
            let displayedState = previewState ?? renderedState ?? confirmedState
            Button {
                let requestedState = !displayedState
                commandGeneration += 1
                let generation = commandGeneration
                withAnimation(DashboardStateAnimation.control) {
                    previewState = requestedState
                }
                homeStore.setHomeAssistantPower(control: control, isOn: requestedState) { succeeded in
                    guard generation == commandGeneration else { return }
                    if succeeded {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            guard generation == commandGeneration else { return }
                            withAnimation(DashboardStateAnimation.control) {
                                previewState = nil
                            }
                        }
                    } else {
                        withAnimation(DashboardStateAnimation.control) {
                            previewState = nil
                        }
                    }
                }
            } label: {
                ZStack(alignment: displayedState ? .top : .bottom) {
                    Capsule().fill(displayedState ? accent : Color.primary.opacity(0.18))
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                        .padding(4)
                        .scaleEffect(displayedState ? 1 : 0.94)
                }
                .frame(width: isCompact ? 26 : 34, height: isCompact ? 40 : 64)
                .clipped()
                .animation(DashboardStateAnimation.control, value: displayedState)
                .overlay {
                    if controlState.pendingHomeAssistantEntityIDs.contains(control.entityID) {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .frame(width: isCompact ? 44 : 34, height: isCompact ? 44 : 64)
            .buttonStyle(.plain)
            .disabled(!available || controlState.pendingHomeAssistantEntityIDs.contains(control.entityID))
            .accessibilityLabel(L10n.powerLabel(name))
            .accessibilityValue(displayedState ? L10n.powerOn : L10n.powerOff)
            .onAppear {
                renderedState = confirmedState
            }
            .onChange(of: confirmedState) { _, actualState in
                withAnimation(DashboardStateAnimation.control) {
                    renderedState = actualState
                    if actualState == previewState { previewState = nil }
                }
            }
        }
    }

    private struct CoverControl: View {
        @EnvironmentObject private var homeStore: HomeStore
        @EnvironmentObject private var controlState: ControlState
        @AppStorage("accentColor") private var accentColor = AppAccent.orange.rawValue

        let accessory: AccessorySnapshot
        let homeID: String
        let mutationAllowed: Bool
        let isCompact: Bool
        let statusText: String?
        @State private var draftPosition = 0.0
        @State private var confirmedPosition = 0.0
        @State private var isEditing = false
        @State private var commandGeneration = 0

        private var accent: Color {
            AppAccent(rawValue: accentColor)?.color ?? .orange
        }

        var body: some View {
            if let currentPosition = accessory.coverPosition {
                VStack(alignment: .leading, spacing: isCompact ? 0 : 6) {
                    HStack {
                        Text(statusText ?? L10n.coverOpen(percent: Int(draftPosition.rounded())))
                            .font(isCompact ? .caption2.weight(.medium) : .subheadline.weight(.medium))
                            .foregroundStyle(statusText == nil ? Color.primary : Color.red.opacity(0.62))
                            .lineLimit(1)
                    }
                    Slider(
                        value: $draftPosition,
                        in: 0...100,
                        step: 1,
                        onEditingChanged: { editing in
                            isEditing = editing
                            guard !editing else { return }
                            guard mutationAllowed else {
                                draftPosition = confirmedPosition
                                return
                            }
                            commandGeneration += 1
                            let generation = commandGeneration
                            homeStore.setCoverPosition(
                                accessoryID: accessory.id,
                                inHomeID: homeID,
                                position: Int(draftPosition.rounded())
                            ) { succeeded in
                                guard generation == commandGeneration else { return }
                                guard !succeeded else {
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                        guard generation == commandGeneration, !isEditing else { return }
                                        draftPosition = confirmedPosition
                                    }
                                    return
                                }
                                draftPosition = confirmedPosition
                            }
                        }
                    )
                    .controlSize(isCompact ? .mini : .regular)
                    .tint(accent)
                    .disabled(
                        !accessory.reachable
                            || !mutationAllowed
                            || controlState.pendingAccessoryIDs.contains(accessory.id)
                    )
                    .accessibilityLabel(L10n.coverLabel(accessory.name))
                }
                .onAppear {
                    confirmedPosition = Double(currentPosition)
                    draftPosition = confirmedPosition
                }
                .onChange(of: accessory.coverPosition) { _, newPosition in
                    guard !isEditing, let newPosition else { return }
                    confirmedPosition = Double(newPosition)
                    draftPosition = confirmedPosition
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(L10n.coverLoading)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func iconName(for device: DisplayDevice) -> String {
        let details = (device.homeAssistantDevice?.capabilities ?? [])
            + device.accessories.flatMap(\.services)
        let text = (device.name + " " + details.joined(separator: " ")).lowercased()
        if text.contains("smoke") || text.contains("carbon monoxide") || text.contains("gas") { return "smoke.fill" }
        if text.contains("leak") || text.contains("water") { return "drop.fill" }
        if text.contains("door") || text.contains("contact") { return "door.left.hand.open" }
        if text.contains("curtain") || text.contains("window") || device.accessories.contains(where: { $0.hasCoverControl }) { return "window.vertical.open" }
        if text.contains("temperature") || text.contains("humidity") { return "thermometer.medium" }
        if hasService(device, HMServiceTypeAirPurifier) || text.contains("air purifier") { return "air.purifier.fill" }
        if hasService(device, HMServiceTypeOutlet) { return "poweroutlet.type.b" }
        if hasService(device, HMServiceTypeSwitch) { return "switch.2" }
        if hasService(device, HMServiceTypeLightbulb) || text.contains("light") || text.contains("hue") { return "lightbulb.fill" }
        if device.homeAssistantDevice?.controls.contains(where: { $0.domain == "fan" }) == true { return "fan.fill" }
        if text.contains("speaker") || text.contains("sonos") || text.contains("homepod") { return "hifispeaker.fill" }
        return "cube.fill"
    }

    private func isOffline(_ device: DisplayDevice) -> Bool {
        DeviceCardPresentation.isOffline(
            independentAppleReachability: device.accessories
                .filter { !$0.isHomeAssistantProxy }
                .map(\.reachable),
            homeAssistantAvailable: device.homeAssistantDevice == nil
                ? nil
                : homeStore.homeAssistantPresentationSnapshotFresh && device.homeAssistantDevice?.available == true,
            proxyAppleReachability: device.accessories
                .filter(\.isHomeAssistantProxy)
                .map(\.reachable),
            requiresHomeAssistantHealth: device.requiresHomeAssistantHealth
        )
    }

    /// HomeKit accessories published by Home Assistant are proxies: their
    /// reachability only proves the HA bridge is connected to Apple Home, not
    /// that the underlying device is usable.  Do not let such a proxy mask an
    /// unavailable Home Assistant control.
    private var accent: Color {
        AppAccent(rawValue: accentColor)?.color ?? .orange
    }

    private func hasActivePower(_ device: DisplayDevice) -> Bool {
        let independentApplePowerStates = device.accessories
            .filter { !$0.isHomeAssistantProxy && $0.reachable }
            .compactMap(\.powerState)
        let homeAssistantProxyPowerStates = device.accessories
            .filter { $0.isHomeAssistantProxy && $0.reachable }
            .compactMap(\.powerState)
        let homeAssistantPowerStates = device.homeAssistantDevice?.controls.compactMap { control -> Bool? in
            guard control.available,
                  ["fan", "humidifier", "light", "switch"].contains(control.domain) else { return nil }
            return control.state == "on"
        } ?? []
        return DeviceCardPresentation.hasActivePower(
            independentApplePowerStates: independentApplePowerStates,
            homeAssistantPowerStates: homeAssistantPowerStates,
            homeAssistantAvailable: device.homeAssistantDevice == nil
                ? nil
                : homeStore.homeAssistantPresentationSnapshotFresh && device.homeAssistantDevice?.available == true,
            homeAssistantProxyPowerStates: homeAssistantProxyPowerStates,
            requiresHomeAssistantHealth: device.requiresHomeAssistantHealth
        )
    }

    private func cardVisualState(for device: DisplayDevice) -> CardVisualState {
        CardVisualState(
            presentation: cardPresentation(for: device),
            lightingAccent: lightingAccent(for: device)
        )
    }

    /// Returns the current colour of a powered light only. Sensors, bridges,
    /// plugs and inactive lamps retain the neutral card treatment.
    private func lightingAccent(for device: DisplayDevice) -> SceneAccent? {
        let activeLights = activeLightAccessories(in: device)
        guard DeviceCardPresentation.shouldUseLightingColour(
            presentation: cardPresentation(for: device),
            hasActiveLight: !activeLights.isEmpty
        ) else { return nil }
        if let colouredLight = activeLights.first(where: {
            ($0.saturation ?? 0) > 5 && $0.hue != nil
        }), let hue = colouredLight.hue, let saturation = colouredLight.saturation {
            return SceneAccent(
                hue: hue / 360,
                saturation: saturation / 100,
                brightness: max(min((colouredLight.brightness ?? 100) / 100, 1), 0.45)
            )
        }
        if let temperature = activeLights.first(where: { $0.colorTemperature != nil })?.colorTemperature {
            return SceneAccent.apple(hue: nil, saturation: nil, colorTemperature: temperature)
        }
        return nil
    }

    private func activeLightAccessories(in device: DisplayDevice) -> [AccessorySnapshot] {
        let direct = device.accessories.filter {
            !$0.isHomeAssistantProxy && $0.reachable && isLightingAccessory($0)
        }
        if !direct.isEmpty { return direct.filter { $0.powerState == true } }
        let proxies = device.accessories.filter {
            $0.isHomeAssistantProxy && $0.reachable && isLightingAccessory($0)
        }
        if let homeAssistantDevice = device.homeAssistantDevice {
            let hasAuthoritativeOnLight = homeStore.homeAssistantPresentationSnapshotFresh
                && homeAssistantDevice.available
                && homeAssistantDevice.controls.contains {
                    $0.domain == "light" && $0.available && $0.state == "on"
                }
            return hasAuthoritativeOnLight ? proxies : []
        }
        return proxies.filter { $0.powerState == true }
    }

    /// Brightness is useful only for a lamp that is currently on. Showing the
    /// remembered level for an off light would look like a live reading.
    private func displayedLightingBrightness(for device: DisplayDevice) -> Int? {
        let directLights = device.accessories.filter {
            !$0.isHomeAssistantProxy && $0.reachable && isLightingAccessory($0)
        }
        let directValues = directLights.filter { $0.powerState == true }.compactMap(\.brightness)
        let proxyValues = device.accessories.filter {
            $0.isHomeAssistantProxy && $0.reachable && isLightingAccessory($0)
        }.compactMap(\.brightness)
        let homeAssistantValues = device.homeAssistantDevice?.controls.compactMap { control -> Double? in
            guard control.domain == "light", control.available, control.state == "on" else { return nil }
            return control.brightness
        } ?? []
        let values = DeviceCardPresentation.authoritativeLightingValues(
            hasReachableIndependentAppleLight: !directLights.isEmpty,
            independentAppleValues: directValues,
            homeAssistantAvailable: device.homeAssistantDevice == nil
                ? nil
                : homeStore.homeAssistantPresentationSnapshotFresh && device.homeAssistantDevice?.available == true,
            homeAssistantValues: homeAssistantValues,
            homeAssistantProxyValues: proxyValues,
            requiresHomeAssistantHealth: device.requiresHomeAssistantHealth
        )
        guard !values.isEmpty else { return nil }
        return Int((values.reduce(0, +) / Double(values.count)).rounded())
    }

    private func isSensor(_ device: DisplayDevice) -> Bool {
        if !(device.homeAssistantDevice?.readings.isEmpty ?? true) { return true }

        let sensorServices: Set<String> = [
            HMServiceTypeTemperatureSensor,
            HMServiceTypeHumiditySensor,
            HMServiceTypeAirQualitySensor,
            HMServiceTypeCarbonMonoxideSensor,
            HMServiceTypeContactSensor,
            HMServiceTypeLeakSensor,
            HMServiceTypeMotionSensor,
            HMServiceTypeOccupancySensor,
            HMServiceTypeSmokeSensor,
        ]
        if device.accessories.contains(where: { !$0.services.filter(sensorServices.contains).isEmpty }) {
            return true
        }

        let details = deviceDetails(device)
        return ["smoke", "carbon monoxide", "gas", "leak", "water", "door", "contact", "temperature", "humidity", "moisture"]
            .contains { details.contains($0) }
    }

    private func isBridge(_ device: DisplayDevice) -> Bool {
        let details = (device.name + " " + device.accessories.map(\.category).joined(separator: " ")).lowercased()
        return details.contains("bridge")
    }

    private func cardPresentation(for device: DisplayDevice) -> DeviceCardPresentation {
        DeviceCardPresentation.resolve(
            isOffline: isOffline(device),
            isSensor: isSensor(device),
            isBridge: isBridge(device),
            hasActivePower: hasActivePower(device)
        )
    }

    private func isVisuallyEmphasized(_ device: DisplayDevice) -> Bool {
        cardPresentation(for: device) != .offline
    }

    private func cardBackground(for device: DisplayDevice) -> Color {
        let baseOpacity = colorScheme == .dark ? 0.07 : 0.055
        guard isVisuallyEmphasized(device) else {
            return Color.primary.opacity(baseOpacity)
        }
        if DeviceCardPresentation.shouldUseLightingColour(
            presentation: cardPresentation(for: device),
            hasActiveLight: !activeLightAccessories(in: device).isEmpty
        ) {
            if let lightingAccent = lightingAccent(for: device) {
                return lightingAccent.softenedCardColor(for: colorScheme)
                    .opacity(colorScheme == .dark ? 0.35 : 0.23)
            }
            return accent.opacity(colorScheme == .dark ? 0.14 : 0.11)
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.115 : 0.09)
    }

    private func isAppleHomeOnly(_ device: DisplayDevice) -> Bool {
        guard let homeAssistantDevice = device.homeAssistantDevice else { return false }
        return SourceProvenanceClassifier.isNativeAppleHomeDevice(
            name: homeAssistantDevice.name,
            manufacturer: homeAssistantDevice.manufacturer,
            model: homeAssistantDevice.model
        )
    }

    private func readingText(_ reading: HomeAssistantReading) -> String {
        if reading.kind == "air_quality" {
            return L10n.airQuality(reading.value)
        }
        if reading.kind == "pm25" {
            let unit = reading.unit.isEmpty ? "" : " \(reading.unit)"
            return "PM2.5 \(reading.value)\(unit)"
        }
        let unit = reading.unit == "%" ? "%" : " \(reading.unit)"
        return "\(reading.value)\(unit)"
    }

    /// Fresh HA readings are authoritative for a linked purifier. Apple Home
    /// air-quality characteristics remain a provider-local fallback, but stale
    /// HA values are never presented as a live pollution measurement.
    private func compactReadings(for device: DisplayDevice) -> [String] {
        if let homeAssistantDevice = device.homeAssistantDevice,
           LiveTelemetryAuthority.usesAuthoritativeProvider(
               snapshotFresh: homeStore.homeAssistantPresentationSnapshotFresh,
               deviceAvailable: homeAssistantDevice.available,
               hasValues: !homeAssistantDevice.readings.isEmpty
           ) {
            return homeAssistantDevice.readings.map(readingText)
        }
        // `displayDetails` intentionally keeps cached HA values for the
        // diagnostic sheet. The live card may only fall back to direct Apple
        // Home characteristics, otherwise stale pollution looks current.
        return device.accessories.flatMap(\.details).compactMap { detail in
            switch detail.deviceClass.lowercased() {
            case "air_quality": return L10n.airQuality(detail.state)
            case "pm25":
                let unit = detail.unit.isEmpty ? "" : " \(detail.unit)"
                return "PM2.5 \(detail.state)\(unit)"
            default: return nil
            }
        }
    }

    private func sortedDevices(_ devices: [DisplayDevice]) -> [DisplayDevice] {
        devices.sorted {
            let leftType = deviceTypeOrder($0)
            let rightType = deviceTypeOrder($1)
            if leftType != rightType { return leftType < rightType }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func deviceTypeOrder(_ device: DisplayDevice) -> Int {
        let details = deviceDetails(device)
        if details.contains("speaker") || details.contains("sonos") || details.contains("homepod") { return 0 }
        if hasService(device, HMServiceTypeOutlet) || hasService(device, HMServiceTypeSwitch) || details.contains("outlet") || details.contains("plug") || details.contains("switch") { return 1 }
        if hasService(device, HMServiceTypeLightbulb) || details.contains("light") || details.contains("hue") { return 2 }
        if hasService(device, HMServiceTypeAirPurifier) || device.homeAssistantDevice?.controls.contains(where: { $0.domain == "fan" }) == true { return 3 }
        if details.contains("curtain") || details.contains("window") || device.accessories.contains(where: { $0.hasCoverControl }) { return 3 }
        if details.contains("temperature") || details.contains("humidity") { return 4 }
        if details.contains("smoke") || details.contains("carbon monoxide") || details.contains("gas") || details.contains("leak") || details.contains("water") || details.contains("door") || details.contains("contact") { return 5 }
        return 6
    }

    private func displayCapabilities(for device: DisplayDevice) -> [String] {
        guard let homeAssistantDevice = device.homeAssistantDevice else { return [] }
        let isSpeaker = deviceTypeOrder(device) == 0
        let isCover = device.accessories.contains(where: { $0.hasCoverControl })
        return homeAssistantDevice.capabilities.filter { capability in
            let lowercasedCapability = capability.lowercased()
            return !(isSpeaker && lowercasedCapability.contains("microphone"))
                && !(isCover && lowercasedCapability.contains("temperature"))
        }
    }

    private func displayDetails(for device: DisplayDevice) -> [DeviceDetail] {
        let details = DeviceDetailReconciler.merge(
            authoritative: device.homeAssistantDevice?.details ?? [],
            fallback: device.accessories.flatMap(\.details)
        )
        guard device.accessories.contains(where: { $0.hasCoverControl }) else { return details }
        return details.filter {
            $0.deviceClass.localizedCaseInsensitiveCompare("temperature") != .orderedSame
        }
    }

    private func deviceDetails(_ device: DisplayDevice) -> String {
        let details = (device.homeAssistantDevice?.capabilities ?? [])
            + device.accessories.flatMap(\.services)
        return (device.name + " " + details.joined(separator: " ")).lowercased()
    }

    private func hasService(_ device: DisplayDevice, _ serviceType: String) -> Bool {
        device.accessories.contains { $0.services.contains(serviceType) }
    }

    @ViewBuilder
    private func sourceBadges(for device: DisplayDevice) -> some View {
        let hasAppleHome = !device.accessories.isEmpty || isAppleHomeOnly(device)
        let hasHomeAssistant = SourceProvenanceClassifier.hasHomeAssistantProvenance(
            hasLinkedDevice: device.homeAssistantDevice != nil,
            hasHomeAssistantProxyAccessory: device.accessories.contains(where: \.isHomeAssistantProxy),
            isNativeAppleHomeDevice: isAppleHomeOnly(device)
        )
        let hasHueBridge = device.accessories.contains(where: {
            AppleHomeBridgeProvider.isPhilipsHue(
                bridgeName: $0.bridge,
                bridgeManufacturer: $0.bridgeManufacturer,
                bridgeModel: $0.bridgeModel
            )
        })

        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                if hasAppleHome { sourceBadge("Apple Home", color: .blue) }
                if hasHomeAssistant { sourceBadge("Home Assistant", color: .orange) }
                if hasHueBridge { sourceBadge("Philips Hue Bridge", color: .purple) }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if hasAppleHome { sourceBadge("Apple Home", color: .blue) }
                    if hasHomeAssistant { sourceBadge("Home Assistant", color: .orange) }
                }
                if hasHueBridge {
                    sourceBadge("Philips Hue Bridge", color: .purple)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func compactSourceBadges(for device: DisplayDevice) -> some View {
        let hasAppleHome = !device.accessories.isEmpty || isAppleHomeOnly(device)
        let hasHomeAssistant = SourceProvenanceClassifier.hasHomeAssistantProvenance(
            hasLinkedDevice: device.homeAssistantDevice != nil,
            hasHomeAssistantProxyAccessory: device.accessories.contains(where: \.isHomeAssistantProxy),
            isNativeAppleHomeDevice: isAppleHomeOnly(device)
        )
        let hasHueBridge = device.accessories.contains(where: {
            AppleHomeBridgeProvider.isPhilipsHue(
                bridgeName: $0.bridge,
                bridgeManufacturer: $0.bridgeManufacturer,
                bridgeModel: $0.bridgeModel
            )
        })

        HStack(spacing: 5) {
            if hasAppleHome {
                compactSourceBadge("Apple Home", symbol: "homekit", color: .blue)
            }
            if hasHomeAssistant {
                compactSourceBadge("Home Assistant", symbol: "server.rack", color: .orange)
            }
            if hasHueBridge {
                compactSourceBadge("Philips Hue Bridge", symbol: "lightbulb.led.wide.fill", color: .purple)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func compactSourceBadge(_ title: String, symbol: String, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color.opacity(colorScheme == .dark ? 0.76 : 0.70))
            .frame(width: 23, height: 20)
            .background(color.opacity(colorScheme == .dark ? 0.10 : 0.075), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(color.opacity(colorScheme == .dark ? 0.16 : 0.12), lineWidth: 0.5)
            }
            .accessibilityLabel(title)
    }

    private func sourceBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(color.opacity(colorScheme == .dark ? 0.76 : 0.70))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(colorScheme == .dark ? 0.10 : 0.075), in: Capsule())
            .overlay {
                Capsule()
                    .stroke(color.opacity(colorScheme == .dark ? 0.16 : 0.12), lineWidth: 0.5)
            }
    }

    private func isInfrastructureDevice(_ device: HomeAssistantDevice) -> Bool {
        let name = device.name.lowercased()
        let capabilities = Set(device.capabilities.map { $0.lowercased() })
        return name.contains("iphone")
            || name.contains("kiosk mode")
            || capabilities.isSuperset(of: ["external ip", "download speed", "upload speed"])
            || DeviceCardPresentation.isHueRoomAggregate(
                manufacturer: device.manufacturer,
                model: device.model
            )
    }

    private func isInfrastructureAccessory(_ accessory: AccessorySnapshot) -> Bool {
        AppleHomeAccessoryVisibility.isInfrastructure(
            isBridgeCategory: accessory.category == HMAccessoryCategoryTypeBridge,
            name: accessory.name,
            bridgeName: accessory.bridge,
            manufacturer: accessory.manufacturer,
            model: accessory.model
        )
    }
}

/// Resolve secondary controls through the same source-authority contract as
/// the card toggle. An HA-exported HomeKit proxy is never an independent
/// fallback while the matching HA device exists, including while it is
/// unavailable.
fileprivate struct AppleAccessoryControlProjection {
    let accessory: AccessorySnapshot
    let mutationAllowed: Bool
}

fileprivate func appleAccessoryControlProjection(
    in device: ContentView.DisplayDevice,
    homeAssistantPresentationIsFresh: Bool,
    homeAssistantMutationsAreFresh: Bool,
    homeAssistantDomains: Set<String>,
    supports: (AccessorySnapshot) -> Bool
) -> AppleAccessoryControlProjection? {
    let direct = device.accessories.filter { supports($0) && !$0.isHomeAssistantProxy }
    let proxies = device.accessories.filter { supports($0) && $0.isHomeAssistantProxy }
    let controls = device.homeAssistantDevice?.controls.filter {
        homeAssistantDomains.contains($0.domain)
    } ?? []
    let homeAssistantControl = UnambiguousControlResolver.resolve(controls)
    let exactHomeAssistantControlAvailable = device.homeAssistantDevice?.available == true
        && homeAssistantControl?.available == true
    let projection = SecondaryAppleTransportProjection.resolve(
        reachableIndependentIDs: direct.filter(\.reachable).map(\.id),
        hasHomeAssistantDevice: device.homeAssistantDevice != nil,
        homeAssistantHealthRequired: device.requiresHomeAssistantHealth,
        homeAssistantPresentationAvailable: homeAssistantPresentationIsFresh
            && exactHomeAssistantControlAvailable,
        homeAssistantMutationAvailable: homeAssistantMutationsAreFresh
            && exactHomeAssistantControlAvailable,
        reachableProxyIDs: proxies.filter(\.reachable).map(\.id)
    )
    guard let projection,
          let accessory = device.accessories.first(where: { $0.id == projection.accessoryID }) else {
        return nil
    }
    return AppleAccessoryControlProjection(
        accessory: accessory,
        mutationAllowed: projection.mutationAllowed
    )
}

private struct DeviceDetailsSheet: View {
    @EnvironmentObject private var homeStore: HomeStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage("themePreference") private var themePreference = AppTheme.system.rawValue

    let device: ContentView.DisplayDevice
    let homeID: String?
    let capabilities: [String]
    let details: [DeviceDetail]
    let onClose: () -> Void
    @State private var isManaging = false

    private var isCompact: Bool {
        horizontalSizeClass == .compact
    }

    private var lightProjection: AppleAccessoryControlProjection? {
        appleAccessoryControlProjection(
            in: device,
            homeAssistantPresentationIsFresh: homeStore.homeAssistantPresentationSnapshotFresh,
            homeAssistantMutationsAreFresh: homeStore.homeAssistantControlSnapshotFresh,
            homeAssistantDomains: ["light"],
            supports: {
                $0.hasBrightnessControl || $0.hasColorControl || $0.hasColorTemperatureControl
            }
        )
    }

    private var fanControl: HomeAssistantControl? {
        let controls = device.homeAssistantDevice?.controls.filter { $0.domain == "fan" } ?? []
        guard let control = UnambiguousControlResolver.resolve(controls),
              control.percentage != nil || !(control.presetModes ?? []).isEmpty else { return nil }
        return control
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    Text(device.name)
                        .font(.title2.weight(.semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    if !isManaging {
                        Button(L10n.editDevice) {
                            isManaging = true
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: isCompact ? 44 : 0)
                        .accessibilityLabel(L10n.manageDevice)
                    }
                }

                if let lightProjection, let homeID {
                    LightControls(
                        accessory: lightProjection.accessory,
                        homeID: homeID,
                        mutationAllowed: lightProjection.mutationAllowed
                    )
                    .id("apple-light-details:\(lightProjection.accessory.id)")
                }

                if let fanControl {
                    HomeAssistantFanControls(
                        control: fanControl,
                        available: homeStore.homeAssistantControlSnapshotFresh
                            && device.homeAssistantDevice?.available == true
                            && fanControl.available
                    )
                    .id("ha-fan-details:\(fanControl.entityID)")
                }

                if !details.isEmpty || !capabilities.isEmpty {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(details, id: \.self) { detail in
                            HStack(spacing: 10) {
                                Image(systemName: "info.circle")
                                    .foregroundStyle(.secondary)
                                Text(detail.name)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 12)
                                Text(detailStateText(detail))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        ForEach(capabilities, id: \.self) { capability in
                            if !details.contains(where: { $0.name == capability }) {
                                HStack(spacing: 10) {
                                    Image(systemName: "info.circle")
                                        .foregroundStyle(.secondary)
                                    Text(capability)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: isCompact ? nil : 150)
                }

                if isManaging {
                    DeviceManagementPanel(
                        device: device,
                        homeID: homeID,
                        onComplete: { isManaging = false }
                    )
                }

                HStack {
                    Spacer()
                    Button(L10n.close) {
                        onClose()
                    }
                    .keyboardShortcut(.defaultAction)
                    .frame(minWidth: isCompact ? 64 : 0, minHeight: isCompact ? 44 : 0)
                }
            }
            .padding(20)
        }
        .scrollDisabled(!isCompact && !isManaging && details.count <= 4)
        .frame(maxWidth: CGFloat(AdaptivePresentation.deviceDetailsModalWidth))
        .fixedSize(horizontal: false, vertical: !isCompact)
        .preferredColorScheme(AppTheme(rawValue: themePreference)?.colorScheme)
    }

    private struct HomeAssistantFanControls: View {
        @EnvironmentObject private var homeStore: HomeStore
        @EnvironmentObject private var controlState: ControlState
        @AppStorage("accentColor") private var accentColor = AppAccent.orange.rawValue

        let control: HomeAssistantControl
        let available: Bool
        @State private var draftPercentage = 0.0
        @State private var draftMode = "manual"
        @State private var isEditingPercentage = false
        @State private var commandGeneration = 0

        private var accent: Color {
            AppAccent(rawValue: accentColor)?.color ?? .orange
        }

        private var isPending: Bool {
            controlState.pendingHomeAssistantEntityIDs.contains(control.entityID)
        }

        private var percentageStep: Double {
            let step = control.percentageStep ?? 1
            return step.isFinite && step > 0 && step <= 100 ? step : 1
        }

        private var modes: [String] {
            ["manual"] + (control.presetModes ?? []).filter {
                $0.localizedCaseInsensitiveCompare("manual") != .orderedSame
            }
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                if modes.count > 1 {
                    HStack(spacing: 12) {
                        Text(L10n.fanMode)
                        Spacer(minLength: 12)
                        Picker(L10n.fanMode, selection: Binding(
                            get: { draftMode },
                            set: applyMode
                        )) {
                            ForEach(modes, id: \.self) { mode in
                                Text(L10n.fanModeName(mode)).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .disabled(!available || isPending)
                    }
                }

                if control.percentage != nil {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L10n.fanSpeed)
                            Spacer()
                            Text("\(Int(draftPercentage.rounded()))%")
                                .font(.body.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(
                            value: $draftPercentage,
                            in: 0...100,
                            step: percentageStep,
                            onEditingChanged: { editing in
                                isEditingPercentage = editing
                                guard !editing else { return }
                                applyPercentage()
                            }
                        )
                        .tint(accent)
                        .disabled(!available || isPending)
                    }
                }
            }
            .onAppear(perform: syncFromControl)
            .onChange(of: control) { _, _ in syncFromControl() }
        }

        private func applyMode(_ requestedMode: String) {
            guard available, !isPending, modes.contains(requestedMode) else { return }
            let previousMode = draftMode
            draftMode = requestedMode
            commandGeneration += 1
            let generation = commandGeneration
            let completion: (Bool) -> Void = { succeeded in
                guard generation == commandGeneration else { return }
                if !succeeded { draftMode = previousMode }
            }
            if requestedMode == "manual" {
                let manualPercentage = max(draftPercentage, percentageStep)
                draftPercentage = manualPercentage
                homeStore.setHomeAssistantFanPercentage(
                    control,
                    value: manualPercentage,
                    completion: completion
                )
            } else {
                homeStore.setHomeAssistantFanPreset(
                    control,
                    value: requestedMode,
                    completion: completion
                )
            }
        }

        private func applyPercentage() {
            guard available, !isPending else {
                draftPercentage = control.percentage ?? draftPercentage
                return
            }
            let previousPercentage = control.percentage ?? draftPercentage
            let requestedPercentage = draftPercentage
            commandGeneration += 1
            let generation = commandGeneration
            draftMode = "manual"
            homeStore.setHomeAssistantFanPercentage(
                control,
                value: requestedPercentage
            ) { succeeded in
                guard generation == commandGeneration else { return }
                if !succeeded { draftPercentage = previousPercentage }
            }
        }

        private func syncFromControl() {
            if !isEditingPercentage { draftPercentage = control.percentage ?? draftPercentage }
            draftMode = control.presetMode ?? "manual"
        }
    }

    private struct LightControls: View {
        @EnvironmentObject private var homeStore: HomeStore
        @EnvironmentObject private var controlState: ControlState

        let accessory: AccessorySnapshot
        let homeID: String
        let mutationAllowed: Bool
        @State private var brightness: Double = 100
        @State private var colorTemperature: Double = 250
        @State private var hue: Double = 0
        @State private var saturation: Double = 0
        @State private var isEditingBrightness = false
        @State private var isEditingColour = false
        @State private var isEditingSaturation = false
        @State private var isEditingTemperature = false

        private var isPending: Bool {
            controlState.pendingAccessoryIDs.contains(accessory.id)
        }

        private var colorTemperatureRange: ClosedRange<Double> {
            let minimum = accessory.colorTemperatureMinimum ?? 50
            let maximum = accessory.colorTemperatureMaximum ?? 500
            return minimum < maximum ? minimum...maximum : 50...500
        }

        /// HomeKit exposes colour temperature in mired, where a larger value
        /// means fewer kelvins. Reverse only the UI binding so the slider still
        /// follows the familiar warm-to-cool, low-to-high Kelvin direction.
        private var visualColorTemperature: Binding<Double> {
            let range = colorTemperatureRange
            return Binding(
                get: { range.lowerBound + range.upperBound - colorTemperature },
                set: { colorTemperature = range.lowerBound + range.upperBound - $0 }
            )
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                if accessory.hasBrightnessControl {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L10n.brightness)
                            Spacer()
                            Text("\(Int(brightness.rounded()))%")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $brightness, in: 0...100, onEditingChanged: { editing in
                            isEditingBrightness = editing
                            if !editing {
                                homeStore.setBrightness(accessoryID: accessory.id, inHomeID: homeID, value: brightness)
                            }
                        })
                        .disabled(!accessory.reachable || !mutationAllowed || isPending)
                    }
                }

                if accessory.hasColorControl {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L10n.colour)
                            Spacer()
                            Circle()
                                .fill(Color(hue: hue, saturation: saturation, brightness: max(brightness / 100, 0.18)))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().stroke(.white.opacity(0.65), lineWidth: 1))
                        }

                        HueSaturationWheel(
                            hue: $hue,
                            saturation: $saturation,
                            onEditingChanged: { isEditingColour = $0 },
                            onCommit: {
                                homeStore.setColor(
                                    accessoryID: accessory.id,
                                    inHomeID: homeID,
                                    hue: hue * 360,
                                    saturation: saturation * 100
                                )
                            }
                        )
                        .frame(width: 174, height: 174)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(L10n.colour)
                        .disabled(!accessory.reachable || !mutationAllowed || isPending)

                        HStack(spacing: 10) {
                            Text(L10n.saturation)
                                .foregroundStyle(.secondary)
                            Slider(value: $saturation, in: 0...1, onEditingChanged: { editing in
                                isEditingSaturation = editing
                                if !editing {
                                    homeStore.setSaturation(
                                        accessoryID: accessory.id,
                                        inHomeID: homeID,
                                        value: saturation * 100
                                    )
                                }
                            })
                            .disabled(!accessory.reachable || !mutationAllowed || isPending)
                        }
                    }
                }

                if accessory.hasColorTemperatureControl {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L10n.colourTemperature)
                            Spacer()
                            Text("\(Int((1_000_000 / max(colorTemperature, 1)).rounded())) K")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: visualColorTemperature, in: colorTemperatureRange, onEditingChanged: { editing in
                            isEditingTemperature = editing
                            if !editing {
                                homeStore.setColorTemperature(accessoryID: accessory.id, inHomeID: homeID, value: colorTemperature)
                            }
                        })
                        .disabled(!accessory.reachable || !mutationAllowed || isPending)
                    }
                }
            }
            .onAppear(perform: syncFromAccessory)
            .onChange(of: accessory) { _, _ in syncFromAccessory() }
        }

        private func syncFromAccessory() {
            if !isEditingBrightness { brightness = accessory.brightness ?? brightness }
            if !isEditingTemperature { colorTemperature = accessory.colorTemperature ?? colorTemperature }
            if !isEditingColour && !isEditingSaturation {
                if let hue = accessory.hue { self.hue = hue / 360 }
                if let saturation = accessory.saturation { self.saturation = saturation / 100 }
            }
        }

        private struct HueSaturationWheel: View {
            @Binding var hue: Double
            @Binding var saturation: Double
            let onEditingChanged: (Bool) -> Void
            let onCommit: () -> Void

            var body: some View {
                GeometryReader { geometry in
                    let diameter = min(geometry.size.width, geometry.size.height)
                    let radius = diameter / 2
                    let markerRadius = radius * saturation
                    let angle = hue * 2 * Double.pi
                    let markerX = radius + cos(angle) * markerRadius
                    let markerY = radius + sin(angle) * markerRadius

                    ZStack {
                        Circle()
                            .fill(
                                AngularGradient(
                                    colors: [.red, .yellow, .green, .cyan, .blue, .purple, .pink, .red],
                                    center: .center
                                )
                            )
                        Circle()
                            .fill(
                                RadialGradient(
                                    gradient: Gradient(stops: [
                                        .init(color: .white, location: 0),
                                        .init(color: .white.opacity(0.76), location: 0.10),
                                        .init(color: .white.opacity(0.24), location: 0.24),
                                        .init(color: .clear, location: 0.46),
                                    ]),
                                    center: .center,
                                    startRadius: 0,
                                    endRadius: radius
                                )
                            )
                        Circle()
                            .stroke(.white.opacity(0.28), lineWidth: 1)
                        Circle()
                            .fill(Color(hue: hue, saturation: saturation, brightness: 1))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().stroke(.white, lineWidth: 3))
                            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                            .position(x: markerX, y: markerY)
                    }
                    .contentShape(Circle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                onEditingChanged(true)
                                setColour(at: value.location, radius: radius)
                            }
                            .onEnded { value in
                                setColour(at: value.location, radius: radius)
                                onEditingChanged(false)
                                onCommit()
                            }
                    )
                }
            }

            private func setColour(at point: CGPoint, radius: CGFloat) {
                let x = point.x - radius
                let y = point.y - radius
                let distance = min(sqrt(x * x + y * y), radius)
                saturation = Double(distance / radius)
                hue = (Double(atan2(y, x)) / (2 * Double.pi) + 1).truncatingRemainder(dividingBy: 1)
            }
        }
    }

    private func detailStateText(_ detail: DeviceDetail) -> String {
        let state = detail.state.lowercased()
        guard state != "unknown", state != "unavailable" else { return L10n.unavailable }
        switch detail.deviceClass.lowercased() {
        case "air_quality": return L10n.airQualityValue(detail.state)
        case "smoke": return state == "off" ? L10n.noSmokeDetected : L10n.smokeDetected
        case "carbon_monoxide": return state == "off" ? L10n.noCarbonMonoxideDetected : L10n.carbonMonoxideDetected
        case "gas": return state == "off" ? L10n.noGasDetected : L10n.gasDetected
        case "moisture", "water": return state == "off" ? L10n.noLeakDetected : L10n.leakDetected
        case "tamper": return state == "off" ? L10n.tamperNormal : L10n.tamperDetected
        case "door", "window", "opening", "contact": return state == "off" ? L10n.closed : L10n.open
        case "motion", "occupancy": return state == "off" ? L10n.noMotionDetected : L10n.motionDetected
        case "battery":
            if detail.unit.isEmpty { return state == "off" ? L10n.batteryNormal : L10n.batteryLow }
        default: break
        }
        if state == "on" { return L10n.powerOn }
        if state == "off" { return L10n.powerOff }
        return detail.unit.isEmpty ? detail.state : "\(detail.state) \(detail.unit)"
    }
}

/// A card's linked source identifiers are fixed when it is presented.  Actions
/// apply only to those concrete targets; they never rediscover a target from a
/// display name while a user is editing it.
private struct DeviceManagementPanel: View {
    @EnvironmentObject private var homeStore: HomeStore

    let device: ContentView.DisplayDevice
    let homeID: String?
    let onComplete: () -> Void

    @State private var name: String
    @State private var appleRoomID = ""
    @State private var homeAssistantAreaID = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var isConfirmingAppleRemoval = false

    /// A multi-source card is intentionally not transactional: Apple Home and
    /// HA have independent APIs and either may reject a mutation. Preserve the
    /// result per stable source so the panel can report a partial completion
    /// honestly and the user can retry only the failed action.
    private struct SourceAction {
        let key: String
        let source: String
        let alreadySatisfied: Bool
        let start: (@escaping (Result<Void, Error>) -> Void) -> Void

        init(
            key: String,
            source: String,
            alreadySatisfied: Bool = false,
            start: @escaping (@escaping (Result<Void, Error>) -> Void) -> Void
        ) {
            self.key = key
            self.source = source
            self.alreadySatisfied = alreadySatisfied
            self.start = start
        }
    }

    init(device: ContentView.DisplayDevice, homeID: String?, onComplete: @escaping () -> Void) {
        self.device = device
        self.homeID = homeID
        self.onComplete = onComplete
        _name = State(initialValue: device.name)
    }

    private var appleHome: HomeSnapshot? {
        guard let homeID else { return nil }
        return homeStore.homes.first(where: { $0.id == homeID })
    }

    private var hasAppleTarget: Bool {
        appleHome != nil && !device.accessories.isEmpty
    }

    private var hasHomeAssistantTarget: Bool {
        device.homeAssistantDevice != nil
    }

    private var canRename: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (hasAppleTarget || hasHomeAssistantTarget)
    }

    private var hasSharedPendingMutation: Bool {
        homeStore.isManagementMutationPending(
            appleAccessoryIDs: device.accessories.map(\.id),
            homeAssistantDeviceID: device.homeAssistantDevice?.id
        )
    }

    private var interactionDisabled: Bool { isWorking || hasSharedPendingMutation }

    private var homeAssistantMutationDisabled: Bool {
        hasHomeAssistantTarget && !homeStore.homeAssistantControlSnapshotFresh
    }

    private var currentAppleRoomName: String {
        device.accessories.compactMap(\.room).first ?? L10n.unassignedRoom
    }

    private var currentHomeAssistantAreaName: String {
        device.homeAssistantDevice?.area ?? L10n.unassignedRoom
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider()
            Text(L10n.manageDevice)
                .font(.headline)

            TextField(L10n.deviceName, text: $name)
                .textFieldStyle(.roundedBorder)

            HStack {
                Button(L10n.save, action: rename)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canRename || interactionDisabled || homeAssistantMutationDisabled)
                if interactionDisabled { ProgressView().controlSize(.small) }
                Spacer()
            }

            if let appleHome, hasAppleTarget {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Text(L10n.appleHomeRoom)
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 12)
                        Picker("", selection: $appleRoomID) {
                            Text(currentAppleRoomName).tag("")
                            ForEach(appleHome.rooms) { room in
                                Text(room.name).tag(room.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                    if !appleRoomID.isEmpty {
                        Button {
                            moveAppleAccessories(to: appleRoomID)
                        } label: {
                            Label(L10n.move, systemImage: "arrow.right.circle")
                        }
                        .buttonStyle(.bordered)
                        .disabled(interactionDisabled)
                    }
                }
            }

            if homeAssistantMutationDisabled {
                Text(L10n.homeAssistantDataStale)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if hasHomeAssistantTarget {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Text(L10n.homeAssistantArea)
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 12)
                        Picker("", selection: $homeAssistantAreaID) {
                            Text(currentHomeAssistantAreaName).tag("")
                            ForEach(homeStore.homeAssistantAreas) { area in
                                Text(area.name).tag(area.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                    if !homeAssistantAreaID.isEmpty {
                        Button {
                            moveHomeAssistantDevice(to: homeAssistantAreaID)
                        } label: {
                            Label(L10n.move, systemImage: "arrow.right.circle")
                        }
                        .buttonStyle(.bordered)
                        .disabled(interactionDisabled || homeAssistantMutationDisabled)
                    }
                }
            }

            if hasHomeAssistantTarget {
                Text(L10n.homeAssistantRemovalNotice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if hasAppleTarget {
                Button(L10n.removeFromAppleHome, role: .destructive) {
                    isConfirmingAppleRemoval = true
                }
                .buttonStyle(.bordered)
                .disabled(interactionDisabled)
                .alert(L10n.removeAccessoryTitle, isPresented: $isConfirmingAppleRemoval) {
                    Button(L10n.cancel, role: .cancel) {}
                    Button(L10n.delete, role: .destructive, action: removeAppleAccessories)
                } message: {
                    Text(L10n.removeAccessoryMessage)
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear(perform: restoreRetryDrafts)
    }

    private func candidateRetryScope(_ kind: DeviceManagementRetryScope.Kind) -> DeviceManagementRetryScope {
        DeviceManagementRetryScope(
            kind: kind,
            homeID: homeID,
            appleAccessoryIDs: device.accessories.map(\.id),
            homeAssistantDeviceID: device.homeAssistantDevice?.id
        )
    }

    private func retryScope(_ kind: DeviceManagementRetryScope.Kind) -> DeviceManagementRetryScope {
        let candidate = candidateRetryScope(kind)
        return homeStore.resumableDeviceManagementRetryScope(matching: candidate) ?? candidate
    }

    private func operationScope(
        _ kind: DeviceManagementRetryScope.Kind,
        draft: DeviceManagementRetryDraft
    ) -> DeviceManagementRetryScope {
        let candidate = candidateRetryScope(kind)
        guard let resumed = homeStore.resumableDeviceManagementRetryScope(matching: candidate),
              let plan = homeStore.deviceManagementRetryPlan(for: resumed) else { return candidate }
        if plan.draft == draft { return resumed }
        homeStore.cancelDeviceManagementRetry(resumed)
        return candidate
    }

    private func restoreRetryDrafts() {
        if let plan = homeStore.deviceManagementRetryPlan(for: retryScope(.rename)),
           case .name(let desiredName) = plan.draft {
            name = desiredName
        }
        if let plan = homeStore.deviceManagementRetryPlan(for: retryScope(.moveAppleHome)),
           case .destinationID(let roomID) = plan.draft,
           appleHome?.rooms.contains(where: { $0.id == roomID }) == true {
            appleRoomID = roomID
        }
        if let plan = homeStore.deviceManagementRetryPlan(for: retryScope(.moveHomeAssistant)),
           case .destinationID(let areaID) = plan.draft,
           homeStore.homeAssistantAreas.contains(where: { $0.id == areaID }) {
            homeAssistantAreaID = areaID
        }
    }

    private func rename() {
        var actions: [SourceAction] = []
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if hasAppleTarget, let homeID {
            for accessory in device.accessories {
                actions.append(.init(
                    key: "rename:apple:\(accessory.id):\(cleanName)",
                    source: L10n.appleHome,
                    alreadySatisfied: accessory.name == cleanName
                ) { completion in
                    homeStore.renameAccessory(accessoryID: accessory.id, name: cleanName, inHomeID: homeID, refreshOnSuccess: false) { response in
                        if let error = response["error"] as? String {
                            completion(.failure(DeviceManagementError(message: error)))
                        } else {
                            completion(.success(()))
                        }
                    }
                })
            }
        }
        if let homeAssistantDevice = device.homeAssistantDevice {
            actions.append(.init(
                key: "rename:ha:\(homeAssistantDevice.id):\(cleanName)",
                source: L10n.homeAssistant,
                alreadySatisfied: homeAssistantDevice.name == cleanName
            ) { completion in
                homeStore.renameHomeAssistantDevice(
                    deviceID: homeAssistantDevice.id,
                    name: cleanName,
                    refreshOnSuccess: false,
                    completion: completion
                )
            })
        }
        let draft = DeviceManagementRetryDraft.name(cleanName)
        perform(actions, scope: operationScope(.rename, draft: draft), draft: draft)
    }

    private func moveAppleAccessories(to roomID: String) {
        guard let homeID else { return }
        let draft = DeviceManagementRetryDraft.destinationID(roomID)
        perform(device.accessories.map { accessory in
            .init(
                key: "move:apple:\(accessory.id):\(roomID)",
                source: L10n.appleHome,
                alreadySatisfied: accessory.roomID == roomID
            ) { completion in
                homeStore.assignAccessory(accessoryID: accessory.id, toRoomID: roomID, inHomeID: homeID, refreshOnSuccess: false) { response in
                    if let error = response["error"] as? String {
                        completion(.failure(DeviceManagementError(message: error)))
                    } else {
                        completion(.success(()))
                    }
                }
            }
        }, scope: operationScope(.moveAppleHome, draft: draft), draft: draft)
    }

    private func moveHomeAssistantDevice(to areaID: String) {
        guard let homeAssistantDevice = device.homeAssistantDevice else { return }
        let draft = DeviceManagementRetryDraft.destinationID(areaID)
        perform([.init(
            key: "move:ha:\(homeAssistantDevice.id):\(areaID)",
            source: L10n.homeAssistant,
            alreadySatisfied: homeAssistantDevice.areaID == areaID
        ) { completion in
            homeStore.assignHomeAssistantDevice(
                deviceID: homeAssistantDevice.id,
                toAreaID: areaID,
                refreshOnSuccess: false,
                completion: completion
            )
        }], scope: operationScope(.moveHomeAssistant, draft: draft), draft: draft)
    }

    private func removeAppleAccessories() {
        guard let homeID else { return }
        perform(device.accessories.map { accessory in
            .init(key: "remove:apple:\(accessory.id)", source: L10n.appleHome) { completion in
                homeStore.removeAccessory(accessoryID: accessory.id, inHomeID: homeID, refreshOnSuccess: false, completion: completion)
            }
        }, scope: operationScope(.removeAppleHome, draft: .none), draft: .none)
    }

    private func perform(
        _ actions: [SourceAction],
        scope: DeviceManagementRetryScope,
        draft: DeviceManagementRetryDraft
    ) {
        guard let attempt = homeStore.beginDeviceManagementRetry(
            scope: scope,
            actionKeys: actions.map(\.key),
            draft: draft
        ) else {
            errorMessage = L10n.operationInProgress
            return
        }
        let pendingKeys = Set(attempt.pendingKeys)
        let pendingActions = actions.filter { pendingKeys.contains($0.key) }
        guard !pendingActions.isEmpty else {
            _ = homeStore.finishDeviceManagementRetry(
                scope: scope,
                attempt: attempt,
                succeededKeys: [],
                failedKeys: []
            )
            onComplete()
            return
        }
        isWorking = true
        errorMessage = nil
        let group = DispatchGroup()
        let lock = NSLock()
        var results: [(key: String, source: String, error: Error?)] = []
        for action in pendingActions {
            if action.alreadySatisfied {
                results.append((action.key, action.source, nil))
                continue
            }
            group.enter()
            action.start { result in
                lock.lock()
                switch result {
                case .success:
                    results.append((action.key, action.source, nil))
                case .failure(let error):
                    results.append((action.key, action.source, error))
                }
                lock.unlock()
                group.leave()
            }
        }
        group.notify(queue: .main) {
            isWorking = false
            lock.lock()
            let settledResults = results
            lock.unlock()
            let succeededKeys = settledResults.filter { $0.error == nil }.map(\.key)
            let failedKeys = settledResults.filter { $0.error != nil }.map(\.key)
            guard homeStore.finishDeviceManagementRetry(
                scope: scope,
                attempt: attempt,
                succeededKeys: succeededKeys,
                failedKeys: failedKeys
            ) else { return }
            // Regardless of success count, a confirmed partial mutation must
            // immediately reconcile card state. This is one refresh for the
            // whole logical edit, never one refresh per source.
            homeStore.refresh()
            let failed = settledResults.compactMap { result -> String? in
                guard let error = result.error else { return nil }
                return "\(result.source): \(error.localizedDescription)"
            }
            if failed.isEmpty {
                onComplete()
            } else {
                let succeeded = settledResults
                    .filter { $0.error == nil }
                    .map { $0.source }
                    .removingDuplicates()
                    .joined(separator: ", ")
                errorMessage = L10n.partialChangeResult(
                    succeeded: succeeded.isEmpty ? "-" : succeeded,
                    failed: failed.removingDuplicates().joined(separator: "; ")
                )
            }
        }
    }

}

private extension Array where Element == String {
    func removingDuplicates() -> [String] {
        var seen = Set<String>()
        return filter { seen.insert($0).inserted }
    }
}

private struct DeviceManagementError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private struct SettingsView: View {
    @AppStorage("showSourceBadges") private var showSourceBadges = true
    @AppStorage("themePreference") private var themePreference = AppTheme.system.rawValue
    @AppStorage("accentColor") private var accentColor = AppAccent.orange.rawValue
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ObservedObject var homeStore: HomeStore
    let onOpenConnectionSetup: (IntegrationProvider?) -> Void
    let onClose: () -> Void

    private var isCompact: Bool {
        horizontalSizeClass == .compact
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(L10n.settings)
                    .font(.title2.weight(.semibold))

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.theme)
                        .font(.subheadline.weight(.medium))

                    Picker(L10n.theme, selection: $themePreference) {
                        ForEach(AppTheme.allCases) { theme in
                            Text(L10n.themeName(theme))
                                .tag(theme.rawValue)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.accentColor)
                        .font(.subheadline.weight(.medium))

                    HStack(spacing: 12) {
                        ForEach(AppAccent.allCases) { accent in
                            Button {
                                accentColor = accent.rawValue
                            } label: {
                                Circle()
                                    .fill(accent.color)
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if accentColor == accent.rawValue {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .overlay {
                                        Circle()
                                            .stroke(.primary.opacity(accentColor == accent.rawValue ? 0.7 : 0.18), lineWidth: 2)
                                    }
                                    .frame(width: isCompact ? 44 : 28, height: isCompact ? 44 : 28)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.accentName(accent))
                            .accessibilityAddTraits(accentColor == accent.rawValue ? .isSelected : [])
                        }
                    }
                }

                Toggle(L10n.showSourceBadges, isOn: $showSourceBadges)
                    .toggleStyle(.switch)

                Text(L10n.sourceBadgesDescription)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Divider().opacity(0.45)

                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.integrations)
                        .font(.headline)

                    integrationRow(
                        provider: .appleHome,
                        title: "Apple Home",
                        symbol: "homekit",
                        status: appleHomeStatus,
                        detail: appleHomeDetail
                    )
                    integrationRow(
                        provider: .homeAssistant,
                        title: "Home Assistant",
                        symbol: "server.rack",
                        status: homeAssistantStatus,
                        detail: homeAssistantDetail
                    )
                    integrationRow(
                        provider: .philipsHue,
                        title: "Philips Hue",
                        symbol: "lightbulb.led.wide.fill",
                        status: hueStatus,
                        detail: hueDetail
                    )

                    CredentialTransferPanel(homeStore: homeStore, isCompact: isCompact)
                }

                if homeStore.homeAssistantConfiguredEndpoint != nil {
                    homeKitAlertsSection
                }

                Button {
                    onOpenConnectionSetup(nil)
                } label: {
                    Label(L10n.setupConnectionsTitle, systemImage: "point.3.connected.trianglepath.dotted")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                HStack {
                    Spacer()
                    Button(L10n.close) {
                        onClose()
                    }
                    .keyboardShortcut(.defaultAction)
                    .frame(minWidth: isCompact ? 64 : 0, minHeight: isCompact ? 44 : 0)
                }
            }
            .padding(20)
        }
        .frame(maxWidth: CGFloat(AdaptivePresentation.settingsModalWidth))
        .frame(maxHeight: 720)
        .preferredColorScheme(AppTheme(rawValue: themePreference)?.colorScheme)
    }

    private var appleHomeStatus: IntegrationConnectionStatus {
        IntegrationConnectionStatusResolver.appleHome(
            connectionEnabled: homeStore.appleHomeConnectionEnabled,
            authorizationDetermined: homeStore.appleHomeAuthorizationDetermined,
            authorized: homeStore.appleHomeAuthorized
        )
    }

    private var homeAssistantStatus: IntegrationConnectionStatus {
        IntegrationConnectionStatusResolver.homeAssistant(
            hasConfiguration: homeStore.homeAssistantConfiguredEndpoint != nil,
            verified: homeStore.homeAssistantConnectionVerified,
            configurationInProgress: homeStore.homeAssistantConfigurationInProgress
        )
    }

    private var hueStatus: IntegrationConnectionStatus {
        IntegrationConnectionStatusResolver.philipsHue(
            phase: hueConnectionPhase,
            hasStoredConfiguration: homeStore.hueBridgeHasStoredConfiguration
        )
    }

    private var hueConnectionPhase: HueIntegrationConnectionPhase {
        switch homeStore.hueBridgeConnectionState {
        case .notConnected: .notConnected
        case .discovering, .retrying, .needsLinkButton: .connecting
        case .ready: .ready
        case .stale: .stale
        case .failed: .failed
        }
    }

    private var appleHomeDetail: String {
        switch appleHomeStatus {
        case .connected: L10n.setupAppleHomeConnectedDescription
        case .connecting: L10n.setupWaitingForPermission
        case .permissionDenied: L10n.homeAccessDeniedDescription
        case .configuredUnavailable: L10n.integrationConfiguredUnavailable
        case .notConnected: L10n.integrationAvailableToConnect
        }
    }

    private var homeAssistantDetail: String {
        switch homeAssistantStatus {
        case .connected:
            homeStore.homeAssistantConfiguredEndpoint ?? L10n.setupConnectionVerified
        case .connecting: L10n.setupConnecting
        case .configuredUnavailable: L10n.integrationConfiguredUnavailable
        case .permissionDenied: L10n.setupConnectionFailed
        case .notConnected: L10n.integrationAvailableToConnect
        }
    }

    private var hueDetail: String {
        switch hueStatus {
        case .connected: L10n.hueDirectReady
        case .connecting: L10n.setupConnecting
        case .configuredUnavailable: L10n.integrationConfiguredUnavailable
        case .permissionDenied: L10n.setupConnectionFailed
        case .notConnected: L10n.integrationAvailableToConnect
        }
    }

    private var homeKitAlertsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.homeKitAlertsTitle, systemImage: "sensor.tag.radiowaves.forward.fill")
                .font(.headline)
            Text(L10n.homeKitAlertsDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            switch homeStore.homeKitAlertSetupState {
            case .idle:
                EmptyView()
            case .configuring:
                Label(L10n.homeKitAlertsConfiguring, systemImage: "clock.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            case .ready(let report):
                Label(
                    L10n.homeKitAlertsReady(
                        alerts: report.alertEntityCount,
                        added: report.addedEntityCount
                    ),
                    systemImage: "checkmark.circle.fill"
                )
                .font(.subheadline)
                .foregroundStyle(.green)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.red.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(L10n.homeKitAlertsConfigure) {
                homeStore.configureAppleHomeAlerts()
            }
            .buttonStyle(.borderedProminent)
            .disabled(
                !homeStore.homeAssistantConnectionVerified
                    || homeStore.homeKitAlertSetupState == .configuring
            )

            Text(L10n.homeKitAlertsPhoneStep)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private func integrationRow(
        provider: IntegrationProvider,
        title: String,
        symbol: String,
        status: IntegrationConnectionStatus,
        detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(statusColour(status))
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(title).font(.headline)
                    Circle()
                        .fill(statusColour(status))
                        .frame(width: 7, height: 7)
                }
                Text(statusTitle(status))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(statusColour(status))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button(actionTitle(status)) {
                onOpenConnectionSetup(provider)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func statusTitle(_ status: IntegrationConnectionStatus) -> String {
        switch status {
        case .connected: L10n.setupConnected
        case .connecting: L10n.setupConnecting
        case .configuredUnavailable: L10n.setupSavedNotVerified
        case .permissionDenied: L10n.setupAppleHomeDenied
        case .notConnected: L10n.setupNotConnected
        }
    }

    private func statusColour(_ status: IntegrationConnectionStatus) -> Color {
        switch status {
        case .connected: .green
        case .connecting: Color.accentColor
        case .configuredUnavailable: .orange
        case .permissionDenied: Color.red.opacity(0.8)
        case .notConnected: .secondary
        }
    }

    private func actionTitle(_ status: IntegrationConnectionStatus) -> String {
        switch status {
        case .connected: L10n.manage
        case .configuredUnavailable: L10n.reconnect
        case .connecting: L10n.openAction
        case .permissionDenied, .notConnected: L10n.connect
        }
    }
}

private extension SceneAccent {
    func color(for colorScheme: ColorScheme) -> Color {
        let adjusted = adjustedForTheme(isDark: colorScheme == .dark)
        return Color(hue: adjusted.hue, saturation: adjusted.saturation, brightness: adjusted.brightness)
    }

    /// A device card should echo the lamp without becoming a saturated colour
    /// swatch. Preserve hue, lower saturation and clamp luminance for readable
    /// text in both themes.
    func softenedCardColor(for colorScheme: ColorScheme) -> Color {
        Color(
            hue: hue,
            saturation: min(max(saturation * 0.58, 0.16), 0.62),
            brightness: colorScheme == .dark
                ? min(max(brightness * 0.82, 0.62), 0.86)
                : min(max(brightness * 0.70, 0.52), 0.72)
        )
    }
}

private extension Collection where Element == SceneAccent {
    func gradient(for colorScheme: ColorScheme) -> LinearGradient {
        let colors = map { $0.color(for: colorScheme) }
        return LinearGradient(
            colors: colors,
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}
