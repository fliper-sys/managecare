/**
 * Fuel pump API routes for ManageCare.
 * Pump configuration (CRUD), daily meter-reading reconciliation uploads,
 * the dispute-review workflow, and the append-only adjustment audit log.
 */
const express = require('express');
const { requireFields, asyncHandler } = require('../middleware/validation');
const { requireBusinessReadAccess, requireBusinessOwner } = require('../middleware/auth');

async function sendBadgeAccountability(pool, req, res, businessId, badgeId) {
  const badgeResult = await pool.query(
    `SELECT COALESCE(SUM(remaining_quantity), 0)::numeric AS badge_expected_balance,
            COUNT(*)::integer AS badge_count
     FROM petroleum_badge_batches
     WHERE business_id = $1 AND ($2::text IS NULL OR id::text = $2)`,
    [businessId, badgeId]
  );
  if (badgeId && badgeResult.rows[0].badge_count === 0) {
    return res.status(404).json({ error: 'Petroleum badge not found' });
  }

  const productsResult = await pool.query(
    `SELECT i.id AS product_id, i.name AS product_name, i.unit,
       COALESCE(SUM(b.remaining_quantity), 0)::numeric AS expected_quantity,
       d.actual_quantity, d.measured_at AS last_measured_at,
       d.recorded_by, d.recorded_by_name, d.note,
       CASE WHEN d.actual_quantity IS NULL THEN NULL
            ELSE d.actual_quantity - COALESCE(SUM(b.remaining_quantity), 0) END AS variance
     FROM inventory i
     LEFT JOIN petroleum_badge_batches b
       ON b.business_id = i.business_id AND b.product_id = i.id
     LEFT JOIN LATERAL (
       SELECT * FROM petroleum_tank_dips x
       WHERE x.business_id = i.business_id AND x.product_id = i.id
       ORDER BY x.measured_at DESC LIMIT 1
     ) d ON true
     WHERE i.business_id = $1
       AND LOWER(CONCAT_WS(' ', i.category, i.name, i.unit))
           ~ '(fuel|petrol|diesel|kerosene|petroleum|pms|ago|dpk|gas)'
     GROUP BY i.id, i.name, i.unit, d.actual_quantity, d.measured_at,
              d.recorded_by, d.recorded_by_name, d.note
     ORDER BY i.name`,
    [businessId]
  );

  const paymentResult = await pool.query(
    `WITH allocated_items AS (
       SELECT s.id AS sale_id, si.id AS sale_item_id, s.final_amount,
              s.payment_method, s.payment_breakdown, si.total AS item_total,
              a.badge_id, a.quantity, a.allocated_quantity
       FROM sales s
       JOIN sale_items si ON si.sale_id = s.id
       LEFT JOIN LATERAL (
         SELECT item->>'badge_id' AS badge_id,
                NULLIF(item->>'quantity', '')::numeric AS quantity,
                SUM(NULLIF(item->>'quantity', '')::numeric) OVER () AS allocated_quantity
         FROM jsonb_array_elements(
           CASE WHEN jsonb_typeof(si.badge_allocations) = 'array'
                THEN si.badge_allocations ELSE '[]'::jsonb END
         ) item
       ) a ON true
       WHERE s.business_id = $1 AND s.status = 'completed'
         AND LOWER(COALESCE(s.sale_type, '')) ~ '(fuel|petrol|pump|gas)'
     ), payment_rows AS (
       SELECT ai.*,
              COALESCE(NULLIF(component->>'method', ''), ai.payment_method, 'unknown') AS method,
              COALESCE(NULLIF(component->>'amount', '')::numeric, 0) AS component_amount
       FROM allocated_items ai
       CROSS JOIN LATERAL jsonb_array_elements(
         CASE WHEN jsonb_typeof(ai.payment_breakdown) = 'array'
                    AND jsonb_array_length(ai.payment_breakdown) > 0
              THEN ai.payment_breakdown
              ELSE jsonb_build_array(jsonb_build_object(
                'method', COALESCE(ai.payment_method, 'unknown'),
                'amount', COALESCE(ai.final_amount, 0)
              )) END
       ) component
       WHERE $2::text IS NULL OR ai.badge_id = $2
     )
     SELECT method,
       COALESCE(SUM(component_amount
         * COALESCE(item_total / NULLIF(final_amount, 0), 1)
         * COALESCE(quantity / NULLIF(allocated_quantity, 0), 1)), 0)::numeric AS amount
     FROM payment_rows GROUP BY method ORDER BY method`,
    [businessId, badgeId]
  );

  const depositResult = await pool.query(
    `SELECT d.id, d.depositor_name, d.deposit_date, d.deposit_time,
            d.bank_name, d.account_number, d.amount,
            CASE WHEN $2::text IS NULL THEN d.amount
                 ELSE COALESCE(SUM(a.amount), 0) END AS allocated_amount
     FROM petroleum_bank_deposits d
     LEFT JOIN petroleum_deposit_allocations a
       ON a.deposit_id = d.id
       AND ($2::text IS NULL OR a.badge_batch_id::text = $2)
     WHERE d.business_id = $1
     GROUP BY d.id
     ORDER BY d.deposit_date DESC, d.deposit_time DESC, d.created_at DESC`,
    [businessId, badgeId]
  );

  res.json({
    data: {
      badge_id: badgeId,
      badge_expected_balance: badgeResult.rows[0].badge_expected_balance,
      products: productsResult.rows,
      payment_methods: paymentResult.rows,
      bank_deposits: depositResult.rows,
    },
  });
}

