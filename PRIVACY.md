# Privacy

Daymark has no advertising or analytics. A regular build uses your configured Supabase deployment to authenticate and store planning records, settings and timer history. It keeps a secure device cache for session restoration, offline reads and changes awaiting sync.

Google authentication uses Supabase Auth. Calendar and Tasks permissions are separate and optional. If you connect a service, Daymark exchanges the supported records and maintains a mapping between the records on each side. API tokens are encrypted in server storage. Disconnecting revokes the app’s linked Google authorization when credentials are available. Deleting the app account removes app records and disconnects the services while retaining the original Google Calendar and Tasks records.

The optional Google Classroom connection imports published assignments from active classes in which you are a student, including deadlines, attachment references, and your current submission status. You can connect a different Google account from the one you use to sign in to Daymark. Connect Classroom PDF preview separately with your Classroom account to open Drive PDFs attached to those assignments. Daymark requests Drive read access and uses it to stream only the selected attachment from an imported assignment. Daymark does not save the PDF content to its database. Disconnecting Classroom removes the imported assignments and both Classroom connections from Daymark.

If you enable a home-screen widget, a limited snapshot appears on the device’s home screen and clears when you sign out. If you designate this device for focus notifications, the device displays timer notifications subject to your settings.

This file describes the software. An operator publishing a build should supply a policy that identifies the service operator and covers its hosting, retention, contacts and data handling.
