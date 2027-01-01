const API = 'https://api.sandbox.co.in';
const SANDBOX_SOURCE = 'GST registry via Sandbox';
const cleanStatus = value => typeof value === 'string' ? value.trim() : '';
const indiaCosSource = 'GST registry via IndiaCos';
const indiaCosRefreshWindow = 30 * 24 * 60 * 60 * 1000;

function verificationContext(gstin, source) {
  return { gstin, source, checkedAt: new Date().toISOString() };
}

function registrationOutcome(status) {
  const normalized = status.toLowerCase();
  if (normalized === 'active') return 'active';
  if (/^(?:inactive|cancelled|canceled|suspended)\b/.test(normalized)) return 'inactive';
  return 'other_status';
}

function unavailable(gstin, message, retryable = false) {
  return { gstin, outcome: 'unavailable', message, retryable };
}

function mapTaxpayer(record, base) {
  const status = cleanStatus(record?.sts);
  if (record?.gstin !== base.gstin || !status) {
    throw new Error('Unexpected registry response');
  }

  const address = record.pradr?.addr ?? {};
  return {
    ...base,
    outcome: registrationOutcome(status),
    status,
    taxpayer: {
      legalName: record.lgnm,
      tradeName: record.tradeNam,
      taxpayerType: record.dty,
      registrationDate: record.rgdt,
      cancellationDate: record.cxdt,
      constitution: record.ctb,
      state: address.stcd,
      address: [...new Set([
        address.flno, address.bno, address.bnm, address.st, address.landMark, address.locality,
        address.loc, address.dst, address.stcd, address.pncd,
      ].filter(Boolean))].join(', '),
      stateJurisdiction: record.stj,
      centralJurisdiction: record.ctj,
      businessActivities: Array.isArray(record.nba) ? record.nba.join(', ') : record.nba,
      eInvoiceStatus: record.einvoiceStatus,
    },
  };
}

export function mapRegistryResult(payload, gstin) {
  const result = payload?.data;
  const base = verificationContext(gstin, SANDBOX_SOURCE);
  if (String(payload?.code) !== '200') throw new Error('Unexpected registry response');
  if (result?.error?.error_cd === 'FO8000') return { ...base, outcome: 'not_found' };
  return mapTaxpayer(result?.data, base);
}

export function createGstinApiRegistry({ key, fetcher = fetch }) {
  return {
    configured: Boolean(key),
    async lookup(gstin) {
      const url = new URL('https://www.gstinapi.in/v1/gstin/' + encodeURIComponent(gstin));
      url.searchParams.set('include', 'profile');
      const response = await fetcher(url, {
        headers: { 'x-api-key': key, accept: 'application/json' },
        redirect: 'error',
        signal: AbortSignal.timeout(25_000),
      });
      const base = verificationContext(gstin, 'GST registry via gstinapi.in');
      if (response.status === 404) return { ...base, outcome: 'not_found' };
      if (response.status === 402) return unavailable(gstin, 'GSTIN API has no lookup credits left.');
      if (response.status === 401 || response.status === 403) {
        return unavailable(gstin, 'GSTIN API could not authenticate the lookup. Check the server credentials.');
      }
      if (response.status === 429 || response.status >= 500) {
        return unavailable(gstin, 'GSTIN API could not check the registry right now. Try again later.', true);
      }
      const payload = await response.json();
      const record = payload?.data;
      const status = cleanStatus(record?.status);
      if (!response.ok || payload.success !== true || payload.gstin !== gstin ||
          (record?.gstin != null && record.gstin !== gstin) || !status ||
          !cleanStatus(record?.legal_name) || payload.test === true || payload.billed_to === 'test') {
        throw new Error('Unexpected or test-only GSTIN API response');
      }
      return {
        ...base,
        status,
        outcome: registrationOutcome(status),
        taxpayer: {
          legalName: record.legal_name,
          tradeName: record.trade_name,
          taxpayerType: record.taxpayer_type,
          registrationDate: record.registration_date,
          cancellationDate: record.cancellation_date,
          constitution: record.business_constitution,
          state: record.state_code,
          address: record.address,
          stateJurisdiction: record.state_jurisdiction,
          centralJurisdiction: record.center_jurisdiction,
        },
      };
    },
  };
}

