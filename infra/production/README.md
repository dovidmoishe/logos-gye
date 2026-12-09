# Logos production

Caddy serves the public waitlist at / and the account workspace at /dashboard on withlogos.app and app.withlogos.app. Both hosts forward same-origin API requests to Nest. The DNS hostname exposes the device-authenticated DNS-over-HTTPS path. Only Caddy publishes container ports. The API issues email-code sessions and still verifies Supabase tokens from earlier builds. The iOS Release configuration targets the public API. Local Debug configuration can still use the Mac.

## Release

**Deploy Logos** starts automatically after push CI passes on `main`. Releases run one at a time. When a queued release starts, it checks that the tested commit is still at the tip of `main`. To retry a deployment, run **Deploy Logos** on `main` from GitHub Actions. The retry checks CI for that exact commit.

The workflow builds Linux images from the tested commit, publishes them to GHCR and passes their immutable digests to a forced SSH command. The production environment is limited to main. Its SSH key can invoke only the release script. The short-lived GitHub token authenticates the image pull. Database and SMTP credentials live on the VPS. The release checks service health before recording the image pair and attempts to restart the previous images if activation fails. Use backward-compatible database migrations because an image rollback cannot undo a schema change.

On the host, configuration lives in `/opt/logos/infra/production`. Run the following there:

```sh
docker compose --env-file .env --env-file images.env ps
docker compose --env-file .env --env-file images.env logs --tail 50 api
```

Compose, Caddy, AdGuard, backup units and the forced-command script are host configuration. After changing those files, sync them from a trusted operator machine and validate the Compose and Caddy configurations before applying. Recreate Caddy after replacing its bind-mounted file.

## Bootstrap and recovery

Install Docker Engine and Compose v2 on the VPS. Point the apex, app and dns hostnames at it. Copy this directory and its sibling adguard directory to `/opt/logos/infra`. Generate separate random 32-byte hex values for DB_PASSWORD and ADGUARD_DEVICE_SECRET in a root-only .env. Set API_IMAGE and DASHBOARD_IMAGE in images.env. Start the stack with the Compose command above using `up -d --wait`. On a new database the API runs migrations. Restore the six Scripture tables from the content-only backup into empty migrated tables in one transaction. Configure a dedicated restricted SSH key as shown by the release workflow, with a pinned host key in LOGOS_KNOWN_HOSTS.

Install the supplied systemd service and timer. Daily dumps go to /var/backups/logos on this host. Keep an encrypted copy and the resolver secret off-host for recovery from loss of the VPS. Restore into a fresh database with pg_restore --no-owner --no-acl --single-transaction and verify the result before switching the API.

## Mail

Set PARTNER_MAIL_FROM to the verified sender and SENVIOK_API_KEY in the root-only .env for HTTPS delivery. Recreate the API after a credential change. The worker shares the same queue and consent checks across HTTPS and SMTP. Deployments using SMTP can supply PARTNER_SMTP_URL instead. With neither credential configured, mail stays queued. The Logos OTP endpoints use the same sender settings. Release the API migration before updating the dashboard and iPhone clients.