module.exports = function(pool) {
  const router = express.Router();
  router.use('/:businessId', requireBusinessReadAccess(pool));

  // ---------- Pumps (configuration) ----------

  router.get('/:businessId/pumps', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { isActive } = req.query;
    let query = 'SELECT * FROM pumps WHERE business_id = $1';
    const params = [businessId];
    if (isActive === 'true') query += ' AND is_active = true';
    query += ' ORDER BY pump_number ASC';
    const result = await pool.query(query, params);
    res.json({ data: result.rows });
  }));

  router.post('/:businessId/pumps', requireFields('pump_number'), asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { id, pump_number, product_id, product_name, product_unit, product_price, model, serial_number, manufacturer, manufacture_year } = req.body;

    const result = await pool.query(
      `INSERT INTO pumps (id, business_id, pump_number, product_id, product_name, product_unit, product_price, model, serial_number, manufacturer, manufacture_year)
       VALUES (COALESCE($1::uuid, uuid_generate_v4()), $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
       ON CONFLICT (id) DO UPDATE SET
         pump_number = EXCLUDED.pump_number, product_id = EXCLUDED.product_id, product_name = EXCLUDED.product_name,
         product_unit = EXCLUDED.product_unit, product_price = EXCLUDED.product_price, model = EXCLUDED.model,
         serial_number = EXCLUDED.serial_number, manufacturer = EXCLUDED.manufacturer,
         manufacture_year = EXCLUDED.manufacture_year, updated_at = NOW()
       WHERE pumps.business_id = EXCLUDED.business_id
       RETURNING *`,
      [id || null, businessId, pump_number, product_id || null, product_name || null, product_unit || null,
       product_price || 0, model || null, serial_number || null, manufacturer || null, manufacture_year || null]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Pump not found in this business' });
    }
    res.status(201).json(result.rows[0]);
  }));

  router.put('/:businessId/pumps/:id', asyncHandler(async (req, res) => {
    const { businessId, id } = req.params;
    const { pump_number, product_id, product_name, product_unit, product_price, model, serial_number, manufacturer, manufacture_year, is_active } = req.body;

    const fields = [];
    const params = [];
    let paramIndex = 1;
    const set = (col, val) => { if (val !== undefined) { fields.push(`${col} = $${paramIndex++}`); params.push(val); } };
    set('pump_number', pump_number);
    set('product_id', product_id);
    set('product_name', product_name);
    set('product_unit', product_unit);
    set('product_price', product_price);
    set('model', model);
    set('serial_number', serial_number);
    set('manufacturer', manufacturer);
    set('manufacture_year', manufacture_year);
    set('is_active', is_active);

    if (fields.length === 0) return res.status(400).json({ error: 'No fields to update' });
    fields.push('updated_at = NOW()');
    params.push(id, businessId);

    const result = await pool.query(
      `UPDATE pumps SET ${fields.join(', ')} WHERE id = $${paramIndex++} AND business_id = $${paramIndex} RETURNING *`,
      params
    );
    if (result.rows.length === 0) return res.status(404).json({ error: 'Pump not found' });
    res.json(result.rows[0]);
  }));

  // ---------- Pump daily uploads ----------

  router.get('/:businessId/uploads', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { pumpId, from, to, isDisputed, status, workerId, limit, summary } = req.query;

    const uploadColumns = summary === 'true'
      ? `to_jsonb(p) - ARRAY[
          'shift_opening_cash_photo_url', 'shift_close_cash_photo_url',
          'opening_photo_url', 'closing_photo_url'
        ]`
      : 'to_jsonb(p)';
    let query = summary === 'true'
      ? `SELECT (${uploadColumns}) || jsonb_build_object(
                   'has_edits', EXISTS (
                     SELECT 1 FROM pump_upload_adjustments a
                     WHERE a.upload_id = p.id
                       AND (a.action = 'adjusted' OR a.changes <> '[]'::jsonb)
                   )
                 ) AS upload
          FROM pump_daily_uploads p WHERE p.business_id = $1`
      : `SELECT p.*,
                 EXISTS (
                   SELECT 1 FROM pump_upload_adjustments a
                   WHERE a.upload_id = p.id
                     AND (a.action = 'adjusted' OR a.changes <> '[]'::jsonb)
                 ) AS has_edits
          FROM pump_daily_uploads p WHERE p.business_id = $1`;
    const params = [businessId];
    let paramIndex = 2;
    if (pumpId) { query += ` AND pump_id = $${paramIndex++}`; params.push(pumpId); }
    if (status) { query += ` AND status = $${paramIndex++}`; params.push(status); }
    if (workerId) { query += ` AND worker_id = $${paramIndex++}`; params.push(workerId); }
    if (from) { query += ` AND uploaded_at >= $${paramIndex++}`; params.push(from); }
    if (to) { query += ` AND uploaded_at <= $${paramIndex++}`; params.push(to); }
    if (isDisputed === 'true') query += ' AND is_disputed = true';
    if (isDisputed === 'false') query += ' AND is_disputed = false';
    query += ` ORDER BY uploaded_at DESC LIMIT $${paramIndex++}`;
    params.push(Math.min(500, parseInt(limit) || 200));

    const result = await pool.query(query, params);
    res.json({ data: summary === 'true' ? result.rows.map((row) => row.upload) : result.rows });
  }));

  router.get('/:businessId/uploads/counts', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { workerId } = req.query;
    const params = [businessId];
    let workerClause = '';
    if (workerId) {
      params.push(workerId);
      workerClause = ` AND worker_id = $${params.length}`;
    }

    const result = await pool.query(
      `SELECT
         COUNT(*) FILTER (WHERE status = 'pending_review')::INTEGER AS pending_review_count,
         COUNT(*) FILTER (WHERE status IN ('declined', 'faulty')${workerClause})::INTEGER AS declined_count,
         COUNT(*) FILTER (WHERE status = 'approved')::INTEGER AS approved_count
       FROM pump_daily_uploads
       WHERE business_id = $1`,
      params
    );
    res.json(result.rows[0] || {
      pending_review_count: 0,
      declined_count: 0,
      approved_count: 0,
    });
  }));

  // GET /:businessId/uploads/latest?pumpId= - most recent upload for a pump (prefill)
  router.get('/:businessId/uploads/latest', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { pumpId } = req.query;
    if (!pumpId) return res.status(400).json({ error: 'pumpId is required' });

    const result = await pool.query(
      `SELECT * FROM pump_daily_uploads
       WHERE business_id = $1 AND pump_id = $2 AND COALESCE(status, 'approved') = 'approved'
       ORDER BY uploaded_at DESC LIMIT 1`,
      [businessId, pumpId]
    );
    res.json(result.rows[0] || null);
  }));

  router.get('/:businessId/uploads/:id', asyncHandler(async (req, res) => {
    const result = await pool.query(
      `SELECT p.*,
              EXISTS (
                SELECT 1 FROM pump_upload_adjustments a
                WHERE a.upload_id = p.id
                  AND (a.action = 'adjusted' OR a.changes <> '[]'::jsonb)
              ) AS has_edits
       FROM pump_daily_uploads p
       WHERE p.id = $1 AND p.business_id = $2`,
      [req.params.id, req.params.businessId]
    );
    if (result.rows.length === 0) return res.status(404).json({ error: 'Upload not found' });
    res.json(result.rows[0]);
  }));

  // Client bookkeeping ids like "SALE-<timestamp>" (used for an offline
  // sale queued locally, before a real server id exists) are not valid
  // uuids - inserting one straight into a uuid column crashes the whole
  // upload with a 500. Treat anything that isn't a real uuid as absent
  // instead, same pattern sales.js already uses for its own id column.
  const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  const asUuidOrNull = (v) => (v && UUID_RE.test(v) ? v : null);

  router.post('/:businessId/uploads', requireFields('pump_id'), asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const b = req.body;

    const pumpResult = await pool.query(
      `SELECT p.id, p.pump_number, p.product_id, i.name AS product_name,
              i.unit AS product_unit, i.unit_price AS product_price
       FROM pumps p
       JOIN inventory i ON i.id = p.product_id AND i.business_id = p.business_id
       WHERE p.id = $1 AND p.business_id = $2 AND p.is_active = true AND i.is_active = true`,
      [b.pump_id, businessId]
    );
    if (pumpResult.rows.length === 0) {
      return res.status(404).json({ error: 'Active pump or linked fuel product not found in this business' });
    }
    const configuredPump = pumpResult.rows[0];
    let selectedBadgeId = null;
    let selectedBadgeCode = null;
    if (asUuidOrNull(b.badge_id)) {
      const selectedBadgeResult = await pool.query(
        `SELECT id, badge_code FROM petroleum_badge_batches
         WHERE id = $1 AND business_id = $2 AND product_id = $3`,
        [asUuidOrNull(b.badge_id), businessId, configuredPump.product_id]
      );
      if (!selectedBadgeResult.rows.length) {
        return res.status(400).json({ error: 'Selected badge does not belong to this fuel product' });
      }
      selectedBadgeId = selectedBadgeResult.rows[0].id;
      selectedBadgeCode = selectedBadgeResult.rows[0].badge_code;
    }

    const closingVolume = parseFloat(b.closing_volume) || 0;
    const openingVolume = parseFloat(b.opening_volume) || 0;
    if (closingVolume <= openingVolume) {
      return res.status(400).json({ error: 'Closing volume must be greater than opening volume' });
    }
    const digitalVolume = closingVolume - openingVolume;
    const unitPrice = Number.parseFloat(configuredPump.product_price) || 0;
    const expectedAmount = Number((digitalVolume * unitPrice).toFixed(2));
    const shiftOpeningCash = Number.parseFloat(b.shift_opening_cash) || 0;
    const shiftCloseCash = Number.parseFloat(b.shift_close_cash) || 0;
    const shiftCashDifference = shiftCloseCash - shiftOpeningCash;
    const cashDerivedVolume = unitPrice > 0
      ? Math.max(0, shiftCashDifference / unitPrice)
      : 0;

    try {
      const totalPaid = Number.parseFloat(b.total_paid) || 0;
      if (expectedAmount > 0 || totalPaid > 0) {
        const duplicate = await pool.query(
          `SELECT *
           FROM pump_daily_uploads
           WHERE business_id = $1
             AND pump_id = $2
             AND uploaded_at >= NOW() - INTERVAL '2 minutes'
             AND ABS(COALESCE(expected_amount, 0) - $3) < 0.01
             AND ABS(COALESCE(total_paid, 0) - $4) < 0.01
           ORDER BY uploaded_at DESC
           LIMIT 1`,
          [businessId, b.pump_id, expectedAmount, totalPaid]
        );
        if (duplicate.rows.length > 0) {
          return res.status(409).json({ error: 'A matching pump upload was already recorded moments ago.' });
        }
      }

      const result = await pool.query(
        `INSERT INTO pump_daily_uploads (
           business_id, pump_id, pump_number, product_id, product_name, product_unit, product_price,
           worker_id, worker_name, upload_fingerprint, sale_id,
           opening_volume, closing_volume, digital_volume, volume_difference, analog_opening_volume,
           analog_closing_volume, sold_volume, cash_derived_volume, previous_analog_closing_volume,
           previous_shift_closing_cash, previous_closing_volume, expected_amount, shift_opening_cash,
           shift_close_cash, shift_cash_difference, today_pump_cash, cash_amount, pos_amount, total_paid,
           cash_breakdown, discrepancy_notes, discrepancy_summary,
           shift_opening_cash_photo_url, shift_close_cash_photo_url, opening_photo_url, closing_photo_url,
           uploaded_at,
           status, submitted_at, submitted_by, submitted_by_name, resubmitted_from_upload_id,
           selected_badge_id, selected_badge_code
         ) VALUES (
           $1, $2, $3, $4, $5, $6, $7,
           $8, $9, $10, $11,
           $12, $13, $14, $15, $16,
           $17, $18, $19, $20,
           $21, $22, $23, $24,
           $25, $26, $27, $28, $29, $30,
           COALESCE($31::jsonb, '[]'::jsonb), COALESCE($32::jsonb, '[]'::jsonb), $33,
           $34, $35, $36, $37,
           COALESCE($38::timestamptz, NOW()),
           COALESCE($39, 'pending_review'), COALESCE($38::timestamptz, NOW()), $40, $41, $42, $43, $44
         )
         RETURNING *`,
        [
          businessId, configuredPump.id, configuredPump.pump_number, configuredPump.product_id,
          configuredPump.product_name, configuredPump.product_unit, configuredPump.product_price,
          asUuidOrNull(b.worker_id), b.worker_name || null, b.upload_fingerprint || null, asUuidOrNull(b.sale_id),
          openingVolume, closingVolume, digitalVolume, digitalVolume, b.analog_opening_volume || 0,
          b.analog_closing_volume || 0, digitalVolume, cashDerivedVolume, b.previous_analog_closing_volume ?? null,
          b.previous_shift_closing_cash ?? null, b.previous_closing_volume ?? null, expectedAmount, shiftOpeningCash,
          shiftCloseCash, shiftCashDifference, b.today_pump_cash || 0, b.cash_amount || 0, b.pos_amount || 0, b.total_paid || 0,
          b.cash_breakdown ? JSON.stringify(b.cash_breakdown) : null, b.discrepancy_notes ? JSON.stringify(b.discrepancy_notes) : null, b.discrepancy_summary || null,
          b.shift_opening_cash_photo_url || null, b.shift_close_cash_photo_url || null, b.opening_photo_url || null, b.closing_photo_url || null,
          b.submitted_at || null, b.status || 'pending_review', asUuidOrNull(b.submitted_by || b.worker_id), b.submitted_by_name || b.worker_name || null,
          asUuidOrNull(b.resubmitted_from_upload_id), selectedBadgeId, selectedBadgeCode,
        ]
      );
      if (asUuidOrNull(b.resubmitted_from_upload_id)) {
        await pool.query(
          `UPDATE pump_daily_uploads
           SET status = 'resubmitted', updated_at = NOW()
           WHERE id = $1 AND business_id = $2 AND status IN ('declined', 'faulty')`,
          [b.resubmitted_from_upload_id, businessId]
        );
      }
      res.status(201).json(result.rows[0]);
    } catch (err) {
      if (err.code === '23505') {
        return res.status(409).json({ error: 'This upload has already been submitted (duplicate detected).' });
      }
      throw err;
    }
  }));

  router.patch('/:businessId/uploads/:id/review', requirePumpReviewManager, asyncHandler(async (req, res) => {
    const { businessId, id } = req.params;
    const { updates, note, reviewed_by, reviewed_by_name } = req.body;
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const existingResult = await client.query(
        'SELECT * FROM pump_daily_uploads WHERE id = $1 AND business_id = $2 FOR UPDATE',
        [id, businessId]
      );
      if (existingResult.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Upload not found' });
      }
      const existing = existingResult.rows[0];
      if (existing.status === 'approved' || existing.approved_sale_id) {
        await client.query('ROLLBACK');
        return res.status(409).json({ error: 'Upload already approved' });
      }

      const merged = mergeReviewUpdates(existing, updates || {});
      const reviewChanges = [];
      for (const field of [
        'opening_volume', 'closing_volume', 'analog_opening_volume',
        'analog_closing_volume', 'shift_opening_cash', 'shift_close_cash',
        'cash_amount', 'pos_amount', 'total_paid', 'product_price',
      ]) {
        const before = Number.parseFloat(existing[field]) || 0;
        const after = Number.parseFloat(merged[field]) || 0;
        if (Math.abs(before - after) >= 0.001) {
          reviewChanges.push({ field: toCamel(field), oldValue: before, newValue: after });
        }
      }
      for (const field of ['pump_number', 'product_name', 'product_unit']) {
        if (existing[field] !== merged[field]) {
          reviewChanges.push({
            field: toCamel(field),
            oldValue: existing[field],
            newValue: merged[field],
          });
        }
      }
      if (JSON.stringify(existing.cash_breakdown || []) !==
          JSON.stringify(merged.cash_breakdown || [])) {
        reviewChanges.push({
          field: 'cashBreakdown',
          oldValue: existing.cash_breakdown || [],
          newValue: merged.cash_breakdown || [],
        });
      }
      const productPrice = Number.parseFloat(merged.product_price) || 0;
      const soldVolume = Math.max(0, Number.parseFloat(merged.digital_volume) || 0);
      const totalPaid = Number.parseFloat(merged.total_paid) || 0;
      const cashAmount = Number.parseFloat(merged.cash_amount) || 0;
      const posAmount = Number.parseFloat(merged.pos_amount) || 0;
      if (!merged.product_id) {
        await client.query('ROLLBACK');
        return res.status(400).json({ error: 'Upload is not linked to a fuel product' });
      }
      const productResult = await client.query(
        'SELECT id FROM inventory WHERE id = $1 AND business_id = $2',
        [merged.product_id, businessId],
      );
      if (productResult.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(409).json({
          error: 'The fuel product linked to this upload is missing from inventory. Restore or relink the product and reconcile its badge stock before approval.',
        });
      }
      if (soldVolume <= 0 || totalPaid <= 0) {
        await client.query('ROLLBACK');
        return res.status(400).json({ error: 'Approved upload needs sold volume and payment amount' });
      }

      const paymentMethod = cashAmount > 0 && posAmount > 0 ? 'mixed' : posAmount > 0 ? 'pos' : 'cash';
      const saleResult = await client.query(
        `INSERT INTO sales (business_id, worker_id, worker_name, total_amount, discount_amount, tax_amount,
          final_amount, payment_method, payment_breakdown, status, notes, created_by, sale_type, created_at, pump_upload_id)
         VALUES ($1, $2, $3, $4, 0, 0, $4, $5, $6::jsonb, 'completed', $7, $8, 'fuel', COALESCE($9::timestamptz, NOW()), $10)
         RETURNING *`,
        [
          businessId,
          merged.worker_id || null,
          merged.worker_name || null,
          totalPaid,
          paymentMethod,
          JSON.stringify([
            ifPositive('cash', cashAmount),
            ifPositive('pos', posAmount),
          ].filter(Boolean)),
          `Approved pump upload ${id}`,
          asUuidOrNull(reviewed_by) || merged.worker_id || null,
          existing.submitted_at || existing.uploaded_at || null,
          id,
        ]
      );
      const sale = saleResult.rows[0];

      await client.query(
        `INSERT INTO sale_items (sale_id, product_id, product_name, quantity, unit_price, discount, total,
          pricing_mode, inventory_unit, sale_unit, sale_unit_multiplier)
         VALUES ($1, $2, $3, $4, $5, 0, $6, 'retail', $7, $7, 1)`,
        [
          sale.id,
          merged.product_id,
          merged.product_name || 'Fuel',
          soldVolume,
          merged.product_price || 0,
          totalPaid,
          merged.product_unit || null,
        ]
      );

      // Do not mark an upload approved unless the database trigger confirmed
      // this sale item's stock deduction and its FIFO batch allocation.
      const allocationResult = await client.query(
        `SELECT si.id, d.quantity AS deducted_quantity, si.badge_allocations
           FROM sale_items si
           LEFT JOIN sale_item_inventory_deductions d ON d.sale_item_id = si.id
          WHERE si.sale_id = $1 AND si.product_id = $2
          ORDER BY si.id DESC LIMIT 1`,
        [sale.id, merged.product_id],
      );
      const saleItem = allocationResult.rows[0];
      const badgeAllocations = saleItem?.badge_allocations || [];
      const deductionQuantity = Number.parseFloat(saleItem?.deducted_quantity);
      const batchQuantity = Array.isArray(badgeAllocations)
        ? badgeAllocations.reduce((sum, allocation) =>
          allocation?.legacy_unallocated === true
            ? sum
            : sum + (Number.parseFloat(allocation?.quantity) || 0), 0)
        : 0;
      const legacyUnallocatedQuantity = Array.isArray(badgeAllocations)
        ? badgeAllocations.reduce((sum, allocation) =>
          allocation?.legacy_unallocated === true
            ? sum + (Number.parseFloat(allocation?.quantity) || 0)
            : sum, 0)
        : 0;
      const quantityTolerance = 0.001;
      if (!saleItem || !Number.isFinite(deductionQuantity) ||
          Math.abs(deductionQuantity - soldVolume) > quantityTolerance ||
          Math.abs(batchQuantity + legacyUnallocatedQuantity - soldVolume) > quantityTolerance ||
          (existing.batch_stock_enforced !== false && legacyUnallocatedQuantity > quantityTolerance)) {
        const error = new Error('Fuel sale stock deduction was not confirmed; approval was cancelled.');
        error.code = 'FUEL_STOCK_DEDUCTION_UNCONFIRMED';
        throw error;
      }
      await client.query('UPDATE petroleum_badge_allocations SET upload_id=$1 WHERE sale_id=$2', [id, sale.id]);

      await client.query(
        `INSERT INTO petroleum_cash_entries (
           business_id, source_type, upload_id, sale_id, worker_id, worker_name, pump_id, pump_number,
           product_name, cash_amount, pos_amount, total_amount, cash_breakdown, entry_date, entry_time,
           note, created_by, created_by_name, badge_allocations
         ) VALUES (
           $1, 'pump_upload', $2, $3, $4, $5, $6, $7,
           $8, $9, $10, $11, COALESCE($12::jsonb, '[]'::jsonb), CURRENT_DATE, CURRENT_TIME,
           $13, $14, $15, $16::jsonb
         )`,
        [
          businessId,
          id,
          sale.id,
          merged.worker_id || null,
          merged.worker_name || null,
          merged.pump_id || null,
          merged.pump_number || null,
          merged.product_name || null,
          cashAmount,
          posAmount,
          totalPaid,
          JSON.stringify(merged.cash_breakdown || []),
          note || null,
          asUuidOrNull(reviewed_by),
          reviewed_by_name || null,
          JSON.stringify(badgeAllocations),
        ]
      );

      const uploadResult = await client.query(
        `UPDATE pump_daily_uploads SET
           pump_number = $1, product_name = $2, product_unit = $3, product_price = $4,
           opening_volume = $5, closing_volume = $6, digital_volume = $7, volume_difference = $7,
           analog_opening_volume = $8, analog_closing_volume = $9, sold_volume = $10,
           cash_derived_volume = $10, expected_amount = $11, shift_opening_cash = $12,
           shift_close_cash = $13, shift_cash_difference = $14, today_pump_cash = $15,
           cash_amount = $15, pos_amount = $16, total_paid = $17,
           cash_breakdown = COALESCE($18::jsonb, '[]'::jsonb),
           status = 'approved', reviewed_at = NOW(), reviewed_by = $19,
           reviewed_by_name = $20, review_note = $21, approved_sale_id = $22,
           sale_id = $22, approved_stock_deduction_applied = true, is_disputed = false,
           updated_at = NOW()
         WHERE id = $23 AND business_id = $24
         RETURNING *`,
        [
          merged.pump_number || null,
          merged.product_name || null,
          merged.product_unit || null,
          productPrice,
          merged.opening_volume || 0,
          merged.closing_volume || 0,
          merged.digital_volume || 0,
          merged.analog_opening_volume || 0,
          merged.analog_closing_volume || 0,
          soldVolume,
          merged.expected_amount,
          merged.shift_opening_cash || 0,
          merged.shift_close_cash || 0,
          merged.shift_cash_difference || 0,
          cashAmount,
          posAmount,
          totalPaid,
          JSON.stringify(merged.cash_breakdown || []),
          asUuidOrNull(reviewed_by),
          reviewed_by_name || null,
          note || null,
          sale.id,
          id,
          businessId,
        ]
      );

      await client.query('UPDATE pump_daily_uploads SET badge_allocations=$1::jsonb WHERE id=$2 AND business_id=$3',
        [JSON.stringify(badgeAllocations), id, businessId]);

      await client.query(
        `INSERT INTO pump_upload_adjustments (business_id, upload_id, pump_id, pump_number, product_name, uploaded_at, action, changes, note, adjusted_by, adjusted_by_name)
         VALUES ($1, $2, $3, $4, $5, $6, 'approved', $7::jsonb, $8, $9, $10)`,
        [businessId, id, merged.pump_id, merged.pump_number, merged.product_name, merged.uploaded_at,
          JSON.stringify(reviewChanges), note || null, asUuidOrNull(reviewed_by), reviewed_by_name || null,
        ]
      );

      await client.query('COMMIT');
      res.json({ ...uploadResult.rows[0], badge_allocations: badgeAllocations, approvedSale: sale });
    } catch (err) {
      await client.query('ROLLBACK');
      // The fuel-sale trigger raises 23514 when badge stock cannot cover the
      // approved volume. Treat this expected business conflict separately from
      // an internal server failure so reviewers can correct inventory first.
      if (err.code === '23514' && /Insufficient petroleum badge stock/i.test(err.message || '')) {
        return res.status(409).json({
          error: 'Insufficient petroleum badge stock to approve this upload. Reconcile fuel inventory and try again.',
        });
      }
      if (err.code === 'FUEL_STOCK_DEDUCTION_UNCONFIRMED') {
        return res.status(503).json({
          error: 'The fuel sale was rolled back because its stock deduction could not be confirmed. No approval was recorded.',
        });
      }
      throw err;
    } finally {
      client.release();
    }
  }));

  router.patch('/:businessId/uploads/:id/decline', requirePumpReviewManager, asyncHandler(async (req, res) => {
    const { businessId, id } = req.params;
    const { status, reason, note, reviewed_by, reviewed_by_name } = req.body;
    const nextStatus = status === 'faulty' ? 'faulty' : 'declined';
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const result = await client.query(
        `UPDATE pump_daily_uploads SET
           status = $1, reviewed_at = NOW(), reviewed_by = $2, reviewed_by_name = $3,
           review_note = $4, decline_reason = $5, is_disputed = false, updated_at = NOW()
         WHERE id = $6 AND business_id = $7 AND status <> 'approved'
         RETURNING *`,
        [nextStatus, asUuidOrNull(reviewed_by), reviewed_by_name || null, note || null, reason || note || null, id, businessId]
      );
      if (result.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Upload not found or already approved' });
      }
      const upload = result.rows[0];
      await client.query(
        `INSERT INTO pump_upload_adjustments (business_id, upload_id, pump_id, pump_number, product_name, uploaded_at, action, changes, note, adjusted_by, adjusted_by_name)
         VALUES ($1, $2, $3, $4, $5, $6, $7, '[]'::jsonb, $8, $9, $10)`,
        [businessId, id, upload.pump_id, upload.pump_number, upload.product_name, upload.uploaded_at,
         nextStatus, reason || note || null, asUuidOrNull(reviewed_by), reviewed_by_name || null]
      );
      await client.query('COMMIT');
      res.json(upload);
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }));

  // PATCH /:businessId/uploads/:id/dispute - mark as disputed
  router.patch('/:businessId/uploads/:id/dispute', asyncHandler(async (req, res) => {
    const { businessId, id } = req.params;
    const { disputed_by, disputed_by_name, dispute_reason } = req.body;

    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const result = await client.query(
        `UPDATE pump_daily_uploads SET
           is_disputed = true, disputed_at = NOW(), disputed_by = $1, disputed_by_name = $2,
           dispute_reason = $3, updated_at = NOW()
         WHERE id = $4 AND business_id = $5 RETURNING *`,
        [disputed_by || null, disputed_by_name || null, dispute_reason || null, id, businessId]
      );
      if (result.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Upload not found' });
      }
      const upload = result.rows[0];
      await client.query(
        `INSERT INTO pump_upload_adjustments (business_id, upload_id, pump_id, pump_number, product_name, uploaded_at, action, changes, note, adjusted_by, adjusted_by_name)
         VALUES ($1, $2, $3, $4, $5, $6, 'disputed', '[]'::jsonb, $7, $8, $9)`,
        [businessId, id, upload.pump_id, upload.pump_number, upload.product_name, upload.uploaded_at,
         dispute_reason || null, disputed_by || null, disputed_by_name || null]
      );
      await client.query('COMMIT');
      res.json(upload);
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }));

  // PATCH /:businessId/uploads/:id/adjust - reviewer overwrites raw figures, server recomputes derived fields
  router.patch('/:businessId/uploads/:id/adjust', asyncHandler(async (req, res) => {
    const { businessId, id } = req.params;
    const { updates, note, adjusted_by, adjusted_by_name } = req.body;
    const editable = ['shift_opening_cash', 'shift_close_cash', 'opening_volume', 'closing_volume',
      'analog_opening_volume', 'analog_closing_volume', 'sold_volume', 'cash_amount', 'pos_amount'];

    if (!updates || typeof updates !== 'object' || Object.keys(updates).length === 0) {
      return res.status(400).json({ error: 'updates must be a non-empty object' });
    }

    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const existingResult = await client.query(
        'SELECT * FROM pump_daily_uploads WHERE id = $1 AND business_id = $2 FOR UPDATE',
        [id, businessId]
      );
      if (existingResult.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Upload not found' });
      }
      const existing = existingResult.rows[0];
      if (existing.status === 'approved' || existing.approved_sale_id) {
        await client.query('ROLLBACK');
        return res.status(409).json({ error: 'Approved uploads are retained for audit; stock-affecting corrections require a reviewed reversal.' });
      }

      const changes = [];
      const merged = { ...existing };
      for (const field of editable) {
        if (updates[field] === undefined) continue;
        const oldValue = parseFloat(existing[field]) || 0;
        const newValue = parseFloat(updates[field]) || 0;
        if (oldValue === newValue) continue;
        changes.push({ field: toCamel(field), oldValue, newValue });
        merged[field] = newValue;
      }

      const digitalVolume = parseFloat(merged.closing_volume) - parseFloat(merged.opening_volume);
      if (digitalVolume <= 0) {
        await client.query('ROLLBACK');
        return res.status(400).json({ error: 'Closing volume must be greater than opening volume' });
      }
      const shiftCashDifference = parseFloat(merged.shift_close_cash) - parseFloat(merged.shift_opening_cash);
      const expectedAmount = Math.max(0, Math.round(shiftCashDifference * 100) / 100);
      const totalPaid = parseFloat(merged.cash_amount) + parseFloat(merged.pos_amount);
      const productPrice = parseFloat(merged.product_price) || 0;
      const soldVolume = productPrice > 0
        ? Math.max(0, parseFloat(merged.shift_close_cash) - parseFloat(merged.shift_opening_cash)) / productPrice
        : 0;

      const result = await client.query(
        `UPDATE pump_daily_uploads SET
           shift_opening_cash = $1, shift_close_cash = $2, opening_volume = $3, closing_volume = $4,
           analog_opening_volume = $5, analog_closing_volume = $6, sold_volume = $7, cash_amount = $8, pos_amount = $9,
           digital_volume = $10, volume_difference = $10, shift_cash_difference = $11, expected_amount = $12,
           cash_derived_volume = $7, today_pump_cash = $8, total_paid = $13, updated_at = NOW()
         WHERE id = $14 AND business_id = $15
         RETURNING *`,
        [merged.shift_opening_cash, merged.shift_close_cash, merged.opening_volume, merged.closing_volume,
         merged.analog_opening_volume, merged.analog_closing_volume, soldVolume, merged.cash_amount, merged.pos_amount,
         digitalVolume, shiftCashDifference, expectedAmount, totalPaid, id, businessId]
      );
      const upload = result.rows[0];

      await client.query(
        `INSERT INTO pump_upload_adjustments (business_id, upload_id, pump_id, pump_number, product_name, uploaded_at, action, changes, note, adjusted_by, adjusted_by_name)
         VALUES ($1, $2, $3, $4, $5, $6, 'adjusted', $7::jsonb, $8, $9, $10)`,
        [businessId, id, upload.pump_id, upload.pump_number, upload.product_name, upload.uploaded_at,
         JSON.stringify(changes), note || null, adjusted_by || null, adjusted_by_name || null]
      );
      await client.query('COMMIT');
      res.json(upload);
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }));

  // PATCH /:businessId/uploads/:id/resolve - clear the dispute flag
  router.patch('/:businessId/uploads/:id/resolve', asyncHandler(async (req, res) => {
    const { businessId, id } = req.params;
    const { note, resolved_by, resolved_by_name } = req.body;

    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const result = await client.query(
        `UPDATE pump_daily_uploads SET
           is_disputed = false, dispute_resolved_at = NOW(), dispute_resolved_by = $1, dispute_resolved_by_name = $2,
           updated_at = NOW()
         WHERE id = $3 AND business_id = $4 RETURNING *`,
        [resolved_by || null, resolved_by_name || null, id, businessId]
      );
      if (result.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Upload not found' });
      }
      const upload = result.rows[0];
      await client.query(
        `INSERT INTO pump_upload_adjustments (business_id, upload_id, pump_id, pump_number, product_name, uploaded_at, action, changes, note, adjusted_by, adjusted_by_name)
         VALUES ($1, $2, $3, $4, $5, $6, 'resolved', '[]'::jsonb, $7, $8, $9)`,
        [businessId, id, upload.pump_id, upload.pump_number, upload.product_name, upload.uploaded_at,
         note || null, resolved_by || null, resolved_by_name || null]
      );
      await client.query('COMMIT');
      res.json(upload);
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }));

  // Owner-only deletion is limited to unapproved uploads. Approved uploads are
  // retained as accounting/audit records; deleting them without reversing the
  // related sale and badge allocations would corrupt reconciliation.
  router.delete('/:businessId/uploads/:id', requireBusinessOwner, asyncHandler(async (req, res) => {
    const { businessId, id } = req.params;
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const existingResult = await client.query(
        'SELECT id, status, approved_sale_id FROM pump_daily_uploads WHERE id=$1 AND business_id=$2 FOR UPDATE', [id, businessId]
      );
      if (existingResult.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Upload not found' });
      }
      if (existingResult.rows[0].status === 'approved' || existingResult.rows[0].approved_sale_id) {
        await client.query('ROLLBACK');
        return res.status(409).json({ error: 'Approved uploads are retained for audit; create a reviewed stock reversal instead of deleting the sale record.' });
      }
      const result = await client.query(
        'DELETE FROM pump_daily_uploads WHERE id = $1 AND business_id = $2 RETURNING id, product_id, sold_volume, approved_stock_deduction_applied',
        [id, businessId]
      );
      const deleted = result.rows[0];
      const soldVolume = parseFloat(deleted.sold_volume) || 0;
      if (deleted.approved_stock_deduction_applied && deleted.product_id && soldVolume > 0) {
        await client.query(
          'UPDATE inventory SET quantity = quantity + $1, updated_at = NOW() WHERE id = $2 AND business_id = $3',
          [soldVolume, deleted.product_id, businessId]
        );
      }
      await client.query('COMMIT');
      res.json({ message: 'Upload deleted', id });
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }));

  // ---------- Petroleum badge stock and physical reconciliation ----------

  router.get('/:businessId/badges', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const badgeId = req.query.badgeId || null;
    const productId = req.query.productId || null;
    const result = await pool.query(
      `SELECT b.*,
              COALESCE(i.name, p.product_name, b.product_id::text) AS product_name,
              COALESCE(i.unit, b.unit) AS product_unit,
              COALESCE(a.allocated_quantity, 0) AS allocated_quantity,
              m.movement_type AS last_movement_type,
              m.quantity AS last_movement_quantity,
              m.created_at AS last_movement_at,
              m.note AS last_movement_note
         FROM petroleum_badge_batches b
         LEFT JOIN inventory i ON i.id = b.product_id AND i.business_id = b.business_id
         LEFT JOIN LATERAL (
           SELECT pump.product_name
             FROM pumps pump
            WHERE pump.business_id = b.business_id AND pump.product_id = b.product_id
            ORDER BY pump.is_active DESC, pump.pump_number
            LIMIT 1
         ) p ON true
         LEFT JOIN LATERAL (
           SELECT SUM(allocation.quantity) AS allocated_quantity
             FROM petroleum_badge_allocations allocation
            WHERE allocation.badge_batch_id = b.id AND allocation.reversed_at IS NULL
         ) a ON true
         LEFT JOIN LATERAL (
           SELECT movement_type, quantity, created_at, note
             FROM petroleum_badge_movements movement
            WHERE movement.badge_batch_id = b.id
            ORDER BY movement.created_at DESC, movement.id DESC
            LIMIT 1
         ) m ON true
        WHERE b.business_id = $1
          AND ($2::text IS NULL OR b.id::text = $2)
          AND ($3::text IS NULL OR b.product_id::text = $3)
        ORDER BY b.created_at, b.id`,
      [businessId, badgeId, productId],
    );
    res.json({ data: result.rows });
  }));

  router.get('/:businessId/badges/summary', asyncHandler(async (req, res) => {
    const result = await pool.query(
      `SELECT i.id AS product_id,i.name AS product_name,i.unit,COALESCE(SUM(b.remaining_quantity),0) AS expected_quantity,
         d.actual_quantity,d.measured_at AS last_measured_at,d.recorded_by,d.recorded_by_name,d.note,
         CASE WHEN d.actual_quantity IS NULL THEN NULL ELSE d.actual_quantity-COALESCE(SUM(b.remaining_quantity),0) END AS variance
       FROM inventory i LEFT JOIN petroleum_badge_batches b ON b.business_id=i.business_id AND b.product_id=i.id
       LEFT JOIN LATERAL (SELECT * FROM petroleum_tank_dips x WHERE x.business_id=i.business_id AND x.product_id=i.id ORDER BY x.measured_at DESC LIMIT 1) d ON true
       WHERE i.business_id=$1 AND LOWER(CONCAT_WS(' ',i.category,i.name,i.unit)) ~ '(fuel|petrol|diesel|kerosene|petroleum|pms|ago|dpk|gas)'
       GROUP BY i.id,i.name,i.unit,d.actual_quantity,d.measured_at,d.recorded_by,d.recorded_by_name,d.note ORDER BY i.name`, [req.params.businessId]);
    res.json({ data: result.rows });
  }));

  router.get('/:businessId/accountability', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const badgeId = req.query.badgeId || null;
    return sendBadgeAccountability(pool, req, res, businessId, badgeId);
  }));

  router.get('/:businessId/badges/:badgeId/accountability', asyncHandler(async (req, res) => {
    const { businessId, badgeId } = req.params;
    return sendBadgeAccountability(pool, req, res, businessId, badgeId);
  }));

  router.get('/:businessId/badge-movements', asyncHandler(async (req, res) => {
    const result = await pool.query('SELECT * FROM petroleum_badge_movements WHERE business_id=$1 ORDER BY created_at DESC LIMIT $2',
      [req.params.businessId, Math.min(500, parseInt(req.query.limit)||200)]);
    res.json({ data: result.rows });
  }));

  router.get('/:businessId/tank-dips', asyncHandler(async (req,res)=>{
    const params=[req.params.businessId]; let filter='';
    if(req.query.productId){params.push(req.query.productId);filter=' AND product_id=$2';}
    const result=await pool.query(`SELECT * FROM petroleum_tank_dips WHERE business_id=$1${filter} ORDER BY measured_at DESC LIMIT $${params.length+1}`,
      [...params,Math.min(500,parseInt(req.query.limit)||200)]);
    res.json({data:result.rows});
  }));

  router.post('/:businessId/tank-dips', requireFields('product_id', 'actual_quantity'), asyncHandler(async (req, res) => {
    const b = req.body || {};
    const actual = Number(b.actual_quantity);
    if (!Number.isFinite(actual) || actual < 0) {
      return res.status(400).json({ error: 'actual_quantity must be a non-negative number' });
    }
    const result = await pool.query(
      `INSERT INTO petroleum_tank_dips (business_id, product_id, actual_quantity, measured_at,
         recorded_by, recorded_by_name, note, expected_quantity, variance)
       SELECT $1, $2, $3, COALESCE($4::timestamptz, NOW()), $5, $6, $7,
              COALESCE(SUM(b.remaining_quantity), 0),
              $3 - COALESCE(SUM(b.remaining_quantity), 0)
       FROM inventory i
       LEFT JOIN petroleum_badge_batches b ON b.business_id = i.business_id AND b.product_id = i.id
       WHERE i.business_id = $1 AND i.id = $2
         AND LOWER(CONCAT_WS(' ', i.category, i.name, i.unit))
             ~ '(fuel|petrol|diesel|kerosene|petroleum|pms|ago|dpk|gas)'
       GROUP BY i.id RETURNING *`,
      [req.params.businessId, b.product_id, actual, b.measured_at || null,
       asUuidOrNull(b.recorded_by) || asUuidOrNull(req.user?.id),
       b.recorded_by_name || null, b.note || b.notes || null]);
    if (!result.rows.length) return res.status(404).json({error:'Petroleum product not found'});
    res.status(201).json(result.rows[0]);
  }));

  router.get('/:businessId/deposit-allocations', asyncHandler(async (req,res)=>{
    const r=await pool.query('SELECT * FROM petroleum_deposit_allocations WHERE business_id=$1 ORDER BY created_at DESC LIMIT $2',[req.params.businessId,Math.min(500,parseInt(req.query.limit)||200)]);
    res.json({data:r.rows});
  }));

  router.post('/:businessId/bank-deposits/:depositId/allocations', requireFields('amount'), asyncHandler(async (req, res) => {
    const b = req.body || {};
    const amount = Number(b.amount);
    if (!Number.isFinite(amount) || amount <= 0) {
      return res.status(400).json({ error: 'amount must be positive' });
    }
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const depositResult = await client.query(
        'SELECT id, amount FROM petroleum_bank_deposits WHERE id = $1 AND business_id = $2 FOR UPDATE',
        [req.params.depositId, req.params.businessId]
      );
      if (depositResult.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Deposit not found' });
      }
      if (b.badge_id || b.badge_batch_id) {
        const badgeResult = await client.query(
          'SELECT id FROM petroleum_badge_batches WHERE id = $1 AND business_id = $2',
          [b.badge_id || b.badge_batch_id, req.params.businessId]
        );
        if (badgeResult.rows.length === 0) {
          await client.query('ROLLBACK');
          return res.status(404).json({ error: 'Petroleum badge not found' });
        }
      }
      const allocatedResult = await client.query(
        'SELECT COALESCE(SUM(amount), 0) AS allocated FROM petroleum_deposit_allocations WHERE deposit_id = $1',
        [req.params.depositId]
      );
      const remaining = Number(depositResult.rows[0].amount) - Number(allocatedResult.rows[0].allocated);
      if (amount > remaining) {
        await client.query('ROLLBACK');
        return res.status(409).json({ error: 'Allocation exceeds the unallocated deposit balance', remaining_amount: remaining });
      }
      const result = await client.query(
        `INSERT INTO petroleum_deposit_allocations
           (business_id, deposit_id, cash_entry_id, badge_batch_id, amount, note, created_by, created_by_name)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING *`,
        [req.params.businessId, req.params.depositId, b.cash_entry_id || null,
         b.badge_id || b.badge_batch_id || null, amount, b.note || null,
         asUuidOrNull(b.recorded_by) || asUuidOrNull(req.user?.id), b.recorded_by_name || null]
      );
      await client.query('COMMIT');
      res.status(201).json(result.rows[0]);
    } catch (error) {
      await client.query('ROLLBACK');
      throw error;
    } finally {
      client.release();
    }
  }));

  // ---------- Bank deposits ----------

  router.get('/:businessId/bank-deposits', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { limit } = req.query;
    const result = await pool.query(
      `SELECT * FROM petroleum_bank_deposits
       WHERE business_id = $1
       ORDER BY deposit_date DESC, deposit_time DESC, created_at DESC
       LIMIT $2`,
      [businessId, Math.min(500, parseInt(limit) || 100)]
    );
    res.json({ data: result.rows });
  }));

  router.post('/:businessId/bank-deposits', requireFields('depositor_name', 'amount', 'bank_name'), asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const b = req.body;
    const result = await pool.query(
      `INSERT INTO petroleum_bank_deposits (
         business_id, depositor_name, deposit_date, deposit_time, amount,
         deposited_cash_entry, balance_cash_at_hand,
         bank_name, account_number, account_name, receipt_url,
         recorded_by, recorded_by_name, submitted_at
       ) VALUES (
         $1, $2,
         COALESCE($3::date, CURRENT_DATE),
         COALESCE($4::time, CURRENT_TIME),
         $5,
         $6,
         COALESCE($7, (
           COALESCE((SELECT SUM(cash_amount) FROM petroleum_cash_entries WHERE business_id = $1), 0)
             - COALESCE((SELECT SUM(amount) FROM petroleum_bank_deposits WHERE business_id = $1), 0)
             - COALESCE((SELECT SUM(amount) FROM petroleum_admin_cash_submissions WHERE business_id = $1), 0)
             - $5
         )),
         $8, $9, $10, $11, $12, $13, NOW()
       )
       RETURNING *`,
      [
        businessId,
        b.depositor_name,
        b.deposit_date || null,
        b.deposit_time || null,
        b.amount || 0,
        b.deposited_cash_entry || b.amount || 0,
        b.balance_cash_at_hand ?? null,
        b.bank_name,
        b.account_number || null,
        b.account_name || null,
        b.receipt_url || null,
        asUuidOrNull(b.recorded_by),
        b.recorded_by_name || null,
      ]
    );
    res.status(201).json(result.rows[0]);
  }));

  router.get('/:businessId/cash-entries', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { sourceType, workerId, pumpId, from, to, limit } = req.query;
    let query = 'SELECT * FROM petroleum_cash_entries WHERE business_id = $1';
    const params = [businessId];
    let paramIndex = 2;
    if (sourceType) { query += ` AND source_type = $${paramIndex++}`; params.push(sourceType); }
    if (workerId) { query += ` AND worker_id = $${paramIndex++}`; params.push(workerId); }
    if (pumpId) { query += ` AND pump_id = $${paramIndex++}`; params.push(pumpId); }
    if (from) { query += ` AND created_at >= $${paramIndex++}`; params.push(from); }
    if (to) { query += ` AND created_at <= $${paramIndex++}`; params.push(to); }
    query += ` ORDER BY created_at DESC LIMIT $${paramIndex++}`;
    params.push(Math.min(500, parseInt(limit) || 200));
    const result = await pool.query(query, params);
    res.json({ data: result.rows });
  }));

  router.get('/:businessId/cash-summary', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const income = await pool.query(
      `SELECT
         COALESCE(SUM(cash_amount), 0)::DECIMAL(12,2) AS cash_income,
         COALESCE(SUM(pos_amount), 0)::DECIMAL(12,2) AS pos_income,
         COALESCE(SUM(total_amount), 0)::DECIMAL(12,2) AS total_income
       FROM petroleum_cash_entries
       WHERE business_id = $1`,
      [businessId]
    );
    const deposits = await pool.query(
      `SELECT COALESCE(SUM(amount), 0)::DECIMAL(12,2) AS total_bank_deposits
       FROM petroleum_bank_deposits WHERE business_id = $1`,
      [businessId]
    );
    const admin = await pool.query(
      `SELECT COALESCE(SUM(amount), 0)::DECIMAL(12,2) AS total_admin_submissions
       FROM petroleum_admin_cash_submissions WHERE business_id = $1`,
      [businessId]
    );
    const row = {
      ...(income.rows[0] || {}),
      ...(deposits.rows[0] || {}),
      ...(admin.rows[0] || {}),
    };
    const cashIncome = Number.parseFloat(row.cash_income) || 0;
    const posIncome = Number.parseFloat(row.pos_income) || 0;
    const bankDeposits = Number.parseFloat(row.total_bank_deposits) || 0;
    const adminSubmissions = Number.parseFloat(row.total_admin_submissions) || 0;
    const expenses = await pool.query(
      `SELECT COALESCE(SUM(amount), 0)::DECIMAL(12,2) AS cash_expenses
       FROM expenses WHERE business_id = $1 AND COALESCE(payment_method, 'cash') = 'cash'`,
      [businessId]
    );
    const cashExpenses = Number.parseFloat(expenses.rows[0]?.cash_expenses) || 0;
    row.cash_expenses = cashExpenses;
    const rawBalance = cashIncome - bankDeposits - adminSubmissions - cashExpenses;
    row.balance_cash_at_hand = rawBalance;
    const correction = await pool.query(
      `SELECT * FROM petroleum_cash_total_corrections
       WHERE business_id = $1 LIMIT 1`,
      [businessId]
    );
    if (correction.rows.length > 0) {
      const saved = correction.rows[0];
      const correctedCash = Number.parseFloat(saved.cash_income) || 0;
      const correctedPos = Number.parseFloat(saved.pos_income) || 0;
      const correctedDeposits = Number.parseFloat(saved.total_bank_deposits) || 0;
      const correctedAdmin = Number.parseFloat(saved.total_admin_submissions) || 0;
      row.cash_income = correctedCash + cashIncome - (Number.parseFloat(saved.base_cash_income) || 0);
      row.pos_income = correctedPos + posIncome - (Number.parseFloat(saved.base_pos_income) || 0);
      row.total_bank_deposits = correctedDeposits + bankDeposits - (Number.parseFloat(saved.base_total_bank_deposits) || 0);
      row.total_admin_submissions = correctedAdmin + adminSubmissions - (Number.parseFloat(saved.base_total_admin_submissions) || 0);
      const baseCashExpenses = Number.parseFloat(saved.base_cash_expenses) || 0;
      const cashDelta = (cashIncome - (Number.parseFloat(saved.base_cash_income) || 0)) -
        (bankDeposits - (Number.parseFloat(saved.base_total_bank_deposits) || 0)) -
        (adminSubmissions - (Number.parseFloat(saved.base_total_admin_submissions) || 0)) -
        (cashExpenses - baseCashExpenses);
      row.balance_cash_at_hand = (Number.parseFloat(saved.balance_cash_at_hand) || 0) + cashDelta;
      row.correction_note = saved.note;
      row.corrected_by_name = saved.corrected_by_name;
      row.corrected_at = saved.corrected_at;
    }
    res.json(row);
  }));

  router.put('/:businessId/cash-summary/correction', requireCashTotalsAdmin, asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const b = req.body || {};
    const fields = [
      'cash_income', 'pos_income', 'total_bank_deposits',
      'total_admin_submissions', 'balance_cash_at_hand',
    ];
    const values = fields.map((field) => {
      const value = Number.parseFloat(b[field]);
      return Number.isFinite(value) ? value : null;
    });
    if (values.some((value) => value === null)) {
      return res.status(400).json({ error: 'All cash total corrections must be valid numbers' });
    }
    const rawTotals = await pool.query(
      `SELECT
         COALESCE((SELECT SUM(cash_amount) FROM petroleum_cash_entries WHERE business_id = $1), 0)::DECIMAL(12,2) AS cash_income,
         COALESCE((SELECT SUM(pos_amount) FROM petroleum_cash_entries WHERE business_id = $1), 0)::DECIMAL(12,2) AS pos_income,
         COALESCE((SELECT SUM(amount) FROM petroleum_bank_deposits WHERE business_id = $1), 0)::DECIMAL(12,2) AS total_bank_deposits,
         COALESCE((SELECT SUM(amount) FROM petroleum_admin_cash_submissions WHERE business_id = $1), 0)::DECIMAL(12,2) AS total_admin_submissions`,
      [businessId]
    );
    const raw = rawTotals.rows[0] || {};
    const expenses = await pool.query(
      `SELECT COALESCE(SUM(amount), 0)::DECIMAL(12,2) AS cash_expenses
       FROM expenses
       WHERE business_id = $1
         AND COALESCE(payment_method, 'cash') = 'cash'`,
      [businessId]
    );
    const cashExpenses = Number.parseFloat(expenses.rows[0]?.cash_expenses) || 0;
    const current = await pool.query(
      `SELECT * FROM petroleum_cash_total_corrections WHERE business_id = $1 LIMIT 1`,
      [businessId]
    );
    const previous = current.rows[0] || {};
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      await client.query(
        `INSERT INTO petroleum_cash_total_correction_log (
           business_id, cash_income_before, cash_income_after,
           pos_income_before, pos_income_after, total_bank_deposits_before,
           total_bank_deposits_after, total_admin_submissions_before,
           total_admin_submissions_after, balance_cash_at_hand_before,
           balance_cash_at_hand_after, note, corrected_by, corrected_by_name
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)`,
        [businessId, previous.cash_income || 0, values[0], previous.pos_income || 0, values[1],
         previous.total_bank_deposits || 0, values[2], previous.total_admin_submissions || 0,
         values[3], previous.balance_cash_at_hand || 0, values[4], b.note || null,
         asUuidOrNull(b.corrected_by), b.corrected_by_name || null]
      );
      const result = await client.query(
        `INSERT INTO petroleum_cash_total_corrections (
         business_id, cash_income, pos_income, total_bank_deposits,
         total_admin_submissions, balance_cash_at_hand, note,
         corrected_by, corrected_by_name, base_cash_income, base_pos_income,
         base_total_bank_deposits, base_total_admin_submissions
         , base_cash_expenses
       ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)
       ON CONFLICT (business_id) DO UPDATE SET
         cash_income = EXCLUDED.cash_income,
         pos_income = EXCLUDED.pos_income,
         total_bank_deposits = EXCLUDED.total_bank_deposits,
         total_admin_submissions = EXCLUDED.total_admin_submissions,
         balance_cash_at_hand = EXCLUDED.balance_cash_at_hand,
         note = EXCLUDED.note,
         corrected_by = EXCLUDED.corrected_by,
         corrected_by_name = EXCLUDED.corrected_by_name,
         base_cash_income = EXCLUDED.base_cash_income,
         base_pos_income = EXCLUDED.base_pos_income,
         base_total_bank_deposits = EXCLUDED.base_total_bank_deposits,
         base_total_admin_submissions = EXCLUDED.base_total_admin_submissions,
         base_cash_expenses = EXCLUDED.base_cash_expenses,
         corrected_at = NOW()
       RETURNING *`,
        [businessId, ...values, b.note || null, asUuidOrNull(b.corrected_by), b.corrected_by_name || null,
         raw.cash_income || 0, raw.pos_income || 0, raw.total_bank_deposits || 0,
         raw.total_admin_submissions || 0, cashExpenses]
      );
      await client.query('COMMIT');
      res.json(result.rows[0]);
    } catch (error) {
      await client.query('ROLLBACK');
      throw error;
    } finally {
      client.release();
    }
  }));

  router.get('/:businessId/cash-summary/correction-log', asyncHandler(async (req, res) => {
    const result = await pool.query(
      `SELECT * FROM petroleum_cash_total_correction_log
       WHERE business_id = $1 ORDER BY corrected_at DESC LIMIT 200`,
      [req.params.businessId]
    );
    res.json({ data: result.rows });
  }));

  router.get('/:businessId/admin-cash-submissions', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { limit } = req.query;
    const result = await pool.query(
      `SELECT * FROM petroleum_admin_cash_submissions
       WHERE business_id = $1
       ORDER BY submission_date DESC, submission_time DESC, created_at DESC
       LIMIT $2`,
      [businessId, Math.min(500, parseInt(limit) || 100)]
    );
    res.json({ data: result.rows });
  }));

  router.post('/:businessId/admin-cash-submissions', requireFields('receiver_name', 'amount'), asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const b = req.body;
    const amount = Number(b.amount);
    if (!Number.isFinite(amount) || amount <= 0) {
      return res.status(400).json({ error: 'amount must be a positive number' });
    }
    const result = await pool.query(
      `INSERT INTO petroleum_admin_cash_submissions (
         business_id, submitted_by, submitted_by_name, receiver_name, amount,
         balance_cash_at_hand, submission_date, submission_time, note
       ) VALUES (
         $1, $2, $3, $4, $5,
         COALESCE((SELECT SUM(cash_amount) FROM petroleum_cash_entries WHERE business_id = $1), 0)
           - COALESCE((SELECT SUM(amount) FROM petroleum_bank_deposits WHERE business_id = $1), 0)
           - COALESCE((SELECT SUM(amount) FROM petroleum_admin_cash_submissions WHERE business_id = $1), 0)
           - $5,
         COALESCE($6::date, CURRENT_DATE), COALESCE($7::time, CURRENT_TIME), $8
       )
       RETURNING *`,
      [
        businessId,
        asUuidOrNull(b.submitted_by),
        b.submitted_by_name || null,
        b.receiver_name,
        amount,
        b.submission_date || null,
        b.submission_time || null,
        b.note || null,
      ]
    );
    res.status(201).json(result.rows[0]);
  }));

  // ---------- Adjustment audit log ----------

  router.get('/:businessId/upload-adjustments', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { uploadId, limit } = req.query;
    let query = 'SELECT * FROM pump_upload_adjustments WHERE business_id = $1';
    const params = [businessId];
    let paramIndex = 2;
    if (uploadId) { query += ` AND upload_id = $${paramIndex++}`; params.push(uploadId); }
    query += ` ORDER BY adjusted_at DESC LIMIT $${paramIndex++}`;
    params.push(Math.min(500, parseInt(limit) || 200));
    const result = await pool.query(query, params);
    res.json({ data: result.rows });
  }));

  return router;
};

