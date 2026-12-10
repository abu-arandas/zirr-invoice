// POST { company_id, locale, messages: [{ role: 'user' | 'assistant', content }], stream? } -> { reply, draft? }
//
// With `stream: true` the reply comes as server-sent events while Claude writes it, so the app shows the first words
// in about a second instead of after the whole answer: `data: {"text": "..."}` for each piece, `{"reset": true}` when
// what came so far is to be dropped (a fallback model takes over), `{"replace": "..."}` for a refusal or a reply that
// is only a draft, `{"draft": {...}}` once the answer is complete, and `{"error": "..."}` if it breaks off. Errors
// before the reply starts are the usual JSON with a status.
//
// Zirr Agent inside Zirr Invoice. It answers questions about the company's invoices (why one was rejected, what is
// due, how JoFotara works) and drafts new invoices from plain words ("invoice Al Amal for 3 consulting hours").
// A draft comes back to the app, which opens it in the invoice editor; the agent never saves or sends anything.
//
// It sees only what the caller can see: the context is read with the caller's own client (row-level security).
// Needs the ANTHROPIC_API_KEY secret; ZIRR_AGENT_MODEL changes the model (supabase/functions/README.md).
import Anthropic from 'npm:@anthropic-ai/sdk@1.14.0';

import { takeAgentRequest } from '../_shared/agent_limit.ts';
import { cors, json, serve, userClient } from '../_shared/http.ts';

const MODEL = Deno.env.get('ZIRR_AGENT_MODEL') ?? 'claude-opus-5-5';

const SYSTEM = `You are Zirr Agent, the assistant inside Zirr Invoice, an e-invoicing product by Arandas Tech for companies in Jordan.
Invoices are issued through JoFotara, the national e-invoicing system of the Income and Sales Tax Department (ISTD).

What you do:
- Answer questions about this company's invoices, customers and items, using only the data given below. Never invent numbers.
- Explain JoFotara rejections in plain words and say exactly what to change.
- When the user asks to create or draft an invoice, call the draft_invoice tool. Use customer and item ids from the data when they match; otherwise leave customer_id empty and describe the lines. Prices are in JOD before tax. General sales tax is 16% (category S); use Z for exempt and O for zero-rated items only when the item says so.
- You cannot send, change or delete invoices. The user reviews every draft in the editor and sends it themselves.

Reply in the user's language (Arabic or English), briefly, in plain sentences. Amounts in JOD with 3 decimals.`;

const DRAFT_TOOL = {
  name: 'draft_invoice',
  description: 'Prepare an invoice draft for the user to review in the editor. Nothing is saved or sent.',
  strict: true,
  input_schema: {
    type: 'object' as const,
    additionalProperties: false,
    required: ['customer_id', 'payment', 'note', 'lines'],
    properties: {
      customer_id: { type: ['string', 'null'], description: 'Id of an existing customer, or null.' },
      payment: { type: 'string', enum: ['cash', 'receivable'] },
      note: { type: ['string', 'null'] },
      lines: {
        type: 'array',
        items: {
          type: 'object',
          additionalProperties: false,
          required: ['description', 'quantity', 'unit_price', 'tax_category'],
          properties: {
            description: { type: 'string' },
            quantity: { type: 'number' },
            unit_price: { type: 'number' },
            tax_category: { type: 'string', enum: ['S', 'Z', 'O'] },
          },
        },
      },
    },
  },
};

