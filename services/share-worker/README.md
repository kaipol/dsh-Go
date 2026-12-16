# services/share-worker

Cloudflare Worker for Android APK beta/public downloads, update feeds, and the official plugin market. The former hosted conversation-share, replay, and Workshop endpoints are not part of the supported service.

- Beta channel and public download deployment: [release guide](../../docs/release.md).
- Plugin catalog publication and Worker/CDN synchronization: [official plugin market](../../market/README.md).
- The Worker entry point is `src/index.ts`; active request paths are beta/update/download and plugin-market routes.
- Plugin-market interaction counts use the `MARKET_STATS` binding and external `USAGE_SECRET` HMAC key; this is separate from retired app-wide usage reporting.
- Bundled Unicode data retains its license at [third_party/Unicode-15.0-LICENSE.txt](third_party/Unicode-15.0-LICENSE.txt).

## Check

```sh
(cd services/share-worker && npm test)
```
