CREATE TABLE license_renewals (
  source_id INTEGER PRIMARY KEY,
  target_id INTEGER NOT NULL,
  device TEXT NOT NULL,
  seconds INTEGER NOT NULL CHECK (seconds > 0),
  redeemed_at INTEGER NOT NULL,
  CHECK (source_id <> target_id)
);

CREATE TRIGGER redeem_license_duration AFTER INSERT ON license_renewals
BEGIN
  UPDATE licenses SET expires = expires + NEW.seconds WHERE id = NEW.target_id;
  UPDATE licenses SET revoked = 1 WHERE id = NEW.source_id;
END;
