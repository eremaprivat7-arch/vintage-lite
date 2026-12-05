# VintageLite 2.3.0 (31) — approved layout preview

Existing target 3106; separate ui/approved-layout branch based on main cbaf060 and prior UI work. No production deployment, tag, database, server, key/HWID or entitlement changes.

## Implemented layout

- Home / Aim / Skin / Misc / More; safe-area custom tab bar and regular-width sidebar.
- Silver vector V with orbit, bundled anime banner, sparse Canvas snow, subtle glass edges.
- Home has two full-width destination cards, Cleaner then Reset Guest, followed by verified-access/license strip. A single page dot reflects the single available banner.
- Reset Guest uses the existing catalog package 1F1E6842-F57A-48E0-88B8-BFD7E91D0F85 and original unlock/apply/restore flow.
- Cleaner only removes VintageLite URLCache HTTP responses, measures actual disk usage difference; never claims system/game cleanup.
- Aim compact INJECT rows and Normal/Max filter based on actual project bundle IDs. Unknown/remote Max support is not inferred. Empty categories show an empty state.
- Skin groups the actual Alok/Dmitri/other packages, with actual counts. No invented collection or payload.
- Detail shows banner, readiness, large INJECT, real stages, success, RESTORE/CLOSE. Technical details remain available. Receipt, changed-target confirmation and recovery preserved.
- More leads to account and settings. Account preserves license countdown and bonus/channel; settings persist sound/voice/snow/haptics/animations.
- Exact ON audio extracted losslessly from first attached (1).mp4; OFF from second attached .mp4. Bundled Sounds folder; success-only playback, click cannot interrupt result audio, TTS suppressed while result clip plays. Silent switch and VoiceOver respected. Cleaner retains its own spoken completion.
- No fake percentages: circular percentage only where the existing service supplies file-stage progress; otherwise indeterminate spinner.

## Validation

Python licensing-source hash and resource checks pass, all 26 original packages remain unchanged. Server tests pass. Changed Swift files pass syntax parsing; existing unrelated ZIP parser diagnostics are unchanged. Xcode CI is the authoritative compilation check.

## On-device acceptance still required

Install the unsigned test IPA with the existing compatible signing setup. Verify Home/Aim/Skin/Misc/More on small and large iPhones; actual ON/OFF audio including silent switch, voice toggles, VoiceOver, low power, Reduce Motion; license restore; patch apply/restore/conflict and backup behavior. No physical iPhone is attached to this environment. This UI change does not fix OS/container-access errors or make licensing uncrackable. See SECURITY-AUDIT.md for the separate security work.

## Delivery status

Changed Swift syntax, PBX structure, original audio decoded-byte equality, unchanged core/service/resource checks and server tests pass locally. GitHub upload blocked by automatic approval review because the target repository is public; explicit permission to publish the new source/media is required. No new GitHub CI run or IPA exists for 2.3.0 yet. Earlier CI success was for the previous layout and does not validate this revision.
