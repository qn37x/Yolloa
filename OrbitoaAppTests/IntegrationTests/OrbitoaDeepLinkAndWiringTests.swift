import Foundation
import SwiftData
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
import XCTest

@testable import OrbitoaApp

final class OrbitoaDeepLinkAndWiringTests: XCTestCase {
    private var suiteName: String = ""

    override func setUp() {
        super.setUp()
        suiteName = "group.com.orbitoa.wiring.\(UUID().uuidString)"
    }

    override func tearDown() {
        if !suiteName.isEmpty {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }
        suiteName = ""
        super.tearDown()
    }

    func testDeepLinkResolverParsesAllCoreAndExtendedURLs() throws {
        let sampleID = UUID()
        let cases: [(String, OrbitoaRootDeepLinkAction)] = [
            ("orbitoa://today", .core(.tab(.today))),
            ("orbitoa://todo", .core(.tab(.todo))),
            ("orbitoa://focus", .core(.tab(.focus))),
            ("orbitoa://progress", .core(.tab(.progress))),
            ("orbitoa://ai", .core(.aiCompanion)),
            ("orbitoa://settings", .core(.route(.appSettings))),
            ("orbitoa://calendars", .core(.route(.calendarSettings))),
            ("orbitoa://task/\(sampleID.uuidString)", .core(.task(sampleID))),
            ("ORBITOA://ROUTINES", .core(.route(.routinesLibrary))),
            ("Orbitoa://Widgets", .widgetGuide),
            ("orbitoa://desktop", .core(.route(.desktopCompanion))),
            ("orbitoa://legal", .core(.route(.legalPrivacy))),
            ("orbitoa://account", .core(.route(.accountManagement))),
            ("orbitoa://onboarding", .onboarding),
            ("orbitoa://routine/\(sampleID.uuidString)", .core(.route(.routineDetail(sampleID))))
        ]

        for (rawURL, expected) in cases {
            let url = try XCTUnwrap(URL(string: rawURL))
            XCTAssertEqual(
                OrbitoaRootDeepLinkResolver.resolve(url),
                expected,
                "Failed resolving \(rawURL)"
            )
        }
    }

    func testDeepLinkResolverRejectsInvalidURLs() throws {
        let validID = UUID()
        let invalidURLs = [
            "https://orbitoa.app/routines",
            "http://widgets",
            "orbitoaapp://learn",
            "orbitoa://",
            "orbitoa:///routines",
            "orbitoa://unknown",
            "orbitoa://routine",
            "orbitoa://routine/",
            "orbitoa://routine/not-a-uuid",
            "orbitoa://routine/extra/\(validID.uuidString)",
            "orbitoa://lesson",
            "orbitoa://lesson/invalid-uuid",
            "orbitoa://lesson/extra/\(validID.uuidString)",
            "orbitoa://paywall",
            "orbitoa://learn",
            "orbitoa://lesson/\(validID.uuidString)"
        ]

        for rawURL in invalidURLs {
            let url = try XCTUnwrap(URL(string: rawURL))
            XCTAssertNil(OrbitoaRootDeepLinkResolver.resolve(url), "Expected nil for \(rawURL)")
        }
    }

    @MainActor
    func testCoordinatorHandleIncomingURLRoutesAllDestinations() throws {
        let defaults = OrbitoaSharedDefaults(suiteName: suiteName)
        let coordinator = OrbitoaRootCoordinator(sharedDefaults: defaults)
        let sampleID = UUID()

        XCTAssertTrue(coordinator.handleIncomingURL(try XCTUnwrap(URL(string: "orbitoa://widgets"))))
        XCTAssertTrue(coordinator.isShowingWidgetGuide)

        XCTAssertTrue(coordinator.handleIncomingURL(try XCTUnwrap(URL(string: "orbitoa://onboarding"))))
        XCTAssertTrue(coordinator.router.isShowingOnboarding)
        XCTAssertFalse(coordinator.isShowingWidgetGuide)

        XCTAssertTrue(coordinator.handleIncomingURL(try XCTUnwrap(URL(string: "orbitoa://routines"))))
        XCTAssertEqual(coordinator.router.navigationPath.last, .routinesLibrary)

        let routineURL = try XCTUnwrap(URL(string: "orbitoa://routine/\(sampleID.uuidString)"))
        XCTAssertTrue(coordinator.handleIncomingURL(routineURL))
        XCTAssertEqual(coordinator.router.navigationPath.last, .routineDetail(sampleID))

        XCTAssertTrue(coordinator.handleIncomingURL(try XCTUnwrap(URL(string: "orbitoa://desktop"))))
        XCTAssertEqual(coordinator.router.navigationPath.last, .desktopCompanion)

        XCTAssertTrue(coordinator.handleIncomingURL(try XCTUnwrap(URL(string: "orbitoa://legal"))))
        XCTAssertEqual(coordinator.router.navigationPath.last, .legalPrivacy)

        XCTAssertTrue(coordinator.handleIncomingURL(try XCTUnwrap(URL(string: "orbitoa://account"))))
        XCTAssertEqual(coordinator.router.navigationPath.last, .accountManagement)

        XCTAssertTrue(coordinator.handleIncomingURL(try XCTUnwrap(URL(string: "orbitoa://ai"))))
        XCTAssertEqual(coordinator.router.activeSheet, .aiCompanion)

        XCTAssertTrue(coordinator.handleIncomingURL(try XCTUnwrap(URL(string: "orbitoa://todo"))))
        XCTAssertEqual(coordinator.router.selectedTab, .todo)
        XCTAssertTrue(coordinator.router.navigationPath.isEmpty)
        XCTAssertNil(coordinator.router.activeSheet)

        let invalidURL = try XCTUnwrap(URL(string: "https://example.com/today"))
        XCTAssertFalse(coordinator.handleIncomingURL(invalidURL))
        XCTAssertEqual(coordinator.router.selectedTab, .todo)
    }