serve(async (req) => {
  const body = await req.json().catch(() => ({}));
  const companyId = body.company_id;
  const history = Array.isArray(body.messages) ? body.messages : [];
  if (typeof companyId !== 'string' || history.length === 0) return json({ error: 'company_id and messages are required' }, 400);
  if (!Deno.env.get('ANTHROPIC_API_KEY')) {
    return json({ error: 'Zirr Agent is not switched on for this workspace yet.' }, 503);
  }

  const db = userClient(req);
  const [company, customers, items, invoices] = await Promise.all([
    db.from('companies').select('name, tax_number, jofotara_linked').eq('id', companyId).maybeSingle(),
    db.from('customers').select('id, name, id_type').eq('company_id', companyId).order('name').limit(200),
    db.from('items').select('id, name, unit_price, tax_category, tax_rate').eq('company_id', companyId).order('name').limit(200),
    db
      .from('invoices')
      .select('number, kind, status, issue_date, total, tax_total, jofotara_message, customer:customers(name)')
      .eq('company_id', companyId)
      .order('created_at', { ascending: false })
      .limit(50),
  ]);
  if (!company.data) return json({ error: 'Company not found' }, 404);

  const data = JSON.stringify({ company: company.data, customers: customers.data, items: items.data, recent_invoices: invoices.data });
  const messages = history
    // An empty turn (an answer that was only a draft) is refused by the API, so it is left out.
    .filter(
      (m: { role?: string; content?: unknown }) =>
        (m.role === 'user' || m.role === 'assistant') && typeof m.content === 'string' && m.content.trim() !== '',
    )
    .slice(-20)
    .map((m: { role: 'user' | 'assistant'; content: string }) => ({ role: m.role, content: m.content.slice(0, 4000) }));
  // The conversation sent to the model starts with the person's words.
  while (messages.length && messages[0].role === 'assistant') messages.shift();
  if (messages.length === 0) return json({ error: 'company_id and messages are required' }, 400);

  // Counted against the person's and the company's daily allowance before Claude is asked.
  const refused = await takeAgentRequest(db, companyId, 'invoice', body.locale);
  if (refused) return json({ error: refused.error }, refused.status);

  const client = new Anthropic();
  const params: Anthropic.Beta.Messages.MessageCreateParamsNonStreaming = {
    model: MODEL,
    max_tokens: 4000,
    // Server-side fallback (another model answers a request the safety checks decline) exists on the larger models
    // only; Haiku has none, and the request is rejected if it asks for one.
    ...(MODEL.startsWith('claude-haiku') ? {} : { betas: ['server-side-fallback-2026-07-01'], fallbacks: 'default' }),
    output_config: { effort: 'low' },
    system: [
      { type: 'text', text: SYSTEM, cache_control: { type: 'ephemeral' } },
      { type: 'text', text: `Language of the app: ${body.locale === 'ar' ? 'Arabic' : 'English'}.\nCompany data:\n${data}` },
    ],
    tools: [DRAFT_TOOL],
    messages,
  };
  const refusal = body.locale === 'ar' ? 'لا أستطيع المساعدة في هذا الطلب.' : "I can't help with that request.";
  // A reply cut at max_tokens says so, and its draft (possibly half written) is dropped.
  const cut = body.locale === 'ar' ? '\n\n(انقطع الرد لطوله. اطلب جزءاً أصغر.)' : '\n\n(The reply was cut short. Ask for a smaller part.)';
  const draftOnly = body.locale === 'ar' ? 'جهّزت مسودة الفاتورة. راجعها ثم احفظها.' : 'Here is the draft. Review it, then save it.';
  const answer = (message: Anthropic.Beta.Messages.BetaMessage) => {
    let reply = '';
    let draft: unknown = null;
    for (const block of message.content) {
      if (block.type === 'text') reply += block.text;
      if (block.type === 'tool_use' && block.name === 'draft_invoice') draft = block.input;
    }
    return { reply: reply.trim(), draft };
  };

  if (body.stream === true) {
    const stream = client.beta.messages.stream(params);
    const encoder = new TextEncoder();
    const events = new ReadableStream<Uint8Array>({
      async start(out) {
        const send = (event: Record<string, unknown>) => out.enqueue(encoder.encode(`data: ${JSON.stringify(event)}\n\n`));
        try {
          for await (const event of stream) {
            if (event.type === 'content_block_start' && event.content_block.type === 'fallback') send({ reset: true });
            if (event.type === 'content_block_delta' && event.delta.type === 'text_delta') send({ text: event.delta.text });
          }
          const final = await stream.finalMessage();
          if (final.stop_reason === 'refusal') {
            send({ replace: refusal });
          } else if (final.stop_reason === 'max_tokens') {
            send({ text: cut });
          } else {
            const { reply, draft } = answer(final);
            if (!reply && draft) send({ replace: draftOnly });
            if (draft) send({ draft });
          }
        } catch (e) {
          console.error(e);
          send({ error: 'Zirr Agent could not answer. Try again.' });
        }
        out.close();
      },
      cancel() {
        stream.abort();
      },
    });
    return new Response(events, { headers: { ...cors, 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache' } });
  }

  const response = await client.beta.messages.create(params);
  if (response.stop_reason === 'refusal') return json({ reply: refusal });
  if (response.stop_reason === 'max_tokens') return json({ reply: answer(response).reply + cut, draft: null });
  const { reply, draft } = answer(response);
  return json({ reply: reply || (draft ? draftOnly : ''), draft });
});
