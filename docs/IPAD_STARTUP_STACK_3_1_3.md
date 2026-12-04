# iPad startup stack overflow — ATHLTH 3.1.3 (153)

- Physical iPad17,4, iPadOS 27.2.1, crash at 2026-12-04 18:13:43 local; elapsed 0.3327 seconds.
- Exact executable UUID: 0c0fdc1b-0af8-3c52-8044-45161d876b7a. TestFlight archive 47345221434. Symbolication workflow 47385436913 matched the UUID.
- Fault: main-thread stack guard, EXC_BAD_ACCESS, ___chkstk_darwin. Stack probe requests 44,448 bytes.
- Symbolicated path: ATHLTHiPadStudioRootView.page.getter -> studioDetail.getter -> NavigationStack -> NavigationSplitView -> studioPresentationContent -> studioLifecycleContent -> studioNavigationContent -> body.
- Fix on release/v3.1.4: replace the combined generic page getter with a small switch returning independently non-inlined AnyView factories; type-erase the detail root, sidebar, navigation shell and presentation/lifecycle boundaries. Preserve existing navigation, data, scene state and account isolation.
- Validation: run ordinary build and optimized 11/13-inch iPad Release launch smoke checks. Simulator success does not establish that a physical iPad's smaller main-thread stack is safe. Confirm cold launch on the affected physical iPad after a newly authorized TestFlight build. Do not delete app data to work around this issue.
- Frozen release/v3.1.3 remains unchanged.
