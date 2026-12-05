const assert = require('node:assert/strict');
const { test } = require('node:test');
const express = require('express');
const pumpRoutes = require('../routes/pumps');
const { errorHandler } = require('../middleware/validation');

const businessId = '11111111-1111-4111-8111-111111111111';
const userId = '44444444-4444-4444-8444-444444444444';

test('petroleum badge list returns product and batch movement details with product filtering', async () => {
  const batch = {
    id: '22222222-2222-4222-8222-222222222222',
    badge_code: 'DELIVERY-2026-001',
    product_id: '33333333-3333-4333-8333-333333333333',
    product_name: 'Petrol',
    received_quantity: '800.000',
    remaining_quantity: '625.500',
    source_type: 'procurement',
    created_at: '2026-11-10T10:00:00.000Z',
    last_movement_type: 'sale',
    last_movement_quantity: '-25.000',
    last_movement_at: '2026-11-11T10:00:00.000Z',
  };
  let badgeQuery;
  const pool = {
    async query(sql, params = []) {
      if (sql.includes('FROM business_members')) {
        return { rows: [{ id: 'membership', role: 'owner', is_owner: true }] };
      }
      if (sql.includes('FROM petroleum_badge_batches b')) {
        badgeQuery = { sql, params };
        return { rows: [batch] };
      }
      throw new Error(`Unexpected SQL: ${sql}`);
    },
  };
  const app = express();
  app.use((req, _res, next) => {
    req.user = { id: userId, isAnon: false };
    next();
  });
  app.use('/api/pumps', pumpRoutes(pool));
  app.use(errorHandler);
  const server = app.listen(0);
  try {
    const response = await fetch(
      `http://127.0.0.1:${server.address().port}/api/pumps/${businessId}/badges?productId=${batch.product_id}`,
    );
    assert.equal(response.status, 200);
    assert.deepEqual((await response.json()).data, [batch]);
    assert.match(badgeQuery.sql, /LEFT JOIN inventory/);
    assert.match(badgeQuery.sql, /last_movement_at/);
    assert.deepEqual(badgeQuery.params, [businessId, null, batch.product_id]);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});
