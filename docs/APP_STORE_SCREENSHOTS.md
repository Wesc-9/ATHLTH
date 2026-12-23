# App Store pictures

- The pictures are taken of the real app in the simulator, filled with invented people and workouts from `ATHLTH/App/ATHLTHStoreDemo.swift` (Watch: `WatchRouteStore.applyStoreDemo`).
- The example content is compiled for the simulator only and needs both `--athlth-compatibility-preview` and `--athlth-store-demo`. It is not part of device or TestFlight builds, writes nothing and contacts no server.
- Workflow `store-screenshots.yml` runs only on the branch `store-screenshots`. Merge the release branch into it and push a commit without `[skip ci]`. The pictures are committed to `store-screenshots/` on that branch, never to a release branch.
- Sizes: iPhone 1320 × 2868, iPad 2064 × 2752, Watch 416 × 496. Norwegian and English.
