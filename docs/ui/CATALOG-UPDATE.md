# VintageLite 2.3.2 (33) — local candidate

Base: approved 2.3.1 UI/audio/tab layout. Catalog source: GitHub main 6b40a26360072d1195e8e316ca718809b4287d9a, uploaded by owner on December 6. No new remote branch, commit, tag, release, Worker or database update was sent for this candidate.

## Contents

30 packages: 19 ModSkin, 10 FPSBoost (9 AIM plus unchanged RESET GUEST), 1 FPS (144FPS VINTAGE). Five replaced old package filenames removed; nine new package files included. Reset Guest keeps its package UUID and Home destination. Existing ON/OFF/tap clips and no-assistant UI preserved.

## Fixed checks

The earlier main update changed only check_private_release.py to expect 30 packages. The native Swift validator still required 26 and an obsolete seven-file Boost name map. Both now match the actual catalog. Version metadata and verification expect 2.3.2 (33).

## Validation

All 30 packages authenticated and decrypted locally using the application's configured passwords and AES-GCM AAD/KDF format. Package identity, key fingerprint and every replacement-data SHA-256 digest validated. No password, encryption, apply/restore, receipt, licensing, HWID or server implementation changes.

Native Swift package decoding and Xcode iPhone build have NOT run for this candidate. Current repository is public; owner requested no publication, so no CI branch was pushed. Prior 2.3.1 UI compiled successfully; that is not a substitute for building this candidate. On-device apply/restore testing remains necessary.
