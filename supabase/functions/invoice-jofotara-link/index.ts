// POST { company_id, client_id, secret_key } -> stores a company's JoFotara keys. Owners only.
// POST { company_id, unlink: true } -> removes them.
//
// The keys go to jofotara_links, which no app role can read (supabase/migrations), and are never sent back.
import { json, serve, serviceClient, userClient } from '../_shared/http.ts';

serve(async (req) => {
  const body = await req.json().catch(() => ({}));
  const companyId = body.company_id;
  if (typeof companyId !== 'string') return json({ error: 'company_id is required' }, 400);

  const { data: owner } = await userClient(req).schema('zirr').rpc('is_owner', { company: companyId });
  if (owner !== true) return json({ error: 'Only the company owner can link JoFotara.' }, 403);

  const admin = serviceClient();
  if (body.unlink === true) {
    await admin.from('jofotara_links').delete().eq('company_id', companyId);
    await admin.from('company_settings').update({ jofotara_linked: false }).eq('company_id', companyId);
    return json({ linked: false });
  }

  const clientId = String(body.client_id ?? '').trim();
  const secretKey = String(body.secret_key ?? '').trim();
  if (clientId.length < 8 || secretKey.length < 8) return json({ error: 'Enter the Client ID and Secret Key from the JoFotara portal.' }, 422);

  const { data: user } = await userClient(req).auth.getUser();
  const { error } = await admin
    .from('jofotara_links')
    .upsert({ company_id: companyId, client_id: clientId, secret_key: secretKey, linked_by: user.user?.id ?? null, linked_at: new Date().toISOString() });
  if (error) throw error;
  await admin.from('company_settings').update({ jofotara_linked: true }).eq('company_id', companyId);
  return json({ linked: true });
});
