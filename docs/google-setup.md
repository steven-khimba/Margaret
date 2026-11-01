# Read-only Gmail pilot

The current pilot supports connecting one Gmail account per business, viewing metadata and summaries for up to ten recent inbox messages, and explicitly importing a selected message as an enquiry. It does not send mail, create Gmail drafts, change labels, delete messages or read Calendar. Automatic background watching and enquiry classification are not implemented yet.

## Google Cloud setup

1. Select or create a Google Cloud development project and enable the Gmail API.
2. Configure Google Auth Platform branding/audience for an external app in Testing. Add the intended pilot mailbox to Test users. Personal Gmail accounts require an external audience.
3. Add only `https://www.googleapis.com/auth/gmail.readonly` to the requested scopes.
4. Create an OAuth client of type **Web application**. Add this exact authorised redirect URI: `http://127.0.0.1:8787/oauth/google/callback`.
5. Place `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` in the untracked root `.env` file. The configured pilot mailbox is already stored locally in `GOOGLE_TEST_MAILBOX`. Never paste the secret into chat or commit it.
6. Restart the API, open the workspace → Settings → Google Workspace → Connect, and complete Google's account/consent screen.
7. Return to Settings, verify the connected email address, then choose Check recent mail. Import only the messages intended for the test business.

A Google OAuth app in Testing can require reconnection as its test authorisation expires. The application handles access-token refresh but does not bypass Google's consent or production verification requirements.

Local development generates its credential encryption key in `.data/token-key`, with restrictive file permissions. This development key lives beside local data and must not be treated as production key management. In Cloudflare, configure TOKEN_KEY as a separate secret and keep credentials encrypted in the database. Rotating that key currently requires reconnecting mailboxes.

The callback verifies a browser cookie, a one-time expiring state record, PKCE, current business-owner membership, granted scope and the configured mailbox. Each consent flow uses its own state-bound cookie, so an old response cannot clear a fresh flow’s cookie. Consent starts, final callback persistence and disconnect serialize on the business row. The pending state is consumed only in the final transaction; disconnect deletes all pending states for that business, so a provider response arriving afterwards cannot restore access. Owner membership is rechecked at final persistence. OAuth credentials are never sent to the browser. Repeated message imports are deduplicated by Gmail message ID within the business.

Remove stored Gmail access deletes Margaret's stored credentials. To revoke the underlying Google grant as well, remove the app from Google Account → third-party connections.

## Verified boundary

The connection and import tests use mocked Google responses. They verify state/cookie checks, PKCE setup, token encryption, callback replay rejection and idempotent import. They do not prove that a Google Cloud project is configured, that consent is approved, or that the pilot account has been connected.

Sources: [Google web-server OAuth](https://developers.google.com/identity/protocols/oauth2/web-server), [Gmail message listing](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.messages/list), [Gmail profile](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users/getProfile).
