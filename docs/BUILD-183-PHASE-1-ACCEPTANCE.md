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
