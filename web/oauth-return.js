// Capture a PKCE return before the Flutter router normalizes the URL.
if (window.location.pathname === "/auth/callback") {
  window.daymarkOAuthReturn = window.location.href;
}
