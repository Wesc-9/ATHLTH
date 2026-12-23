# Direct sharing: Instagram and Snapchat

The iOS workout share editor supports native handoff to a destination's editor, not automatic publishing. Direct options appear only with valid public application identifiers. Native iOS image sharing, Photos and transparent PNG copy are still available without registration.

## Register ATHLTH

### Snap Creative Kit

- Open https://kit.snapchat.com/ using the project owner's verified Snapchat account.
- Create the ATHLTH organization/project. In Setup, add iOS platform identifier `com.wesc9.athlth` for Staging; add the intended tester as a Demo User.
- Enable Creative Kit. Use the **public Staging client ID** for a test build. After device validation and Snap review, switch to the public Production client ID.
- Provide the app icon, factual app description, actual public privacy policy URL and a demo video to Snap for review. Disclose that an athlete can deliberately share selected workout statistics, including optional pulse/calories, as an image.
- Official documentation: https://developers.snap.com/snap-kit/developer-portal/developing-your-app and https://github.com/Snapchat/creative-kit.

### Instagram Sharing to Stories

- Open https://developers.facebook.com/apps/ using the project owner's Meta developer account.
- Create the ATHLTH app, configure the iOS platform with the bundle identifier `com.wesc9.athlth` and record its numeric Meta App ID.
- Use the Story-sharing integration, not Instagram Graph API, login/password collection, automatic publishing or access to another user's data.
- Documentation: https://developers.facebook.com/docs/instagram-platform/sharing-to-stories/.

## Configure the build

`release/v3.3.4` configures `ATHLTH_SNAP_CLIENT_ID` with ATHLTH's public Staging identifier only. This is for personal testing with an authorized Demo User and the matching iOS platform identifier. The Production identifier is deliberately not configured; switching to it requires explicit authorization after Snap review and device validation. `ATHLTH_META_APP_ID` remains empty pending Meta registration. XcodeGen expands the public build settings into the app Info.plist. Do not use confidential OAuth client secrets, tokens or passwords in the app or repository.

## Device acceptance

- Story (1080 × 1920) opens each destination editor with the complete image.
- Transparent sticker opens Instagram's Story editor or the Snapchat camera with the selected logo and statistics. Snapchat sticker PNG is reduced to at most 1 MB without flattening alpha.
- A missing ID or missing destination app leaves ordinary sharing and saving available. A successful system URL launch is not evidence of successful content import; verify on a real signed device.
- Verify selected fields, optional health-data opt-in, account switching, no location or route export, no automatic publishing, and no reuse of stale payload.
- Production requires platform registration, applicable review/approval, signed-device validation, and separate TestFlight authorization.

## Shared menu (3.3.8)

`ATHLTHShareSheet` is the one share menu: pass an `ATHLTHSharePayload` for a card, link or text, or a `MessageShareDraft` for content that a friend can open. Workouts use `ATHLTHWorkoutShareComposer`, which has the same tiles, colors and destination bar plus routes, maps and video. Routes in an image or video are complete, from start to finish. Videos are made on the device (H.264, 1080 × 1920, about six seconds, no sound).

Snapchat still uses the Staging identifier. After Snap approves the project, set `ATHLTH_SNAP_CLIENT_ID` in `project.yml` to the public Production client ID.
