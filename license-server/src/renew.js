// Eligibility, credit and consumption share one SQLite write transaction.
export async function redeemDuration(db, targetDigest, sourceDigest, device) {
  await db.prepare(`
    INSERT INTO license_renewals (source_id, target_id, device, seconds, redeemed_at)
    SELECT s.id, t.id, d.device,
           MIN(s.lifetime, COALESCE(s.expires - unixepoch(), s.lifetime)), unixepoch()
      FROM licenses t JOIN devices d ON d.license = t.id
      CROSS JOIN licenses s
     WHERE t.digest = ? AND s.digest = ? AND d.device = ? AND d.blocked = 0
       AND t.revoked = 0 AND t.expires > unixepoch()
       AND s.id <> t.id AND s.revoked = 0
       AND (s.expires IS NULL OR s.expires > unixepoch())
       AND NOT EXISTS (SELECT 1 FROM devices WHERE license = s.id)
       AND NOT EXISTS (SELECT 1 FROM patch_mode WHERE started IS NOT NULL)
    ON CONFLICT(source_id) DO NOTHING
  `).bind(targetDigest, sourceDigest, device).run();

  // A retry after a lost response reads the same receipt without crediting again.
  return db.prepare(`
    SELECT t.expires - unixepoch() AS remaining
      FROM license_renewals r JOIN licenses t ON t.id = r.target_id
      JOIN licenses s ON s.id = r.source_id
      JOIN devices d ON d.license = t.id AND d.device = r.device
     WHERE t.digest = ? AND s.digest = ? AND r.device = ?
       AND d.blocked = 0 AND t.revoked = 0 AND t.expires > unixepoch()
  `).bind(targetDigest, sourceDigest, device).first();
}
