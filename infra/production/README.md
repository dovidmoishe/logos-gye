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

Configure the off-host backup and rehearse recovery before taking public signups.

## Mail

Set PARTNER_MAIL_FROM to the verified sender and SENVIOK_API_KEY in the root-only .env for HTTPS delivery. Recreate the API after a credential change. The worker shares the same queue and consent checks across HTTPS and SMTP. Deployments using SMTP can supply PARTNER_SMTP_URL instead. Production startup fails when neither credential is configured. The Logos OTP endpoints use the same sender settings. Release the API migration before updating the dashboard and iPhone clients.

## Public support and waitlist

1. Provision an inbox monitored by the pilot support team. Set `LOGOS_SUPPORT_EMAIL` in the production `.env`, then recreate the dashboard. Check the address on `/privacy` on both public hosts. Send an inbound test from an address your team controls and confirm a support operator can reply.
2. Give waitlist duties to an operator with existing production database access. Process removal requests from the signup inbox before preparing the announcement. Verify the requester can receive a reply at that address. To remove a signup without putting the address in shell history, run `./waitlist.sh remove`, paste the verified address, and press Enter. Remove that address from any pending export or provider audience too.
3. Export the cohort with `./waitlist.sh export 2026-12-09T12:00:00Z /root/logos-waitlist.csv`. Replace the date with the UTC cutoff for the announcement. The export creates a new private CSV. Open it only in the authorized email provider's import tool. Use a campaign that sends one message per address and keeps recipients private. Send a preview to an operator-controlled mailbox before sending the campaign.
4. Reuse the same campaign and cutoff if you have to retry. Once the provider has accepted the send, run `./waitlist.sh clear-notified` with the same cutoff, then remove the CSV and imported audience. Keep only the cutoff, campaign ID, and completion date in the operations record. Signups newer than the cutoff remain for a later announcement. The API worker expires signups one year after collection.

## Verify mail

Production startup requires a configured sender and one transport. The dashboard readiness check renders the privacy page. The API readiness check queries the database. With SMTP, it also verifies the server connection and configured authentication without sending a message. It caches the probe for 15 seconds.

Two consecutive service-wide failures within five minutes make the API readiness check return 503. A successful send or five minutes without another service-wide failure clears the degraded state. Service-wide failures include SMTP connection and authentication errors and Senviok connection errors, HTTP 401, HTTP 429, and HTTP 5xx. Other mail rejections still appear in delivery logs. The Senviok readiness check uses real send results and needs only the send permission. A fresh process has no Senviok send history, so confirm delivery with the controlled mailbox before opening access.

Before inviting users, request and redeem a code for a controlled mailbox. Then invite a second controlled mailbox and accept the agreement. Verify a report notification for a controlled agreement after its first eligible reporting week. Monitor API logs for `Sign-in email delivery failed`, `Partner email deferred`, and `Partner mail worker will retry`. The worker retries partner sends automatically. Use the mail provider's rejected-send and bounce alerts to detect delivery problems that an API readiness check cannot see.

## Configure off-host backup and rehearse recovery

1. Install `age` and `rclone` on the host. Generate an age key on the recovery machine. Save its identity and the DNS resolver secret in the recovery vault. Copy only the age public recipient to the backup host.
2. Create a restricted rclone configuration for an off-host object store and protect the file with mode 600. Give the backup credentials permission to write and read backups for verification. Use object lifecycle rules to expire encrypted archives after seven days. Set `LOGOS_BACKUP_RECIPIENT`, `LOGOS_BACKUP_REMOTE` and `RCLONE_CONFIG` in the root-only `/etc/logos/backup.env`. For example, the remote can be `logos-archive:logos-production/database`.
3. Create a daily heartbeat in the team's external monitor with a 26-hour deadline. Store its private HTTPS success URL as `LOGOS_BACKUP_HEARTBEAT_URL` in `/etc/logos/backup.env`. Run `systemctl daemon-reload` and enable `logos-backup.timer` with `--now`. Run `systemctl start logos-backup.service` and check its journal. The script sends the heartbeat after reading the encrypted backup back from the remote and comparing every byte. Confirm the monitor received it and that a missed heartbeat alerts the on-call operator. A rejected heartbeat marks the job failed and preserves the verified backup. Remove legacy plaintext backups after verifying the remote backup and the restore below.
4. For immediate failure notifications, set `LOGOS_BACKUP_ALERT_TO` to the monitored operator inbox in `/etc/logos/backup.env`. Install `logos-backup-alert@.service` alongside the backup unit and `backup-alert.cjs` in the production directory. Reload systemd. To test the notification, run `systemd-run --collect --unit=logos-backup-alert-drill --property=OnFailure=logos-backup-alert@drill.service /usr/bin/false`. Confirm the labeled test email arrives. This alert uses the running API container's mail transport. The external heartbeat covers a host or mail outage.
5. On the recovery machine, download an encrypted backup to a private working directory. Restore it into an empty disposable PostgreSQL database with pgvector available. Use the real recovery identity and record the result before launching.

   ```sh
   set -o pipefail
   age --decrypt --identity /secure/logos-recovery.key logos-TIMESTAMP.dump.age |
     pg_restore --exit-on-error --single-transaction --no-owner --no-acl --dbname "$LOGOS_RESTORE_DATABASE_URL"
   psql "$LOGOS_RESTORE_DATABASE_URL" -X -v ON_ERROR_STOP=1 -c \
     'select (select count(*) from accounts) as accounts,
             (select count(*) from devices) as devices,
             (select count(*) from account_agreements) as agreements,
             (select count(*) from waitlist) as waitlist;'
   ```

6. Compare the recovered rows with the expected snapshot. Restore the resolver secret to the recovered environment before testing DNS. Process removals and reconcile completed waitlist campaigns before sending email from the recovered environment. Remove the disposable database and downloaded archive when the drill is complete.

### Account deletion

Set `SUPABASE_SERVICE_ROLE_KEY` in the API host's root-only `.env` for the project configured by `SUPABASE_URL`. Deleting an imported or older account checks and removes its legacy identity before clearing local data. If that operation fails, the deletion can be retried without losing the account session. New accounts created with Logos email codes after the native-identity migration do not use the legacy provider.
