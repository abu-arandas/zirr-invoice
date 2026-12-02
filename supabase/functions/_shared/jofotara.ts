// Sends an invoice to JoFotara and reads its answer. Plain TypeScript: the fetch function is passed in, so tests
// give it a recorded answer.

export const JOFOTARA_URL = 'https://backend.jofotara.gov.jo/core/invoices/';

export interface Credentials {
  clientId: string;
  secretKey: string;
}

export interface JoFotaraResult {
  /// cleared: accepted, with a QR code. rejected: JoFotara refused the invoice (see message).
  /// error: JoFotara could not be reached or the keys were refused; the invoice can be sent again unchanged.
  outcome: 'cleared' | 'rejected' | 'error';
  httpStatus: number;
  qr?: string;
  uuid?: string;
  message?: string;
  raw?: unknown;
}

type Fetch = (url: string, init: { method: string; headers: Record<string, string>; body: string }) => Promise<{
  status: number;
  text(): Promise<string>;
}>;

const ACCEPTED = new Set(['SUBMITTED', 'ALREADY_SUBMITTED', 'PASS', 'CLEARED', 'ACCEPTED']);

/// Pulls the error lines out of an EINV_RESULTS block, which lists errors and warnings with their messages.
function messagesFrom(body: Record<string, unknown>): string | undefined {
  const results = body['EINV_RESULTS'] as Record<string, unknown> | undefined;
  const list = (results?.['ERRORS'] ?? results?.['errors']) as Array<Record<string, unknown>> | undefined;
  const fromList = list?.map((e) => String(e['EINV_MESSAGE'] ?? e['message'] ?? e['EINV_CODE'] ?? '')).filter(Boolean);
  if (fromList && fromList.length) return fromList.join(' | ');
  const single = body['EINV_MESSAGE'] ?? body['message'] ?? body['error'];
  return single ? String(single) : undefined;
}

export function readAnswer(httpStatus: number, text: string): JoFotaraResult {
  let body: Record<string, unknown> = {};
  try {
    body = JSON.parse(text);
  } catch {
    // JoFotara sometimes answers errors as plain text.
  }
  const status = String(body['EINV_STATUS'] ?? '').toUpperCase();
  const qr = (body['EINV_QR'] ?? body['qrCode']) as string | undefined;
  const uuid = (body['EINV_INV_UUID'] ?? body['uuid']) as string | undefined;
  if (httpStatus === 200 && (ACCEPTED.has(status) || (!status && qr))) {
    return { outcome: 'cleared', httpStatus, qr, uuid, raw: body };
  }
  const message = messagesFrom(body) ?? (text.slice(0, 500) || undefined);
  // 400 (and a 200 without SUBMITTED) is JoFotara reading the invoice and refusing it.
  if (httpStatus === 400 || httpStatus === 200) return { outcome: 'rejected', httpStatus, message: message ?? status, raw: body };
  const reason: Record<number, string> = {
    401: 'JoFotara refused the Client ID or Secret Key.',
    403: 'JoFotara refused the Client ID or Secret Key.',
    500: 'JoFotara did not accept the tax number, the income source sequence or a tax rate on this invoice.',
    504: 'JoFotara could not be reached. Try again in a few minutes.',
  };
  return { outcome: 'error', httpStatus, message: reason[httpStatus] ?? message ?? `JoFotara answered ${httpStatus}.`, raw: body };
}

export async function send(xmlBase64: string, creds: Credentials, fetchFn: Fetch): Promise<JoFotaraResult> {
  try {
    const res = await fetchFn(JOFOTARA_URL, {
      method: 'POST',
      headers: { 'Client-Id': creds.clientId, 'Secret-Key': creds.secretKey, 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({ invoice: xmlBase64 }),
    });
    return readAnswer(res.status, await res.text());
  } catch (e) {
    // The cause goes to the function's log; the person gets a message the app can translate.
    console.error('JoFotara could not be reached', e);
    return { outcome: 'error', httpStatus: 0, message: 'JoFotara could not be reached. Try again in a few minutes.' };
  }
}
