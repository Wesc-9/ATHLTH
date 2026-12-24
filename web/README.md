# athlth.com: the page behind the profile QR code

Upload the contents of this folder to the root of athlth.com, next to the
existing front page. It does not replace that page.

- `p/` is shown when ATHLTH is not installed, and sends the visitor to the App Store.
- `.well-known/apple-app-site-association` lets iPhone open the app directly.
  It must be served at https://athlth.com/.well-known/apple-app-site-association
  without a redirect and without a file extension.
- `_headers` (Netlify, Cloudflare Pages) and `.htaccess` (Apache) set its type.

Order:

1. Upload the files and check both addresses.
2. Set `APP_STORE_ID` in `p/index.html` when the app is in the App Store.
3. Set `ATHLTHProfileLink.webPageIsLive` to `true` and release a new build.
   Before that, the app keeps sharing `athlth://` links.
