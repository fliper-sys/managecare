/**
 * Customer credit API for ManageCare (retail pay-later).
 * Every route is for owners and managers. Credit sales themselves are
 * written by POST /api/sales (credit_amount) in the sale's transaction.
 */
const express = require('express');
const router = express.Router();
const { asyncHandler } = require('../middleware/validation');
const { requireBusinessMembership } = require('../middleware/auth');

function isManager(req) {
  const m = req.businessMembership || {};
  const role = String(m.role || '').trim().toLowerCase();
  return !!m.is_owner || ['owner', 'admin', 'sub_admin', 'manager'].includes(role);
}

const BAL = `COALESCE(SUM(CASE WHEN l.entry_type = 'charge' THEN l.amount ELSE -l.amount END), 0)`;

module.exports = function (pool) {
  router.use('/:businessId', requireBusinessMembership(pool));
  // Cashiers need this at the till: how much credit one customer has left.
  // It returns only the limit and the balance, nothing else.
  router.get('/:businessId/room/:customerId', asyncHandler(async (req, res) => {
    const { businessId, customerId } = req.params;
    const r = await pool.query(
      `SELECT c.credit_limit, ${BAL} AS balance
       FROM customers c
       LEFT JOIN customer_ledger l ON l.customer_id = c.id AND l.business_id = c.business_id
       WHERE c.id = $1 AND c.business_id = $2
       GROUP BY c.id`,
      [customerId, businessId]
    );
    if (!r.rows.length) return res.status(404).json({ error: 'Customer not found' });
    const limit = Number(r.rows[0].credit_limit) || 0;
    const balance = Number(r.rows[0].balance) || 0;
    res.json({ limit, balance, room: Math.max(0, limit - balance) });
  }));

  router.use('/:businessId', (req, res, next) => {
    if (!isManager(req)) {
      return res.status(403).json({ error: 'Credit is for owners and managers only' });
    }
    next();
  });

  // Customers with a balance or a limit, plus totals.
  router.get('/:businessId/customers', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const r = await pool.query(
      `SELECT c.id, c.name, c.phone, c.credit_limit,
              ${BAL} AS balance
       FROM customers c
       LEFT JOIN customer_ledger l ON l.customer_id = c.id AND l.business_id = c.business_id
       WHERE c.business_id = $1
       GROUP BY c.id
       HAVING ${BAL} > 0 OR c.credit_limit > 0
       ORDER BY ${BAL} DESC, c.name`,
      [businessId]
    );
    res.json({ data: r.rows });
  }));

  // Full ledger for one customer (oldest first so the app can allocate payments).
  router.get('/:businessId/customers/:customerId', asyncHandler(async (req, res) => {
    const { businessId, customerId } = req.params;
    const c = await pool.query(
      'SELECT id, name, phone, credit_limit FROM customers WHERE id = $1 AND business_id = $2',
      [customerId, businessId]
    );
    if (!c.rows.length) return res.status(404).json({ error: 'Customer not found' });
    const l = await pool.query(
      `SELECT id, sale_id, entry_type, amount, method, note, due_date, created_by_name, created_at
       FROM customer_ledger WHERE business_id = $1 AND customer_id = $2
       ORDER BY created_at ASC`,
      [businessId, customerId]
    );
    res.json({ customer: c.rows[0], ledger: l.rows });
  }));

  async function addEntry(req, res, type) {
    const { businessId, customerId } = req.params;
    const amount = Number.parseFloat(req.body.amount);
    if (!Number.isFinite(amount) || amount <= 0) {
      return res.status(400).json({ error: 'Amount must be greater than zero' });
    }
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const c = await client.query(
        'SELECT id FROM customers WHERE id = $1 AND business_id = $2 FOR UPDATE',
        [customerId, businessId]
      );
      if (!c.rows.length) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Customer not found' });
      }
      const b = await client.query(
        `SELECT ${BAL} AS bal FROM customer_ledger l WHERE l.business_id = $1 AND l.customer_id = $2`,
        [businessId, customerId]
      );
      const owed = Number(b.rows[0].bal);
      if (amount > owed + 0.005) {
        await client.query('ROLLBACK');
        return res.status(409).json({ error: 'Amount is more than the customer owes', owed });
      }
      const ins = await client.query(
        `INSERT INTO customer_ledger (business_id, customer_id, entry_type, amount, method, note, created_by, created_by_name)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING *`,
        [businessId, customerId, type, amount, req.body.method || null,
         req.body.note || null, req.user.id, req.body.by_name || req.body.byName || null]
      );
      await client.query('COMMIT');
      res.status(201).json({ entry: ins.rows[0], balance: owed - amount });
    } catch (e) {
      await client.query('ROLLBACK');
      throw e;
    } finally {
      client.release();
    }
  }

  router.post('/:businessId/customers/:customerId/payments',
    asyncHandler((req, res) => addEntry(req, res, 'payment')));
  router.post('/:businessId/customers/:customerId/write-off',
    asyncHandler((req, res) => addEntry(req, res, 'write_off')));

  router.put('/:businessId/customers/:customerId/limit', asyncHandler(async (req, res) => {
    const { businessId, customerId } = req.params;
    const limit = Number.parseFloat(req.body.credit_limit ?? req.body.creditLimit);
    if (!Number.isFinite(limit) || limit < 0) {
      return res.status(400).json({ error: 'Limit must be zero or more' });
    }
    const r = await pool.query(
      'UPDATE customers SET credit_limit = $1, updated_at = NOW() WHERE id = $2 AND business_id = $3 RETURNING id, credit_limit',
      [limit, customerId, businessId]
    );
    if (!r.rows.length) return res.status(404).json({ error: 'Customer not found' });
    res.json(r.rows[0]);
  }));

  return router;
};
