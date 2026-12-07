---
name: athlth-premium-design
description: Design and review native ATHLTH iPhone, iPad and Watch interfaces in 3.1.7; apply shared visual identity, adaptive layouts, accessibility and measured performance without changing workout ownership.
---

# ATHLTH premium design standard

Scope: all new or redesigned app screens on release/v3.1.7. This is project-authored guidance, not a redistributed upstream skill. The app is still in private testing, so simplify navigation and workflows when justified, but keep user data, permissions, recording continuity and established capabilities intact.

## Reference workflow

Read the existing repository-pinned `../swiftui-pro/SKILL.md` and its design, accessibility, resizability, performance and localization references. For Watch and HealthKit work, use the existing axiom-watchos and axiom-health guidance. Verify version-specific APIs against the project's actual SDK and deployment targets.

External references (reviewed 2026-12-07):
- SwiftUI Pro: https://github.com/twostraws/SwiftUI-Agent-Skill
- Anthropic Frontend Design: https://github.com/anthropics/skills/tree/main/skills/frontend-design — pinned locally in `../frontend-design/`; use its design reasoning, not web code or web-first patterns.
- SwiftUI Performance Audit: https://github.com/Dimillian/Skills — pinned locally in `../swiftui-performance-audit/`; read its code-smells and profiling references during performance reviews.
- Apple HIG: https://developer.apple.com/design/human-interface-guidelines/ — primary platform authority.

Do not run remote install commands, add executable third-party skills to CI or include them in the shipped application. Inspect source and licensing before vendoring any external materials.

## Visual language

- ATHLTH is a precise training instrument with understated luxury. Make real activity, route, recovery or workout data the focal point; avoid generic dashboard decoration.
- Champagne is default: ivory canvas, white surface, graphite ink, champagne accent. Midnight Navy is an admin-only alternative. Read the current ATHLTHTheme tokens; no hardcoded brand colors in screen-level views. Preserve semantic colors for safety, errors, live status and muscle recovery.
- Use editorial hierarchy: one clear primary action per context, one focal area, clear supporting information. No automatic card around each label. Use aligned rows, whitespace, grouping and subtle dividers where they convey structure.
- Prefer native Dynamic Type text styles; prominent workout values use tabular digits. Use descriptive, localized labels, not filler or marketing copy. Don't replace approved artwork or logo.
- Reuse ATHLTHPremiumSurfaceRole and common button/selection/metric components. Add variants only when the visual role is distinct. Avoid ornamental gradients, shadows and repeated rounded panels.
- Motion should explain a user action; respect Reduce Motion. No ambient animation that burns battery during workouts.

## Platform and interaction

- iPhone: primary actions reachable, minimum 44-point hit region; compact lists must still be readable.
- iPad: adapt by available space and size class; preserve selection across resizing, use list/detail or columns where useful, never lose functionality in split view.
- Watch: glanceable key metrics, short labels, large actions, native navigation, Always On and workout lifecycle respected.
- Digital Crown is a required adjustment path for editable numeric workout fields (reps, weight/plates, resistance, time, rest, RPE/RIR, treadmill speed and incline where available). Tap the value to focus it, visibly mark the focused field, keep +/- or native accessible alternatives, honor bounds and haptic detents, and release focus when leaving the field or changing workout/set. Do not interpret a rotation as completion, change recording ownership, or send edits to a stale set. Respect iPhone-only input mode. Keep user-reported treadmill values separate from physical hardware control and actual sensor readings. Verify Crown rotation, rapid turns, switching fields, remote changes, navigation, and small Watch sizes on hardware before sign-off.
- VoiceOver labels and selected traits, meaningful progress descriptions, no color-only status, no fabricated metric values. For large text prefer flexible heights and stacked controls.
- Loading, no-data, offline, errors and disabled states are part of each design. Keep existing account/consent rules and honest metric provenance.

## Review loop and completion

1. Inspect actual existing flow, callbacks and data ownership. Describe the intended hierarchy and why it fits training.
2. Reuse or improve shared tokens/components before editing screens. Preserve recording admission and saved workout identities.
3. Implement a coherent package, with state/identity retained across resize and tab changes. Avoid loading heavy child data in scrolling lists; preserve intentional type-erasure boundaries used to prevent startup stack failures.
4. Add focused layout/behavior regressions (compact phone, regular width, large text, both palettes when relevant). Use native simulator screenshots and physical devices where available, and existing Home/Library scroll and iPad smoke checks. Measure before claiming performance gains.
5. Review screenshots for clipping, legibility, consistency, action priority and actual navigation. Distinguish source implementation, compile/tests and device verification in status. Keep all release gates; no upload without authorization.

A screen is not complete merely because its code compiles or a mockup looks good.
