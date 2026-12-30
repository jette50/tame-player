# Tamé Player — Build 183 Phase 1 acceptance gate

This branch is based on Build 182's preview. Do not publish until every applicable Phase 1 requirement has been implemented, reviewed, and tested. A passing compile is not acceptance. The release job is disabled on this branch. Preserve main, previous signed builds and rollback tags. Phase 2 features (recording, live pause/time-shift, playback changes and reminder/pop-up redesign) remain separate.

## Current candidate status
- [ ] Light gray two-column Remote Guide, original wide device-specific drawings, contextual instruction panel, no middle list. Draft committed; test required.
- [ ] Onn wheel is white, center black and unlabeled, no wheel arrows, dark directional feedback and white center feedback; Shield and Back retain existing highlights. Draft committed; render and TV verification required.
- [ ] Automatic device detection; no manual Remote Picture option. Draft committed; verify both devices and unrecognized-device behavior.
- [ ] Left at program boundary focuses channel, another fresh Left opens the left-side menu. Hold must not open it. Draft committed; test required.
- [ ] Footer hints accurate, readable, no imaginary Menu button. Draft started; review every context.
- [ ] Apps menu redesigned and supported launch/install actions kept. Draft committed; owner layout approval and actual launch tests pending.
- [ ] Main menu matches previously approved reference, final buttons and order confirmed. Pending.
- [ ] TV guide layered cells, large readable text, preview left, metadata spacing, channel column, white highlight with burnt-orange edge, single timeline, readable time/date, integrated Up Next, transparent uninterrupted background, no unnecessary dividers. Review carried-forward Build 182 behavior and any required refinements.
- [ ] Remove redundant header Menu and Details controls only after replacement navigation and access to details are verified. Pending.
- [ ] Side windows: lighten details, subtle guide blur, readable labels, larger controls, preserve existing actions. Draft committed; review and test.
- [ ] Program Details, Channel Options, favorites, Other Airings, Multiview, More, reorder, hide, rename, lock. Confirm no redundant actions and no feature loss; pending.
- [ ] Settings and Advanced Settings: review each option, improve organization, visual hierarchy, help and labels, preserve existing behavior until owner approves removal. Draft styling committed; item audit and owner approval pending.
- [ ] Keep Sleep Timer and Captions; simplify player options, distinguish global defaults from current-channel audio track/sync. Draft labels committed; verify real platform support and review any removals.
- [ ] Full-screen information and stream-status redesign; pending.
- [ ] Current palette retained; Royal Blue less intense on later palette review.
- [ ] Real Flutter screenshots, analyzer, widget tests, signed Android package and Windows package verified for final candidate; test physical onn. and Shield navigation, playback and device-dependent features.
- [ ] All acceptance items checked off only after tests and owner review; publish only after the complete gate passes.

## Settings review notes
The current Advanced Settings sound language and caption choices set playback defaults; current-player track and caption settings affect the active stream. They are not automatically duplicates. Picture fit appears in both contexts and may share a preference; verify scope before removing either access point. Subscription management appears in both quick menu and Settings; keep access until the owner approves consolidation. No unsupported sound modes added.

## Resumed implementation — 2026-12-30
This candidate removes the invisible header focus band and the visible Menu / Program Details controls.
- Main menu: fresh Left from the schedule boundary selects the channel column; another fresh Left opens the menu on the left. Held Left/Right scroll programs without opening a menu. Back at the current time is an additional menu shortcut; Back from the menu restores selection. The menu retains Apps, playlists, appearance, search, remote guide, settings, subscription and exit access.
- Channel column OK and hold OK on programs now open the right-hand program summary; the summary has favorites, Other airings, Multiview and More. Future programs also have Remind me and Watch now. More retains reorder, batch favorites/hide, rename, hide and playlist lock. No second "Details" control.
- Guide layout: preserved the width, five-row Large guide, preview position, white/orange focus and timeline; removed redundant hero controls and gave metadata more vertical room. Shared vector keycaps and labels replace the inconsistent hints, without a solid footer strip.
- Apps: animated focus lift within stable tile positions; launch/install behavior is unchanged.
- Playback: expanded lower-third typography with short progress, stronger translucent contrast, clearer carousel and larger cards. Quick Guide is accessed through player options rather than an invented remote key. Player options keep captions, sleep timer, picture fit, channel options, reconnect and separate audio settings; only actual tracks are offered. Picture fit previews arrow changes without saving until OK. Back cancels the preview. No new audio-processing modes are claimed.
- Connection status: neutral charcoal, clear status, actual retry/guide/next-channel hints; no unsupported claim that an outage is the provider's fault.
- Settings: Advanced settings moved near appearance; global audio/caption defaults distinguished from stream controls; subscription, backup, channel and troubleshooting functions retained.
- Remote Guide: updated descriptions for actual menu and details behavior, neutral visual hierarchy; retains device-specific remote drawing and button highlight.
- Verification: new widget tests cover menu navigation, focus restoration, channel summary and deeper options, picture fit preview/commit/cancel, Apps focus and existing catch-up. CI and physical-device results must be recorded before releasing. The release job remains disabled.

## Candidate verification — 2026-12-30
Application candidate: `48f125488d56e1109118f835d886a94e71dfe39b`.
[GitHub Actions run 52748031663](https://github.com/jette50/tame-player/actions/runs/52748031663).

- [x] Flutter analyzer completed with no fatal errors (21 non-fatal warnings/information diagnostics).
- [x] All 17 widget tests passed, including nine guide themes, deep-row menu navigation and selection restoration, remote instruction hierarchy, held-arrow scrolling, earlier catch-up listing, channel details/reorder, fullscreen controls, transactional picture fit, Apps focus, update card and short program bounds.
- [x] Reviewed rendered guide, main menu, channel details/options, fullscreen controls, player options, picture fit and Remote Guide screenshots. The initial fullscreen transition overflow was corrected and tested at intermediate animation frames.
- [x] Signed Android release APK built; CI confirmed package name, version code and signing certificate match protected builds 163 and 170.
- [x] Windows release package built.
- [ ] Owner review on actual onn. and Shield hardware: device detection, remote key behavior, final readability, live playback, source-dependent audio/captions/catch-up, external app launches and picture changes.
- [ ] Owner decision on release before or after physical-device testing.

Candidate artifacts:
- [Android package](https://github.com/jette50/tame-player/actions/runs/52748031663/artifacts/18239792206)
- [Windows package](https://github.com/jette50/tame-player/actions/runs/52748031663/artifacts/18240985101)
- [Rendered screenshots](https://github.com/jette50/tame-player/actions/runs/52748031663/artifacts/18240630282)

The release job was intentionally skipped. The latest public update was verified as Build 182. No older build, release or rollback tag was changed.

## Publication — owner approved
The owner approved publication through the normal updater, with actual TV verification still pending. The first attempt to publish from the preview branch was denied by the release integration and made no release. The established dedicated release branch workflow succeeded instead, promoting the same previously verified artifacts without recompiling.
- [x] Published as the latest non-draft, non-prerelease Build 183.
- [x] Release tag points to the exact verified candidate `48f125488d56e1109118f835d886a94e71dfe39b`.
- [x] Both nonempty release assets uploaded; prior Build 163 and Build 182 releases confirmed intact.
- [x] Confirmed actual latest-release API points to Build 183.
- [ ] Owner confirms physical-device navigation, playback, visual readability and hardware-dependent functionality.

[Release](https://github.com/jette50/tame-player/releases/tag/build-183) · [Successful publication run](https://github.com/jette50/tame-player/actions/runs/52762207185).
