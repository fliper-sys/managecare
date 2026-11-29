/**
 * Sales API routes for ManageCare.
 */
const express = require('express');
const crypto = require('crypto');
const { requireFields, pagination, asyncHandler } = require('../middleware/validation');
const { requireBusinessReadAccess } = require('../middleware/auth');

module.exports = function(pool) {
  const router = express.Router();
  router.use('/:businessId', requireBusinessReadAccess(pool));

  // GET /api/sales/:businessId - List sales with filters
  router.get('/:businessId', pagination, asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { limit, offset } = req.pagination;
    const { status, paymentMethod, workerId, storeId, startDate, endDate, customerId } = req.query;

    let where = 'WHERE s.business_id = $1';
    const params = [businessId];
    let paramIndex = 2;

    if (status) {
      where += ` AND s.status = $${paramIndex++}`;
      params.push(status);
    }
    if (paymentMethod) {
      where += ` AND s.payment_method = $${paramIndex++}`;
      params.push(paymentMethod);
    }
    if (workerId) {
      where += ` AND s.worker_id = $${paramIndex++}`;
      params.push(workerId);
    }
    if (storeId) {
      where += ` AND s.store_id = $${paramIndex++}`;
      params.push(storeId);
    }
    if (customerId) {
      where += ` AND s.customer_id = $${paramIndex++}`;
      params.push(customerId);
    }
    if (startDate) {
      where += ` AND s.created_at >= $${paramIndex++}`;
      params.push(startDate);
    }
    if (endDate) {
      where += ` AND s.created_at <= $${paramIndex++}`;
      params.push(endDate);
    }

    // Count with the same filters applied - previously this counted every
    // sale for the business regardless of status/date/etc filters, so
    // totalPages (and therefore "is there a next page") was wrong for any
    // filtered view.
    const countResult = await pool.query(`SELECT COUNT(*) FROM sales s ${where}`, params);
    const total = parseInt(countResult.rows[0].count);

    // Page the `sales` rows first (cheap - index-backed filter/sort/limit
    // with no join), then join sale_items only for that page's ids.
    // Previously this left-joined and GROUP BY/json_agg'd across *every*
    // matching sale (fanning out one row per item) before applying
    // LIMIT/OFFSET, so a business with a large sales history paid the cost
    // of aggregating its entire history on every single page request -
    // this is what made sales history/delete/anything touching this
    // endpoint slow to the point of timing out as history grew.
    const pageParams = [...params, limit, offset];
    const salesResult = await pool.query(
      `SELECT s.*,
              CASE
                WHEN LOWER(BTRIM(COALESCE(s.worker_name, ''))) IN ('', 'unknown', 'worker', 'you')
                  THEN worker_identity.full_name
                ELSE s.worker_name
              END AS resolved_worker_name
       FROM sales s
       LEFT JOIN LATERAL (
         SELECT COALESCE(
           (SELECT NULLIF(BTRIM(w.full_name), '')
            FROM workers w
            WHERE w.id = COALESCE(s.worker_id, s.created_by)
              AND w.business_id = s.business_id
            LIMIT 1),
           (SELECT NULLIF(BTRIM(p.full_name), '')
            FROM profiles p
            WHERE p.id = COALESCE(s.worker_id, s.created_by)
            LIMIT 1),
           (SELECT NULLIF(BTRIM(w.full_name), '')
            FROM legacy_auth_identity_links l
            JOIN workers w ON w.id = l.legacy_user_id
            WHERE l.auth_user_id = COALESCE(s.worker_id, s.created_by)
              AND w.business_id = s.business_id
            LIMIT 1),
           (SELECT NULLIF(BTRIM(p.full_name), '')
            FROM legacy_auth_identity_links l
            JOIN profiles p ON p.id = l.auth_user_id
            WHERE l.legacy_user_id = COALESCE(s.worker_id, s.created_by)
               OR l.auth_user_id = COALESCE(s.worker_id, s.created_by)
            LIMIT 1),
           (SELECT NULLIF(BTRIM(p.full_name), '')
            FROM legacy_auth_identity_links l
            JOIN profiles p ON p.id = l.legacy_user_id
            WHERE l.auth_user_id = COALESCE(s.worker_id, s.created_by)
            LIMIT 1)
         ) AS full_name
       ) worker_identity ON TRUE
       ${where}
       ORDER BY s.created_at DESC LIMIT $${paramIndex++} OFFSET $${paramIndex}`,
      pageParams
    );

    const saleIds = salesResult.rows.map((r) => r.id);
    let itemsBySaleId = {};
    if (saleIds.length > 0) {
      const itemsResult = await pool.query(
        'SELECT * FROM sale_items WHERE sale_id = ANY($1::uuid[])',
        [saleIds]
      );
      itemsBySaleId = itemsResult.rows.reduce((acc, item) => {
        (acc[item.sale_id] ||= []).push(item);
        return acc;
      }, {});
    }

    const data = salesResult.rows.map((row) =>
      formatSale({
        ...row,
        worker_name: row.resolved_worker_name || row.worker_name,
        items: itemsBySaleId[row.id] || [],
      })
    );

    res.json({
      data,
      pagination: { page: req.pagination.page, limit, total, totalPages: Math.ceil(total / limit) },
    });
  }));

  // GET /api/sales/:businessId/summary - Sales summary
  router.get('/:businessId/summary', asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const { period, startDate, endDate, saleType } = req.query;

    let dateFilter;
    const params = [businessId];
    if (startDate && endDate) {
      params.push(startDate, endDate);
      dateFilter = 's.created_at >= $2 AND s.created_at <= $3';
    } else if (period === 'today') {
      dateFilter = "s.created_at >= CURRENT_DATE AND s.created_at < CURRENT_DATE + INTERVAL '1 day'";
    } else if (period === 'week') {
      dateFilter = "s.created_at >= date_trunc('week', CURRENT_DATE)";
    } else if (period === 'month') {
      dateFilter = "s.created_at >= date_trunc('month', CURRENT_DATE)";
    } else {
      dateFilter = "s.created_at >= date_trunc('month', CURRENT_DATE)";
    }
    const saleTypeFilter = saleType
      ? ` AND s.sale_type = $${params.push(saleType)}`
      : '';

    const result = await pool.query(`
      SELECT
        COUNT(*)::INTEGER as total_transactions,
        COALESCE(SUM(s.final_amount), 0)::DECIMAL(12,2) as total_revenue,
        COALESCE(AVG(s.final_amount), 0)::DECIMAL(12,2) as average_sale,
        COALESCE(SUM(s.discount_amount), 0)::DECIMAL(12,2) as total_discounts,
        (SELECT COALESCE(jsonb_object_agg(method, total), '{}'::jsonb) FROM (
          SELECT COALESCE(component->>'method', sx.payment_method, 'unknown') AS method,
                 SUM(COALESCE(NULLIF(component->>'amount','')::numeric, sx.final_amount))::DECIMAL(12,2) AS total
          FROM sales sx
          LEFT JOIN LATERAL jsonb_array_elements(
            CASE WHEN jsonb_typeof(sx.payment_breakdown) = 'array' THEN sx.payment_breakdown ELSE '[]'::jsonb END
          ) component ON true
          WHERE sx.business_id = $1 AND sx.status = 'completed'
            AND ${dateFilter.replaceAll('s.', 'sx.')}${saleTypeFilter.replaceAll('s.', 'sx.')}
          GROUP BY method
        ) payment_totals) AS payment_breakdown
      FROM sales s
      WHERE s.business_id = $1 AND s.status = 'completed' AND ${dateFilter}${saleTypeFilter}
      GROUP BY s.business_id
    `, params);

    if (result.rows.length === 0) {
      return res.json({
        total_transactions: 0, total_revenue: 0, average_sale: 0,
        total_discounts: 0, payment_breakdown: {},
      });
    }
    res.json(result.rows[0]);
  }));

  // GET /api/sales/:businessId/daily/:date - Daily sales breakdown
  router.get('/:businessId/daily/:date', asyncHandler(async (req, res) => {
    const { businessId, date } = req.params;
    const result = await pool.query(
      `SELECT * FROM get_daily_sales_summary($1, $2::DATE)`,
      [businessId, date]
    );
    res.json(result.rows[0] || { total_sales: 0, transaction_count: 0, average_sale: 0, payment_breakdown: [] });
  }));

  // GET /api/sales/:businessId/:id - Get single sale with items
  router.get('/:businessId/:id', asyncHandler(async (req, res) => {
    const { businessId, id } = req.params;
    const result = await pool.query(
      `SELECT s.*,
              CASE
                WHEN LOWER(BTRIM(COALESCE(s.worker_name, ''))) IN ('', 'unknown', 'worker', 'you')
                  THEN worker_identity.full_name
                ELSE s.worker_name
              END AS resolved_worker_name,
              COALESCE(json_agg(si.*) FILTER (WHERE si.id IS NOT NULL), '[]') as items
       FROM sales s
       LEFT JOIN LATERAL (
         SELECT COALESCE(
           (SELECT NULLIF(BTRIM(w.full_name), '')
            FROM workers w
            WHERE w.id = COALESCE(s.worker_id, s.created_by)
              AND w.business_id = s.business_id
            LIMIT 1),
           (SELECT NULLIF(BTRIM(p.full_name), '')
            FROM profiles p
            WHERE p.id = COALESCE(s.worker_id, s.created_by)
            LIMIT 1),
           (SELECT NULLIF(BTRIM(w.full_name), '')
            FROM legacy_auth_identity_links l
            JOIN workers w ON w.id = l.legacy_user_id
            WHERE l.auth_user_id = COALESCE(s.worker_id, s.created_by)
              AND w.business_id = s.business_id
            LIMIT 1),
           (SELECT NULLIF(BTRIM(p.full_name), '')
            FROM legacy_auth_identity_links l
            JOIN profiles p ON p.id = l.auth_user_id
            WHERE l.legacy_user_id = COALESCE(s.worker_id, s.created_by)
               OR l.auth_user_id = COALESCE(s.worker_id, s.created_by)
            LIMIT 1),
           (SELECT NULLIF(BTRIM(p.full_name), '')
            FROM legacy_auth_identity_links l
            JOIN profiles p ON p.id = l.legacy_user_id
            WHERE l.auth_user_id = COALESCE(s.worker_id, s.created_by)
            LIMIT 1)
         ) AS full_name
       ) worker_identity ON TRUE
       LEFT JOIN sale_items si ON si.sale_id = s.id
       WHERE s.id = $1 AND s.business_id = $2
       GROUP BY s.id`,
      [id, businessId]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Sale not found' });
    }
    res.json(formatSale({
      ...result.rows[0],
      worker_name: result.rows[0].resolved_worker_name || result.rows[0].worker_name,
    }));
  }));

  // POST /api/sales/:businessId - Create sale with items.
  // Accepts an optional client-supplied id for idempotent offline-sync
  // retries (SalesRepositorySupabase.syncSaleToFirestore sends the locally
  // generated sale id so a retry after a partial failure - e.g. sale
  // created but the inventory decrement failed - doesn't create a second,
  // duplicate sale). If a sale with that id already exists, it's returned
  // as-is rather than re-inserted.
  router.post('/:businessId', (req, res, next) => {
    req.body.final_amount ??= req.body.finalAmount ?? req.body.totalAmount ?? req.body.total;
    req.body.payment_method ??= req.body.paymentMethod;
    next();
  }, requireFields('final_amount', 'payment_method'), asyncHandler(async (req, res) => {
    const { businessId } = req.params;
    const body = req.body || {};
    const aliases = {
      customer_id: 'customerId', store_id: 'storeId', worker_id: 'workerId',
      worker_name: 'workerName', total_amount: 'totalAmount',
      discount_amount: 'discountAmount', tax_amount: 'taxAmount',
      final_amount: 'finalAmount', payment_method: 'paymentMethod',
      payment_breakdown: 'paymentBreakdown', created_by: 'createdBy',
      created_at: 'createdAt', sale_type: 'saleType',
    };
    for (const [snake, camel] of Object.entries(aliases)) {
      body[snake] ??= body[camel];
    }
    if (Array.isArray(body.items)) {
      body.items = body.items.map((raw) => {
        const item = raw && typeof raw === 'object' ? raw : {};
        return {
          ...item,
          product_id: item.product_id ?? item.productId ?? item.product_id,
          product_name: item.product_name ?? item.productName ?? item.name,
          unit_price: item.unit_price ?? item.unitPrice ?? item.price,
          sale_unit_multiplier: item.sale_unit_multiplier ?? item.saleUnitMultiplier ?? 1,
          pricing_mode: item.pricing_mode ?? item.pricingMode,
          inventory_unit: item.inventory_unit ?? item.inventoryUnit ?? item.unit,
          sale_unit: item.sale_unit ?? item.saleUnit ?? item.unit,
        };
      });
    }
    if (!body.sale_type && /fuel|petrol|diesel|kerosene|gas/i.test(body.category || '')) {
      body.sale_type = 'fuel';
    }
    const {
      id: rawId, customer_id, store_id, worker_id, worker_name,
      total_amount, discount_amount, tax_amount, final_amount,
      payment_method, status, notes, created_by, sale_type, items,
      created_at, payment_breakdown,
    } = req.body;

    // Older offline clients use human-readable IDs such as SALE-<timestamp>.
    // Map those deterministically to UUIDs so retries remain idempotent.
    const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    const id = rawId
      ? UUID_RE.test(rawId)
        ? rawId
        : deterministicLegacySaleId(businessId, rawId)
      : null;

    const client = await pool.connect();
    try {
      await client.query('BEGIN');

    if (id) {
      const existing = await client.query(
        'SELECT * FROM sales WHERE id = $1 AND business_id = $2 FOR UPDATE',
        [id, businessId]
      );
      if (existing.rows.length > 0) {
        const existingItems = await client.query(
          'SELECT * FROM sale_items WHERE sale_id = $1', [id]
        );
        await client.query('COMMIT');
        return res.status(200).json({
          ...existing.rows[0], items: existingItems.rows, alreadyExisted: true,
        });
      }
    }

    // created_at defaults to NOW() for a normal online sale, but an offline
    // sale synced later must keep the moment it actually happened (its own
    // client-captured timestamp) - otherwise it lands in the sync day's
    // sales report instead of the day it was rung up.
    const createdAt = created_at ? new Date(created_at) : null;
    const validCreatedAt = createdAt && !Number.isNaN(createdAt.getTime()) ? createdAt : null;

    const firstItem = Array.isArray(items) && items.length > 0 ? items[0] : null;
    const saleType = sale_type || 'retail';
    const fuelPattern = /(fuel|petrol|diesel|kerosene|petroleum|pump|pms|ago|dpk|gas)/i;
    const productIds = [...new Set((items || [])
      .map((item) => item.product_id)
      .filter((productId) => productId && UUID_RE.test(productId)))];
    const productsResult = productIds.length > 0
      ? await client.query(
        `SELECT id, category, name, unit FROM inventory
         WHERE business_id = $1 AND id = ANY($2::uuid[]) FOR UPDATE`,
        [businessId, productIds]
      )
      : { rows: [] };
    const fuelProductIds = new Set(productsResult.rows
      .filter((product) => fuelPattern.test(
        `${product.category || ''} ${product.name || ''} ${product.unit || ''}`
      ))
      .map((product) => product.id));
    const isFuelSale = fuelPattern.test(saleType) || fuelProductIds.size > 0;

    if (isFuelSale && !firstItem) {
      const error = new Error('Fuel sale must include at least one inventory item');
      error.statusCode = 400;
      error.expose = true;
      throw error;
    }
    const finalAmountNumber = Number.parseFloat(final_amount) || 0;
    if (isFuelSale && firstItem && finalAmountNumber > 0) {
      const productId = firstItem.product_id || null;
      const quantity = Number.parseFloat(firstItem.quantity) || 0;
      if (!productId || !UUID_RE.test(productId)) {
        const error = new Error('Fuel sale item must reference a valid inventory product');
        error.statusCode = 400;
        error.expose = true;
        throw error;
      }
      const productResult = await client.query(
        'SELECT id FROM inventory WHERE id = $1 AND business_id = $2 FOR UPDATE',
        [productId, businessId]
      );
      if (productResult.rows.length === 0) {
        const error = new Error('Fuel product was not found in this business inventory');
        error.statusCode = 400;
        error.expose = true;
        throw error;
      }
      const duplicate = await client.query(
        `SELECT s.*, COALESCE(json_agg(si.*) FILTER (WHERE si.id IS NOT NULL), '[]') as items
         FROM sales s
         LEFT JOIN sale_items si ON si.sale_id = s.id
         WHERE s.business_id = $1
           AND LOWER(COALESCE(s.sale_type, '')) ~ '(fuel|petrol|diesel|kerosene|petroleum|pump|pms|ago|dpk|gas)'
           AND ABS(COALESCE(s.final_amount, 0) - $2) < 0.01
           AND COALESCE(s.worker_id::text, '') = COALESCE($3::text, '')
           AND s.created_at BETWEEN COALESCE($4::timestamptz, NOW()) - INTERVAL '2 minutes'
                            AND COALESCE($4::timestamptz, NOW()) + INTERVAL '2 minutes'
           AND EXISTS (
             SELECT 1
             FROM sale_items dsi
             WHERE dsi.sale_id = s.id
               AND COALESCE(dsi.product_id::text, '') = COALESCE($5::text, '')
               AND ABS(COALESCE(dsi.quantity, 0) - $6) < 0.000001
           )
         GROUP BY s.id
         ORDER BY s.created_at DESC
         LIMIT 1`,
        [
          businessId,
          finalAmountNumber,
          worker_id || null,
          validCreatedAt,
          productId,
          quantity,
        ]
      );
      if (duplicate.rows.length > 0) {
        await client.query('COMMIT');
        return res.status(200).json({
          ...duplicate.rows[0],
          items: duplicate.rows[0].items || [],
          alreadyExisted: true,
          duplicateMatchedBy: 'time_amount_product_quantity',
        });
      }
    }

    // Create sale
    const saleResult = await client.query(
      `INSERT INTO sales (id, business_id, customer_id, store_id, worker_id, worker_name,
        total_amount, discount_amount, tax_amount, final_amount,
        payment_method, payment_breakdown, status, notes, created_by, sale_type, created_at)
       VALUES (COALESCE($1, uuid_generate_v4()), $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, COALESCE($12::jsonb, '[]'::jsonb), $13, $14, $15, $16, COALESCE($17, NOW()))
       ON CONFLICT (id) DO NOTHING
       RETURNING *`,
      [id || null, businessId, customer_id || null, store_id || null, worker_id || null,
       (await resolveWorkerName(client, businessId, worker_id, req.user.id)) || usableWorkerName(worker_name),
       total_amount || final_amount, discount_amount || 0, tax_amount || 0, final_amount,
       payment_method,
        normalizePaymentBreakdownParam(payment_breakdown),
       status || 'completed', notes || null, created_by || worker_id || req.user.id, saleType,
       validCreatedAt]
    );
    if (saleResult.rows.length === 0 && id) {
      const existing = await client.query(
        'SELECT * FROM sales WHERE id = $1 AND business_id = $2',
        [id, businessId]
      );
      if (existing.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(409).json({ error: 'Sale id is already used by another business' });
      }
      const existingItems = await client.query(
        'SELECT * FROM sale_items WHERE sale_id = $1', [id]
      );
      await client.query('COMMIT');
      return res.status(200).json({
        ...existing.rows[0], items: existingItems.rows, alreadyExisted: true,
      });
    }
    const sale = saleResult.rows[0];

    // Insert sale items
    if (items && Array.isArray(items) && items.length > 0) {
      const collectedBarInvoice = saleType === 'bar'
        ? await client.query(
          `SELECT 1 FROM bar_invoices
           WHERE id = $1 AND business_id = $2
             AND status IN ('collected', 'converted')
           LIMIT 1`,
          [sale.id, businessId]
        )
        : null;
      const inventoryAlreadyConsumed =
        (collectedBarInvoice?.rows.length ?? 0) > 0;

      for (const item of items) {
        const productId = item.product_id && UUID_RE.test(item.product_id)
          ? item.product_id
          : null;
        const quantity = Number(item.quantity);
        const multiplier = Number(item.sale_unit_multiplier ?? 1);
        if (!Number.isFinite(quantity) || quantity <= 0 ||
            !Number.isFinite(multiplier) || multiplier <= 0) {
          const error = new Error('Sale item quantity must be greater than zero');
          error.statusCode = 400;
          error.expose = true;
          throw error;
        }
        if (isFuelSale && (!productId || !fuelProductIds.has(productId)) && !fuelPattern.test(saleType)) {
          const error = new Error('Fuel sale item must reference a valid inventory product');
          error.statusCode = 400;
          error.expose = true;
          throw error;
        }
        await client.query(
          `INSERT INTO sale_items (sale_id, product_id, product_name, quantity, unit_price, discount, total,
            pricing_mode, inventory_unit, sale_unit, sale_unit_multiplier)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`,
          [sale.id, productId, item.product_name,
           item.quantity, item.unit_price, item.discount || 0, item.total,
           item.pricing_mode || null, item.inventory_unit || null,
           item.sale_unit || null, item.sale_unit_multiplier || 1]
        );

        // Fuel stock is deducted by the database trigger so the same rule
        // also covers legacy clients writing sale_items through /rest/v1.
        if (productId &&
            !inventoryAlreadyConsumed &&
            !fuelProductIds.has(productId) &&
            !fuelPattern.test(saleType)) {
          const qty = quantity * multiplier;
          await client.query(
            'UPDATE inventory SET quantity = GREATEST(0, quantity - $1), updated_at = NOW() WHERE id = $2 AND business_id = $3',
            [qty, productId, businessId]
          );
        }
      }
    }

    // Credit portion (sell now, pay later). Written in the same transaction
    // as the sale so it cannot exist without it. The limit is enforced for
    // live sales only: an offline sale synced later already happened, and
    // rejecting it would lose a real sale.
    const creditAmount = Number.parseFloat(body.credit_amount ?? body.creditAmount) || 0;
    if (creditAmount > 0) {
      if (!customer_id) {
        const error = new Error('A credit sale needs a customer');
        error.statusCode = 400; error.expose = true; throw error;
      }
      const cust = await client.query(
        'SELECT credit_limit FROM customers WHERE id = $1 AND business_id = $2 FOR UPDATE',
        [customer_id, businessId]
      );
      if (cust.rows.length === 0) {
        const error = new Error('Customer not found');
        error.statusCode = 400; error.expose = true; throw error;
      }
      if (!validCreatedAt) {
        const owed = await client.query(
          `SELECT COALESCE(SUM(CASE WHEN entry_type = 'charge' THEN amount ELSE -amount END), 0) AS bal
           FROM customer_ledger WHERE business_id = $1 AND customer_id = $2`,
          [businessId, customer_id]
        );
        const limit = Number(cust.rows[0].credit_limit) || 0;
        if (Number(owed.rows[0].bal) + creditAmount > limit + 0.005) {
          const error = new Error('Credit limit exceeded for this customer');
          error.statusCode = 409; error.expose = true; throw error;
        }
      }
      await client.query(
        `INSERT INTO customer_ledger (business_id, customer_id, sale_id, entry_type, amount, due_date, created_by, created_by_name)
         VALUES ($1, $2, $3, 'charge', $4, $5, $6, $7)
         ON CONFLICT DO NOTHING`,
        [businessId, customer_id, sale.id, creditAmount,
         body.credit_due_date ?? body.creditDueDate ?? null,
         req.user.id, sale.worker_name || null]
      );
    }

    // Update customer total purchases
    if (customer_id) {
      await client.query(
        'UPDATE customers SET total_purchases = total_purchases + $1, total_spent = total_spent + $1, updated_at = NOW() WHERE id = $2 AND business_id = $3',
        [final_amount, customer_id, businessId]
      );
    }

    await client.query('COMMIT');
    res.status(201).json({ ...sale, items: items || [] });
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }));

  // PUT /api/sales/:businessId/:id - Update sale metadata (not items/inventory)
  router.put('/:businessId/:id', asyncHandler(async (req, res) => {
    const { businessId, id } = req.params;
    // Clients that sync a locally-queued sale try PUT first and fall back to
    // POST on 404. A non-UUID id (e.g. an offline sale's local "SALE-..."
    // label) can never match a real row - fail fast with 404 instead of
    // letting the uuid cast throw a 500, so that fallback actually triggers.
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) {
      return res.status(404).json({ error: 'Sale not found' });
    }
    const {
      customer_id, store_id, worker_id, worker_name,
      total_amount, discount_amount, tax_amount, final_amount,
      payment_method, payment_breakdown, status, notes,
    } = req.body;

    const fields = [];
    const params = [];
    let paramIndex = 1;
    const set = (col, val) => {
      if (val !== undefined) { fields.push(`${col} = $${paramIndex++}`); params.push(val); }
    };
    set('customer_id', customer_id);
    set('store_id', store_id);
    set('worker_id', worker_id);
    set('worker_name', worker_name);
    set('total_amount', total_amount);
    set('discount_amount', discount_amount);
    set('tax_amount', tax_amount);
    set('final_amount', final_amount);
    set('payment_method', payment_method);
    if (payment_breakdown !== undefined) {
      fields.push(`payment_breakdown = $${paramIndex++}::jsonb`);
      params.push(normalizePaymentBreakdownParam(payment_breakdown));
    }
    set('status', status);
    set('notes', notes);

    if (fields.length === 0) {
      return res.status(400).json({ error: 'No fields to update' });
    }

    fields.push('updated_at = NOW()');
    params.push(id, businessId);

    const result = await pool.query(
      `UPDATE sales SET ${fields.join(', ')} WHERE id = $${paramIndex++} AND business_id = $${paramIndex} RETURNING *`,
      params
    );

    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Sale not found' });
    }
    res.json(result.rows[0]);
  }));

  // DELETE /api/sales/:businessId/:id - Delete sale (restore inventory,
  // log an audit record). Atomic: restock, audit log, and delete all happen
  // in one transaction so a failure partway through doesn't leave inventory
  // restored without a matching deletion (or vice versa).
  router.delete('/:businessId/:id', asyncHandler(async (req, res) => {
    const { businessId, id } = req.params;
    const reason = (req.body && req.body.reason) || null;

    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      const saleResult = await client.query(
        'SELECT * FROM sales WHERE id = $1 AND business_id = $2 FOR UPDATE',
        [id, businessId]
      );
      if (saleResult.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Sale not found' });
      }
      const sale = saleResult.rows[0];

      const itemsResult = await client.query(
        'SELECT * FROM sale_items WHERE sale_id = $1',
        [id]
      );

      const fuelCheck = await client.query(
        `SELECT LOWER(COALESCE($3, '')) ~ '(fuel|petrol|diesel|kerosene|petroleum|pump|pms|ago|dpk|gas)'
             OR EXISTS (
               SELECT 1
                 FROM sale_items si
                 LEFT JOIN inventory i ON i.id = si.product_id AND i.business_id = $2
                WHERE si.sale_id = $1
                  AND LOWER(CONCAT_WS(' ', i.category, i.name, i.unit)) ~ '(fuel|petrol|diesel|kerosene|petroleum|pms|ago|dpk|gas)'
             ) AS is_fuel_sale`,
        [id, businessId, sale.sale_type]
      );
      if (fuelCheck.rows[0]?.is_fuel_sale) {
        await client.query('ROLLBACK');
        return res.status(409).json({
          error: 'Fuel sales cannot be deleted through this route because stock reversal must restore the original badge allocations.',
        });
      }

      for (const item of itemsResult.rows) {
        if (item.product_id) {
          const qty = parseFloat(item.quantity) * parseFloat(item.sale_unit_multiplier || 1);
          await client.query(
            'UPDATE inventory SET quantity = quantity + $1, updated_at = NOW() WHERE id = $2 AND business_id = $3',
            [qty, item.product_id, businessId]
          );
        }
      }

      await client.query(
        `INSERT INTO sale_deletions (business_id, sale_id, deleted_by, reason, sale_snapshot, items_snapshot)
         VALUES ($1, $2, $3, $4, $5, $6)`,
        [businessId, id, req.user.id, reason, JSON.stringify(sale), JSON.stringify(itemsResult.rows)]
      );

      await client.query('DELETE FROM sales WHERE id = $1 AND business_id = $2', [id, businessId]);

      await client.query('COMMIT');
      res.json({ message: 'Sale deleted successfully', id });
    } catch (err) {
      await client.query('ROLLBACK');
      throw err;
    } finally {
      client.release();
    }
  }));

  return router;
};

