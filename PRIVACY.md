# Privacy

Daymark has no advertising or analytics. A regular build uses your configured Supabase deployment to authenticate and store planning records, settings and timer history. It keeps a secure device cache for session restoration, offline reads and changes awaiting sync.

Study decks, review history, settings and study sessions are private to the signed-in Daymark account. AI import shares nothing automatically. The user copies a prompt, chooses what to upload to an AI service, and imports the resulting text or file into Daymark. The deck export contains study content and optional source references.

Google authentication uses Supabase Auth. Calendar and Tasks permissions are separate and optional. If you connect a service, Daymark exchanges the supported records and maintains a mapping between the records on each side. API tokens are encrypted in server storage. Disconnecting revokes the app’s linked Google authorization when credentials are available. Deleting the app account removes app records and disconnects the services while retaining the original Google Calendar and Tasks records.

If you enable a home-screen widget, a limited snapshot appears on the device’s home screen and clears when you sign out. If you designate this device for focus notifications, the device displays timer notifications subject to your settings.

The workspace JSON export includes current records, study history and settings. The CSV is a summary. Separate focus-session history, note revisions, authentication credentials and full backup and restore are outside the export.

This file describes the software. The [hosted policy draft](docs/hosted-privacy-draft.md) is being reviewed separately and needs confirmed operator, contact and retention details before it can serve as a policy for the hosted service.
