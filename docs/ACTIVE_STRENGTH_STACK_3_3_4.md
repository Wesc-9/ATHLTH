# Active strength workout stack overflow — ATHLTH 3.3.4 (171)

- Device: iPhone19,7, iOS 27.3. Crash approximately 10.7 seconds after process launch.
- EXC_BAD_ACCESS / SIGSEGV on the main thread at its stack guard while Swift demangled deeply nested generic types.
- Executable UUID: ba3874f1-1df9-388c-8d8d-89c8182270c1. TestFlight run 50685652139. UUID-matched diagnostic run 50755715850.
- Symbolicated application frames: compiler-generated concrete type instantiation -> ActiveStrengthWorkoutView.body closures (lines 120 and 216) -> body getter (114).
- Fix: independently non-inlined, type-erased screen factories and bounded presentation/lifecycle modifier groups. Preserve the original state, sheets, workout actions, navigation and recording callbacks.
- Validation: compile and run the standard release CI. On a physical iPhone, test opening a live strength session from Home, minimizing and returning, phone-authored and Watch-authored workouts, pause/resume, pending Watch finish, completion, exercise editing and re-launch with an active workout. The simulator alone cannot establish that the physical-device stack overflow is resolved.
- The frozen 3.3.4 branch and TestFlight artifact are unchanged.
