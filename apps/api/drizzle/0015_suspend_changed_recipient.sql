-- Old sessions can still carry a formerly verified address. A round trip back to that
-- address must not revive an agreement or a queued notice from before the change.
CREATE FUNCTION suspend_changed_recipient() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  WITH suspended AS (
    UPDATE account_agreements
       SET reporting_device = NULL, gap_device = NULL,
           owner_gap_at = NULL, partner_gap_at = NULL, gap_seen_at = NULL,
           gap_status = NULL, gap_notice = NULL, gap_notice_at = NULL,
           owner_alerts_at = NULL, partner_alerts_at = NULL, last_alert_at = NULL
     WHERE recipient = NEW.id AND status IN ('Pending', 'Connected')
       AND invite_address <> NEW.username
     RETURNING id
  )
  DELETE FROM partner_mail WHERE agreement_id IN (SELECT id FROM suspended);
  RETURN NEW;
END;
$$;
--> statement-breakpoint
CREATE TRIGGER suspend_changed_recipient
AFTER UPDATE OF username ON accounts
FOR EACH ROW WHEN (OLD.username IS DISTINCT FROM NEW.username)
EXECUTE FUNCTION suspend_changed_recipient();
