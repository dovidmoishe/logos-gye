# Contributing to Logos

## Set up development

Use Node.js 22.16 or later and Docker Compose for dashboard and API work. Run these commands from the repository root.

```sh
npm ci
docker compose -f infra/compose.yaml up -d --wait postgres
npm run dev
```

Open [the local dashboard](http://localhost:3000). Use [the demo](http://localhost:3000/demo) to try partner invitations with fictional addresses.

For native changes, follow the platform setup guide. [iOS](apps/ios/README.md) · [Android](apps/android/README.md)

## Verify your change

- For dashboard or API changes, run `npm test` and `npm run build` from the repository root. Keep the local PostgreSQL service running for the API tests.
- If you edit `apps/api/src/db/schema.ts`, run `npm run db:generate -w @logos/api`. Review and include the generated migration.
- For iOS changes, build the `Logos` scheme for an iOS simulator. Use the device checks when changing protection or DNS behavior. [iOS guide](apps/ios/README.md)
- For Android changes, run `./gradlew assembleDebug testDebugUnitTest lintDebug` from `apps/android`. [Android guide](apps/android/README.md)

Use synthetic accounts and test sites when you verify protection, reporting, or email behavior. Keep real email addresses, device credentials, and browsing details out of issues and pull requests.

## Submit a pull request

1. Create a branch from `main` and keep the change focused on one outcome.
2. Format each commit subject as `type(scope): message`. Use a lowercase imperative message, as in `fix(protection): clarify when the dns profile is active`.
3. Open a pull request against `main`. Describe what changed, how you verified it, and any checks that still need a physical device.

Report security or privacy issues privately at [support@withlogos.app](mailto:support@withlogos.app).
