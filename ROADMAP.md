# Roadmap

These priorities guide contributions and do not assign a release date.

| Priority | Scope |
| --- | --- |
| P0 · Public Alpha | Audit source and packages, verify account isolation and OAuth, finish documentation and produce Web, Windows and Android candidates. Assess hosted access separately. |
| P1 · Platform experience | Improve Android one-handed use, Windows keyboard and tray workflows and iPad browser behavior. Add more Home customization, feature controls and offline and restore coverage. |
| P2 · Learning and planning | Improve AI-assisted imports, exam plans, lesson schedules, subject views, review of mistakes and calendar scheduling. |
| P3 · Extensions | Define permissions, a manifest, event APIs and a declarative SDK before opening an extension registry. External code execution depends on isolation and explicit capability checks. |
| P4 · Audio and activity | Explore device-local app usage, ambient audio, local music and opt-in activity sync. Device activity remains local by default. |
| P5 · Platforms | Explore native iOS, iPadOS, macOS, Linux and wearables. Apple work requires platform build, signing and device review. |
| P6 · Hosted AI and sustainability | Explore direct image and PDF import, card and answer generation with more than one AI provider, user-supplied API keys, generation quotas and monthly budget limits. Keep core study features ad-free and support independent AI configuration for self-hosts. Optional rewarded ads are one future funding option. |

Before adding hosted AI or ads, review how minors' information and learning materials would be sent to providers. Review provider terms, advertising policies and operating agreements. Preserve [Daymark Study v1](docs/study-import.md) and the external AI import workflow.

Keep Core, Planning, Focus, Notes, Study and Activity on shared auth, sync, settings and design components. Add Audio, Automation and Extensions when their responsibilities have a clear boundary. Feature flags should preserve user records. Flutter AOT favors bundled modules and declarative extensions. Extensions must never receive authentication tokens or database administrator access.

Android work includes adaptive layouts, widgets, sharing, predictive back, notifications and larger screens. Windows work includes keyboard navigation, windowing, the mini timer and the notification area. Web work includes responsive layouts, browser file handling and a review of installable PWA behavior. Native Apple tools and Swift contributions are welcome when that work begins.
