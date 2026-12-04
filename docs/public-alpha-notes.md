# Daymark 0.3.0-alpha.1

Daymark is a workspace for planning, focus, notes and spaced-repetition study.

- Modular Workspace adds feature controls and customizable navigation, an installable Web application, and declarative extensions.
- Study adds timed sessions, local card attachments, review-preserving card updates and plan imports.

- The official candidate discovers its public client configuration during packaging and opens at Google sign-in. The demo uses sample data and can run without an account or network.
- Linked Calendar and Tasks are managed separately from sign-in. The official candidate pauses both integrations while their OAuth status is reviewed.
- Export current workspace data and study history as JSON or save a CSV summary. Deck content also exports from Study.
- Account deletion prevents in-flight sync from recreating the cleared device cache.
- The server candidate adds per-account storage limits and an indexed incremental polling path. An older self-hosted server can still use the existing records API.
- Imported Classroom assignments remain ordinary tasks. Classroom integrations were retired in 0.2.0.

The desktop MSI and executable are unsigned. Verify each candidate against its SHA-256 manifest. Android release APKs require the existing Daymark signing certificate.
