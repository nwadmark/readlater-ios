# ReadLater web contract

Reviewed [nwadmark/readlater at 636c737](https://github.com/nwadmark/readlater/tree/636c73738282f9faf369f74e6b093cc20fdde89e) before building the iOS client.

## Reading and capture

- Home (app/page.tsx, components/add-link-form.tsx) accepts a URL and optional title, supplies a scheme, handles duplicate feedback and shows the three newest links. lib/fetch-title.ts tries an HTML title with a five second timeout for HTTP(S) when the title is blank. Failure still permits saving.
- The library filters title and URL locally, offers list and grid layouts and groups newest first within collapsible To Read, In Progress and Finished sections. Opening via LinkOpener advances SAVED to IN_PROGRESS and opens a new tab. Finished stays finished. Links support status, title and delete actions. The detail route presents the source, date, status and optional synopsis.
- The visual vocabulary is light headings, neutral paper and thin dividers, small source labels and blue actions.

## Persistence and identity

prisma/schema.prisma targets Postgres (Neon). Link has a string id (UUID on creation), url, nullable title and synopsis, status (SAVED, IN_PROGRESS, FINISHED), required ownerKey, nullable userId pointing to User, createdAt and updatedAt. The unique pair is url and ownerKey, so one account may already have duplicates from different browsers. Status edits on web do not explicitly advance updatedAt. A timestamp cursor alone would miss changes and deletions.

middleware.ts issues a ten-year HTTP-only SameSite Lax readlater_owner_key UUID, secure in production. lib/owner-key.ts falls back to a per-request UUID if missing. Anonymous access requires both this key and null userId. NextAuth's Google provider uses the Prisma adapter with User, Account, Session and VerificationToken. The session callback exposes User.id. Signed-in queries use that id. Account uniquely pairs provider with providerAccountId. No automatic guest merge appears in the inspected code.

## Mobile boundary

app/actions.ts exports server actions createLink, listLinks, getLink, updateLinkStatus, updateLinkTitle and deleteLink. Reads and mutations scope by identity and mutations revalidate affected pages. app/api/auth/[...nextauth] handles browser auth. There is no stable JSON link API or native token exchange.

The separate mobile service verifies Google ID tokens and matches the Google subject to Account. It uses existing tables and checks ownership on every operation. It never accepts a user ID or owner key as proof of identity. Guest data stays on device. Refresh uses full snapshots and writes use field patches to avoid replacing unrelated web edits. No migrations, browser session extraction, page scraping or changes to the web deployment are required. The web UI sees committed changes on its next server read.
