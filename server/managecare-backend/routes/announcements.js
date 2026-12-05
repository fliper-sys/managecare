/**
 * Announcements shown on the dashboard carousel. Any signed-in user can read
 * what is live for their business type; writing is admin-only (routes/admin.js).
 */
const express = require('express');
const { asyncHandler } = require('../middleware/validation');

// Shared with routes/admin.js so both agree on what "live" means.
const LIVE_SQL = `
  is_active = true
  AND starts_at <= NOW()
  AND (expires_at IS NULL OR expires_at > NOW())
`;

module.exports = function (pool) {
  const router = express.Router();

  // GET /api/announcements/active?businessType=retail
  router.get('/active', asyncHandler(async (req, res) => {
    const type = String(req.query.businessType || '').trim().toLowerCase();
    const result = await pool.query(`
      SELECT id, title, body, kind, pinned, priority, starts_at, expires_at
      FROM app_announcements
      WHERE ${LIVE_SQL}
        AND (cardinality(audience) = 0 OR $1 = ANY(audience))
      ORDER BY pinned DESC, priority DESC, created_at DESC
      LIMIT 10
    `, [type]);
    res.json({ data: result.rows, serverTime: new Date().toISOString() });
  }));

  return router;
};
module.exports.LIVE_SQL = LIVE_SQL;
