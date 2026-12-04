# Hosted Daymark privacy policy draft

Review copy. Awaiting confirmed operator, contact and retention schedule.

## Operator and storage

The official Daymark service uses a self-managed PostgreSQL database, Supabase Auth, PostgREST and a Google integration service in Oracle Cloud's Japan East (Tokyo) region. TODO Confirm the operator's legal name, a contact for privacy requests, and whether any backups are kept outside that region. The public demo uses sample data on the device and has no workspace account.

## What the service handles

Google sign-in provides an account identifier and basic profile information. Daymark stores planning records, settings, notes, focus history, learning materials and review history for the signed-in account. The local device caches data and pending changes so they can sync again when connected. App data is used to deliver and maintain the workspace. Advertising and analytics are not part of the service.

Calendar and Tasks require separate permission. When available and connected, Daymark stores the selected Google records and the references needed to match them with Daymark records. Provider tokens are encrypted in server storage. Google integration data is used for account-requested sync and connection management. TODO Review the disclosure against Google's user data policy after the OAuth scopes and availability are confirmed.

The AI import screen creates a prompt and reads files or text supplied by the user. Users choose whether to send anything to an external AI service. Daymark makes no automatic AI request.

## Access, export and deletion

Settings can export current workspace data and study history as JSON, or a limited CSV. Study can also export decks. Account deletion removes the app account, associated records and the local cache on the current device through the app, and disconnects Google. Original Google Calendar and Tasks records are kept. Other devices should sign out and clear their caches. TODO Confirm deletion timing, backup expiry, verification for privacy requests and contact procedure.

## Operational records

Protected routes avoid access logging with OAuth parameters. Service and system logs may contain operational events and network information. TODO Confirm which events are retained, who can access them, the retention schedule and incident response contact.