function toCamel(snake) {
  return snake.replace(/_([a-z])/g, (_, c) => c.toUpperCase());
}

function requirePumpReviewManager(req, res, next) {
  const membership = req.businessMembership || {};
  const role = (membership.role || req.user?.role || '').toString().toLowerCase();
  const allowed = new Set(['owner', 'admin', 'sub_admin', 'manager', 'fuel_manager']);
  if (membership.is_owner || allowed.has(role)) {
    return next();
  }
  return res.status(403).json({ error: 'Only managers can review pump uploads' });
}

function requireCashTotalsAdmin(req, res, next) {
  const membership = req.businessMembership || {};
  const role = (membership.role || req.user?.role || '').toString().toLowerCase();
  const allowed = new Set(['owner', 'admin', 'sub_admin']);
  if (membership.is_owner || allowed.has(role)) return next();
  return res.status(403).json({ error: 'Only admins can correct cash totals' });
}

function ifPositive(method, amount) {
  const value = Number.parseFloat(amount) || 0;
  return value > 0 ? { method, amount: value } : null;
}

function numberOrExisting(updates, field, existing) {
  if (updates[field] === undefined) return existing[field];
  const parsed = Number.parseFloat(updates[field]);
  return Number.isFinite(parsed) ? parsed : existing[field];
}

