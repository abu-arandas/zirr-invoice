// Zirr Agent's daily allowance, shared by every Zirr product (zirr.agent_take in the core migration
// 20261205120000_zirr_agent_usage.sql): 30 requests per person and 100 per company in 24 hours.
//
// Call it with the caller's own client after the request is known to be valid and before Claude is asked: the
// request counts as soon as the allowance says yes, so one person or one company cannot run up the Claude bill.
import type { userClient } from './http.ts';

/// null when the request may go ahead, otherwise the answer to send back (403 or 429), in the app's language.
export async function takeAgentRequest(
  db: ReturnType<typeof userClient>,
  companyId: string,
  product: string,
  locale: unknown,
): Promise<{ status: number; error: string } | null> {
  const ar = locale === 'ar';
  const { data, error } = await db.schema('zirr').rpc('agent_take', { company: companyId, product });
  if (error) {
    return { status: 403, error: ar ? 'لا يمكنك استخدام مساعد زِرّ لهذه الشركة.' : 'You cannot use Zirr Agent for this company.' };
  }
  const take = (data ?? {}) as { ok?: boolean; reason?: string; limit?: number };
  if (take.ok) return null;
  const n = take.limit ?? 0;
  if (take.reason === 'company') {
    return {
      status: 429,
      error: ar
        ? `وصلت شركتك إلى حدّها اليومي من أسئلة مساعد زِرّ (${n} سؤالًا). يتجدّد الحدّ خلال 24 ساعة.`
        : `Your company has used today's ${n} Zirr Agent questions. More free up within 24 hours.`,
    };
  }
  return {
    status: 429,
    error: ar
      ? `وصلت إلى حدّك اليومي من أسئلة مساعد زِرّ (${n} سؤالًا). يتجدّد الحدّ خلال 24 ساعة.`
      : `You have used today's ${n} Zirr Agent questions. More free up within 24 hours.`,
  };
}
