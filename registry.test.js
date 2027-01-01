import assert from 'node:assert/strict';
import test from 'node:test';
import { createGstinApiRegistry } from './registry.js';

const gstin = '36AAECT0606Q1Z3';

function withResponse(status, json = {}) {
  return createGstinApiRegistry({
    key: 'fixture',
    fetcher: async (url, request) => {
      assert.equal(url.origin, 'https://www.gstinapi.in');
      assert.equal(url.pathname, '/v1/gstin/' + gstin);
      assert.equal(request.headers['x-api-key'], 'fixture');
      return new Response(JSON.stringify(json), { status });
    },
  });
}

test('maps cancelled and suspended records to an inactive verdict', async () => {
  for (const status of ['Cancelled', 'Suspended']) {
    const registry = withResponse(200, {
      success: true,
      gstin,
      data: { gstin, status, legal_name: 'Example Merchant', cancellation_date: '2026-09-01' },
    });
    const result = await registry.lookup(gstin);
    assert.equal(result.outcome, 'inactive');
    assert.equal(result.status, status);
    assert.equal(result.taxpayer.cancellationDate, '2026-09-01');
  }
});

test('rejects sandbox and mismatched GSTIN records', async () => {
  const data = { gstin, status: 'Active', legal_name: 'Example Merchant' };
  for (const response of [
    { success: true, gstin, test: true, data },
    { success: true, gstin, data: { ...data, gstin: '27AACCN0053F1ZW' } },
  ]) {
    await assert.rejects(withResponse(200, response).lookup(gstin), /Unexpected or test-only/);
  }
});

test('keeps a missing taxpayer separate from provider errors', async () => {
  assert.equal((await withResponse(404).lookup(gstin)).outcome, 'not_found');
  for (const status of [401, 402, 403, 429, 502, 503]) {
    assert.equal((await withResponse(status).lookup(gstin)).outcome, 'unavailable');
  }
});
