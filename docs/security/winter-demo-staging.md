# Winter resource staging

The feature uses two fixed JSON fixtures for the app's own Winter theme. Routes share the existing device-bound license session and reject absent or expired sessions and revoked licenses. There are no new schema migrations for the feature itself.

## Isolated staging setup

1. Use a separate HTTPS staging Worker and two test D1 databases. Configure the staging Worker with the same bindings as license-server/wrangler.jsonc, but use new database IDs and a staging Worker name. Apply the existing license migrations and initialize the content database from license-server/private-content/schema.sql. Use synthetic licenses and test devices only.
2. Set ENABLE_WINTER_DEMO_RESOURCES=1 in staging Worker variables. Provide a generated staging CONTENT_MASTER_KEY through Worker secrets, as required by the existing content transport. Leave response signing settings unset for an unsigned-response staging test, or use matched non-production keys on both ends.
3. In a Debug build for the authorized app-resource test target, set LicenseServerURL to the HTTPS staging origin and add the Boolean EnableWinterDemoResources=true to its Info.plist. Use a test installation and device. Open Settings → Winter Resources after activating the fixture license. A currently verified test license skips re-entry. Demo routes remain off by default without both opt-ins.
4. Check Download Files → Downloading → Installing → Ready. Reopen the panel with unchanged resources and verify that it goes straight to Ready after fetching the current manifest and checking installed hashes.
5. On a clean installation without a valid key, verify the option cannot download content. Revoke the staging license after activation and verify that both manifest and file requests are denied. Let a session age past its expiry and confirm the old token is rejected. A still-valid license can establish a new device-bound session.
6. On staging only, simulate a corrupted response with the original manifest. Verify that the client shows a verification error and that a locally installed working version stays selected. Restore the original fixture. Simulate a dropped connection during a file response, restore the connection and verify Retry. Retry starts a fresh download. Progress reports bytes from completed files using manifest sizes.

## Local verification

From the project root run:

```sh
node --experimental-sqlite Tests/private_content.test.mjs
node --experimental-sqlite Tests/security_hardening.test.mjs
python3 Tests/check_winter_ui.py
```

The Node tests use in-memory SQLite and synthetic secrets. They verify default-off behavior, valid and missing authorization, revoked licenses, expired sessions, file metadata and content hashes, and rejection of unknown names and stale versions. They do not emulate Swift filesystem behavior or iPhone transport failures. Device tests and staging deployments require a configured staging environment.
