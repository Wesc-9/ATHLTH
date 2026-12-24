# athlth.com: the page behind the profile QR code

athlth.com runs on Cloudflare. This folder is packed by
`scripts/build_profile_link_worker.py` into the Worker `athlth-profile-link`,
which has the routes `athlth.com/p/*` and
`athlth.com/.well-known/apple-app-site-association`. The front page is a
separate Worker, `athlth`, and is not touched. After changing `p/index.html`,
run the script and deploy the new `web/dist/worker.js`.

- `p/` is shown when ATHLTH is not installed, and sends the visitor to the App Store.
- `.well-known/apple-app-site-association` lets iPhone open the app directly.
  It must be served at https://athlth.com/.well-known/apple-app-site-association
  without a redirect and without a file extension.

Order:

1. Deploy the Worker and check both addresses.
2. Set `APP_STORE_ID` in `p/index.html` when the app is in the App Store.
3. `ATHLTHProfileLink.webPageIsLive` is `true` since 24 December 2026. Older
   builds keep sharing `athlth://` links, and both kinds open in new builds.