function mergeReviewUpdates(existing, updates) {
  const merged = { ...existing };
  const numericFields = [
    'opening_volume',
    'closing_volume',
    'digital_volume',
    'volume_difference',
    'analog_opening_volume',
    'analog_closing_volume',
    'sold_volume',
    'cash_derived_volume',
    'expected_amount',
    'shift_opening_cash',
    'shift_close_cash',
    'shift_cash_difference',
    'today_pump_cash',
    'cash_amount',
    'pos_amount',
    'total_paid',
    'product_price',
  ];

  for (const field of numericFields) {
    merged[field] = numberOrExisting(updates, field, existing);
  }

  for (const field of ['product_name', 'product_unit', 'pump_number']) {
    if (updates[field] !== undefined) merged[field] = updates[field] || existing[field];
  }

  if (updates.cash_breakdown !== undefined) {
    merged.cash_breakdown = Array.isArray(updates.cash_breakdown)
      ? updates.cash_breakdown
      : existing.cash_breakdown;
  }

  const opening = Number.parseFloat(merged.opening_volume) || 0;
  const closing = Number.parseFloat(merged.closing_volume) || 0;
  const shiftOpening = Number.parseFloat(merged.shift_opening_cash) || 0;
  const shiftClose = Number.parseFloat(merged.shift_close_cash) || 0;
  const cash = Number.parseFloat(merged.cash_amount) || 0;
  const pos = Number.parseFloat(merged.pos_amount) || 0;

  merged.digital_volume = Math.max(0, closing - opening);
  merged.volume_difference = merged.digital_volume;
  merged.shift_cash_difference = shiftClose - shiftOpening;
  merged.today_pump_cash = cash;
  merged.total_paid = cash + pos;
  const productPrice = Number.parseFloat(merged.product_price) || 0;
  merged.sold_volume = merged.digital_volume;
  merged.cash_derived_volume = productPrice > 0 && merged.shift_cash_difference > 0
    ? merged.shift_cash_difference / productPrice
    : 0;
  merged.expected_amount = Number((merged.digital_volume * productPrice).toFixed(2));

  return merged;
}