export function createIndiaCosRegistry({ key, fetcher = fetch }) {
  return {
    configured: Boolean(key),
    async lookup(gstin) {
      const url = new URL('https://indiacos.com/api/v1/gst/' + encodeURIComponent(gstin));
      url.searchParams.set('refresh', 'true');
      const response = await fetcher(url, {
        headers: { authorization: `Bearer ${key}`, accept: 'application/json' },
        redirect: 'error',
        signal: AbortSignal.timeout(29_000),
      });
      if (response.status === 402) {
        return unavailable(gstin, 'IndiaCos has no lookup credits left.');
      }
      if (response.status === 401 || response.status === 403) {
        return unavailable(gstin, 'IndiaCos could not authenticate the lookup. Check the server’s provider credentials.');
      }
      if (response.status === 429 || response.status === 503) {
        return unavailable(gstin, 'IndiaCos cannot complete the lookup right now. Try again later.', true);
      }
      const pending = 'IndiaCos is checking the GST Portal. Try again in a minute.';
      if (response.status === 202) return unavailable(gstin, pending, true);

      const record = await response.json();
      const base = verificationContext(gstin, indiaCosSource);
      if (response.status === 404 && record?.error === 'not_found') {
        return { ...base, outcome: 'not_found' };
      }
      if (!response.ok || record?.gstin !== gstin) throw new Error('Unexpected registry response');
      if (record.profile?.refreshing === true) return unavailable(gstin, pending, true);

      const status = cleanStatus(record.status);
      const readAt = cleanStatus(record.profile?.last_read_from_portal);
      const portalDate = readAt.match(/^\d{4}-\d{2}-\d{2}(?=$|T)/)?.[0];
      const age = Date.parse(base.checkedAt.slice(0, 10)) - Date.parse(portalDate);
      if (!status || !Number.isFinite(age) || age > indiaCosRefreshWindow || age < -86_400_000) {
        return unavailable(gstin, 'IndiaCos has no recent GST Portal reading for this number. Try again later.', true);
      }

      return {
        ...base,
        source: `${indiaCosSource} (portal read ${portalDate})`,
        outcome: registrationOutcome(status),
        status,
        taxpayer: {
          legalName: record.legal_name,
          tradeName: record.trade_name,
          taxpayerType: record.taxpayer_type,
          registrationDate: record.registration_date,
          cancellationDate: record.cancellation_date,
          constitution: record.constitution,
          state: record.address?.state,
          address: record.address?.full,
          stateJurisdiction: record.jurisdiction?.state,
          centralJurisdiction: record.jurisdiction?.centre,
          businessActivities: Array.isArray(record.nature_of_business) ? record.nature_of_business.join(', ') : undefined,
        },
      };
    },
  };
}

export function createAppyflowRegistry({ key, fetcher = fetch }) {
  return {
    configured: Boolean(key),
    async lookup(gstin) {
      const response = await fetcher('https://appyflow.in/api/verifyGST', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ gstNo: gstin, key_secret: key }),
        signal: AbortSignal.timeout(10_000),
      });
      const payload = await response.json();
      if (typeof payload?.message === 'string' && /free credits.*sandbox/i.test(payload.message)) {
        return unavailable(gstin, 'Appyflow free credits return sandbox data. This GSTIN was not verified.');
      }
      if (!response.ok || payload?.error) throw new Error('Registry lookup failed');
      return mapTaxpayer(payload?.taxpayerInfo, verificationContext(gstin, 'GST registry via Appyflow'));
    },
  };
}

export function createRegistry({ key, secret, fetcher = fetch }) {
  let session;
  async function getToken() {
    if (session && Date.now() < session.expiresAt) return session.token;
    const pending = {
      expiresAt: Date.now() + 23 * 60 * 60 * 1000,
      token: (async () => {
        const response = await fetcher(API + '/authenticate', {
          method: 'POST',
          headers: {
            'x-api-key': key, 'x-api-secret': secret, 'x-api-version': '1.0.0',
            'content-type': 'application/json',
          },
          signal: AbortSignal.timeout(10_000),
        });
        if (!response.ok) throw new Error('Provider authentication failed');
        const payload = await response.json();
        if (!payload?.data?.access_token) throw new Error('Missing provider token');
        return payload.data.access_token;
      })(),
    };
    session = pending;
    try {
      return await pending.token;
    } catch (error) {
      if (session === pending) session = undefined;
      throw error;
    }
  }

  async function search(gstin, token) {
    return fetcher(API + '/gst/compliance/public/gstin/search', {
      method: 'POST',
      headers: {
        'x-api-key': key, authorization: token, 'x-api-version': '1.0.0',
        'content-type': 'application/json', 'x-accept-cache': 'false',
      },
      body: JSON.stringify({ gstin }),
      signal: AbortSignal.timeout(10_000),
    });
  }

  return {
    configured: Boolean(key && secret),
    async lookup(gstin) {
      const token = await getToken();
      let response = await search(gstin, token);
      if (response.status === 401) {
        if (session && await session.token === token) session = undefined;
        response = await search(gstin, await getToken());
      }
      if (!response.ok) throw new Error('Registry lookup failed');
      return mapRegistryResult(await response.json(), gstin);
    },
  };
}
