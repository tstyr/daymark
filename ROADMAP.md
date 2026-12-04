# Roadmap

These priorities guide contributions and do not assign a release date.

| Priority | Scope |
| --- | --- |
| P0 · Public Alpha | Keep the MIT source, account-free Web demo and Windows portable ZIP public. Distribute the signed Android APK through GitHub Releases. Track hosted Google sign-in approval separately. |
| P1 · Platform experience | Improve Android one-handed use, Windows keyboard and tray workflows and iPad browser behavior. Add more Home customization, feature controls and offline and restore coverage. |
| P2 · Learning and planning | Improve AI-assisted imports, exam plans, lesson schedules, subject views, review of mistakes and calendar scheduling. |
| P3 · Extensions | Extend the declarative Plugin API to additional events and capability-scoped storage. Explore an optional GitHub-based registry. External code execution depends on isolation and explicit capability checks. |
| P4 · Audio and activity | Explore device-local app usage, ambient audio, local music and opt-in activity sync. Device activity remains local by default. |
| P5 · Platforms | Explore native iOS, iPadOS, macOS, Linux and wearables. Apple work requires platform build, signing and device review. |
| P6 · Study imports | Explore direct image and PDF import with independent provider configuration for self-hosts. The Public Alpha is free, with no advertising or paid plans. |

Review provider terms and the handling of study materials before introducing an optional external AI integration. Preserve [Daymark Study v1](docs/study-import.md) and the external AI import workflow.

## Android distribution

Keep GitHub Releases as the download channel. Preserve the package ID `dev.daymark.daymark` and the release signing key across updates. Follow the [Android developer verification rollout](https://developer.android.com/blog/posts/android-developer-verification-2027), which starts expanding globally in January 2027. Evaluate Android Developer Console eligibility, fees and permitted distribution before registering. The limited account is for up to 50 authorized devices. Full distribution requires identity verification and may require a registration fee. [Account types and requirements](https://developer.android.com/developer-verification/guides/faq)

## Hosted access and device storage

Continue preparing Google sign-in for the hosted workspace once the operator, policies and authorization are confirmed. Calendar and Tasks stay paused until their approvals are in place.

Evaluate an account-free workspace that starts empty and stores tasks, study data and review history on the device. For the Web version, use persistent browser storage scoped to the local workspace. Keep it separate from samples and from signed-in workspaces, with no automatic upload. Include export and import so users can recover their data after browser storage is cleared or move to another device.

Core, Planning, Habits, Focus, Notes, Study, Statistics, Integrations and Extensions share the existing storage and sync boundaries. Audio, device activity and Automation are future modules. Spotify, Apple Music, local audio, Discord, GitHub activity and cross-device summaries need explicit platform permission and private storage designs. [Plugin API](docs/plugin-api.md)

Android work includes adaptive layouts, widgets, sharing, predictive back, notifications and larger screens. Windows work includes keyboard navigation, windowing, the mini timer and the notification area. Web work includes responsive layouts, browser file handling and a review of installable PWA behavior. Native Apple tools and Swift contributions are welcome when that work begins.