    @MainActor
    func testRootContainerViewHostsAllTabsAndModalsCleanly() throws {
        let container = try OrbitoaModelContainerFactory.makeContainer(inMemory: true)
        let defaults = OrbitoaSharedDefaults(suiteName: suiteName)
        let coordinator = OrbitoaRootCoordinator(sharedDefaults: defaults)
        coordinator.bootstrapIfNeeded(in: container.mainContext, seedDemoData: true)

        #if canImport(UIKit)
        hostAndLayout(OrbitoaRootContainerView().modelContainer(container))

        for tab in AppTab.allCases {
            coordinator.router.selectedTab = tab
            hostAndLayout(OrbitoaRootContainerView(coordinator: coordinator).modelContainer(container))
        }

        coordinator.isShowingWidgetGuide = true
        hostAndLayout(OrbitoaRootContainerView(coordinator: coordinator).modelContainer(container))

        coordinator.isShowingWidgetGuide = false
        coordinator.router.isShowingOnboarding = true
        hostAndLayout(OrbitoaRootContainerView(coordinator: coordinator).modelContainer(container))
        #endif

        XCTAssertTrue(coordinator.hasBootstrapped)
    }

    @MainActor
    func testRouteDestinationViewHostsAllTenAppRoutes() throws {
        let container = try OrbitoaModelContainerFactory.makeContainer(inMemory: true)
        let defaults = OrbitoaSharedDefaults(suiteName: suiteName)
        let coordinator = OrbitoaRootCoordinator(sharedDefaults: defaults)
        coordinator.bootstrapIfNeeded(in: container.mainContext, seedDemoData: true)

        let task = try XCTUnwrap(
            try container.mainContext.fetch(FetchDescriptor<OrbitoaTask>()).first
        )
        let routine = try XCTUnwrap(
            try container.mainContext.fetch(FetchDescriptor<RoutineTemplate>()).first
        )

        let allRoutes: [AppRoute] = [
            .taskDetail(task.id),
            .taskDetail(UUID()),
            .routineDetail(routine.id),
            .calendarSettings,
            .appSettings,
            .desktopCompanion,
            .legalPrivacy,
            .routinesLibrary,
            .accountManagement
        ]

        #if canImport(UIKit)
        for route in allRoutes {
            let hosted = NavigationStack {
                OrbitoaRouteDestinationView(route: route, coordinator: coordinator)
            }
            .modelContainer(container)
            hostAndLayout(hosted)
        }

        let emptyContainer = try OrbitoaModelContainerFactory.makeContainer(inMemory: true)
        let emptyAccount = NavigationStack {
            OrbitoaRouteDestinationView(route: .accountManagement, coordinator: coordinator)
        }
        .modelContainer(emptyContainer)
        hostAndLayout(emptyAccount)
        #endif

        XCTAssertEqual(allRoutes.count, 9)
    }

    @MainActor
    func testSheetDestinationViewHostsAllAppSheets() throws {
        let container = try OrbitoaModelContainerFactory.makeContainer(inMemory: true)
        let defaults = OrbitoaSharedDefaults(suiteName: suiteName)
        let coordinator = OrbitoaRootCoordinator(sharedDefaults: defaults)
        coordinator.bootstrapIfNeeded(in: container.mainContext, seedDemoData: true)

        let task = try XCTUnwrap(
            try container.mainContext.fetch(FetchDescriptor<OrbitoaTask>()).first
        )

        let allSheets: [AppSheet] = [
            .taskComposer(editingTaskID: nil),
            .taskComposer(editingTaskID: task.id),
            .aiCompanion,
            .moodCheckIn
        ]

        #if canImport(UIKit)
        for sheet in allSheets {
            let hosted = OrbitoaSheetDestinationView(sheet: sheet, coordinator: coordinator)
                .modelContainer(container)
            hostAndLayout(hosted)
        }
        #endif

        XCTAssertEqual(allSheets.count, 4)
    }

    #if canImport(UIKit)
    @MainActor
    private func hostAndLayout<V: View>(_ view: V) {
        let controller = UIHostingController(rootView: view)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.view.layoutIfNeeded()
        XCTAssertNotNil(controller.view)
    }
    #endif
}