function formatSale(row) {
  return {
    ...row,
    items: typeof row.items === 'string' ? JSON.parse(row.items) : row.items,
  };
}

function usableWorkerName(value) {
  const name = typeof value === 'string' ? value.trim() : '';
  if (!name || /^(unknown|worker|you)$/i.test(name)) return null;
  return name;
}

async function resolveWorkerName(db, businessId, workerId, actorId) {
  const identityId = workerId || actorId;
  if (!identityId) return null;
  const result = await db.query(
    `SELECT COALESCE(
       (SELECT NULLIF(BTRIM(w.full_name), '')
        FROM workers w
        WHERE w.id = $1::uuid AND w.business_id = $2::uuid
        LIMIT 1),
       (SELECT NULLIF(BTRIM(p.full_name), '')
        FROM profiles p WHERE p.id = $1::uuid LIMIT 1),
       (SELECT NULLIF(BTRIM(w.full_name), '')
        FROM legacy_auth_identity_links l
        JOIN workers w ON w.id = l.legacy_user_id
        WHERE l.auth_user_id = $1::uuid AND w.business_id = $2::uuid
        LIMIT 1),
       (SELECT NULLIF(BTRIM(p.full_name), '')
        FROM legacy_auth_identity_links l
        JOIN profiles p ON p.id = l.auth_user_id
        WHERE l.legacy_user_id = $1::uuid OR l.auth_user_id = $1::uuid
        LIMIT 1),
       (SELECT NULLIF(BTRIM(p.full_name), '')
        FROM legacy_auth_identity_links l
        JOIN profiles p ON p.id = l.legacy_user_id
        WHERE l.auth_user_id = $1::uuid
        LIMIT 1)
     ) AS full_name`,
    [identityId, businessId]
  );
  return usableWorkerName(result.rows[0]?.full_name);
}

function deterministicLegacySaleId(businessId, rawId) {
  const digest = crypto.createHash('sha1')
    .update(`managecare-sale:${businessId}:${String(rawId)}`)
    .digest();
  const bytes = Buffer.from(digest.subarray(0, 16));
  bytes[6] = (bytes[6] & 0x0f) | 0x50;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = bytes.toString('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20, 32)}`;
}

function normalizePaymentBreakdownParam(value) {
  if (value === undefined || value === null) return null;
  if (typeof value === 'string') {
    try {
      JSON.parse(value);
      return value;
    } catch (_) {
      return JSON.stringify([]);
    }
  }
  return JSON.stringify(value);
}
