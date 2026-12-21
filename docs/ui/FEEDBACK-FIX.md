# 2.3.1 (32) feedback and layout preview

- Removed speech synthesis and Voice Assistant toggle. No welcome/license/processing/result speech remains.
- Kept supplied patch ON/OFF audio; added button-tap.m4a extracted without re-encoding from the newly supplied MP4.
- Main buttons/links use the shared tap style; category and settings switches use the same clip. Rapid duplicate callbacks are coalesced; clicks never interrupt ON/OFF playback.
- Custom tabs now occupy a separate VStack region below TabView; scrolling content is clipped to its region and cannot draw underneath the bar.
- Removed the support username only from the activation screen; licensing transport/session unchanged.
- Existing Reset Guest and all package/core files are unchanged. Replacement patch files from the owner's Windows folder have NOT been received; catalog replacement is pending and this is not the final content update.
- Requires on-device check of bottom-row accessibility and audio. CI result available on the preview branch.
