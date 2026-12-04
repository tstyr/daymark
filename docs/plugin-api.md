# Plugin API 1

A plugin is a JSON manifest of built-in contributions. Daymark reads at most 4 KiB per manifest and loads up to four manifests per profile. The runtime checks Daymark's version, platform, dependency versions, enabled state and explicit permission grants each time it selects contributions. A manifest declares a minimum inclusive and maximum exclusive Daymark version. A missing, disabled or cyclic dependency prevents the plugin from contributing.

| Permission | Contribution | Behavior |
| --- | --- | --- |
| `theme` | Accent color in `#RRGGBB` | Offers a selectable pair of contrast-adjusted accents for light and dark contexts. |
| `homeWidget` | `openTaskCount` | Lets Daymark display an incomplete task count on Today. |
| `taskTemplate` | Task title | Lets the user create one task after confirming the title. |
| `studyPreset` | Prompt instructions | Opens the existing import screen with these instructions. |
| `focusNotification` | Notice text | Shows at most one in-app notice per local timer start, with a 20-second cooldown. |

The host executes these fixed operations. There is no plugin code execution or direct access to records, authentication, filesystem, network, preferences, or other plugins. Text is rendered as text. Installing or replacing a manifest does not grant permissions. Safe mode pauses all plugin contributions. Removing a plugin removes its manifest and grants. Tasks and other records a user created with it remain ordinary workspace records.

Future API revisions can add navigation and commands, settings, scoped private storage and mediated record operations. An event subscription API can extend timer starts to task changes, scheduled event boundaries, timer pause and end, study lifecycle and card grading. Future capabilities require separate permission checks and a bounded, deduplicated event queue. Plugins cannot supply arbitrary executables, timers, RPC calls or network destinations with this API.
