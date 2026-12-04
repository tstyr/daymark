# Privacy

Daymark has no advertising or analytics. Local Workspace saves records, focus history, preferences and study attachments to the app's private storage on Windows and Android, or to IndexedDB in the current browser profile and origin. Daymark does not apply database encryption to Local Workspace. Device and browser protections depend on your environment. Local Workspace does not send its contents to a server. The Web edition can still fetch app files and updates, and links you open connect to their destinations.

Cloud Workspace uses the configured Supabase deployment for authentication and sync. It keeps a device cache for session restoration, offline reads and queued changes. Demo Workspace keeps temporary sample data in memory.

Study decks, review history, settings and study sessions are private to the signed-in Daymark account. AI import shares nothing automatically. The user copies a prompt, chooses what to upload to an AI service, and imports the resulting text or file into Daymark. The deck export contains study content and optional source references.

Google authentication uses Supabase Auth. Calendar and Tasks permissions are separate and optional. If you connect a service, Daymark exchanges the supported records and maintains a mapping between the records on each side. API tokens are encrypted in server storage. Disconnecting revokes the app’s linked Google authorization when credentials are available. Deleting the app account removes app records and disconnects the services while retaining the original Google Calendar and Tasks records.

If you enable a home-screen widget, a limited snapshot appears on the device’s home screen. Signing out or switching workspaces clears the previous workspace’s snapshot. Device focus notifications follow your settings.

The workspace JSON export includes current records, study history and settings. The CSV is a summary. JSON omits study attachments, separate focus history, cloud note revisions and authentication credentials. Local data can be deleted from Settings. See [Local Workspace](docs/local-workspace.md) for the import formats and their limits.

This file describes the software. The [hosted policy draft](docs/hosted-privacy-draft.md) is being reviewed separately and needs confirmed operator, contact and retention details before it can serve as a policy for the hosted service.
