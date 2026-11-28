// What every Edge Function shares: CORS, JSON answers, and the two Supabase clients.
import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2.119.2';

export const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

/// The caller's own client: every read goes through row-level security, so it proves which company they belong to.
export function userClient(req: Request): SupabaseClient {
  return createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    auth: { persistSession: false },
  });
}

/// The service-role client: only for what the app may never do itself (the JoFotara keys, JoFotara's answer).
export function serviceClient(): SupabaseClient {
  return createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
}

/// Runs [handler] for POSTs, answers CORS preflights, and turns a thrown error into a 500 with no internals.
export function serve(handler: (req: Request) => Promise<Response>) {
  Deno.serve(async (req) => {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
    if (req.method !== 'POST') return json({ error: 'POST only' }, 405);
    try {
      return await handler(req);
    } catch (e) {
      console.error(e);
      return json({ error: 'Something went wrong. Try again.' }, 500);
    }
  });
}
