// IGL · função "enviar-push" (Supabase Edge Function)
// GET  -> devolve a chave pública do push (gera o par na primeira vez e guarda em push_config)
// POST {id} -> envia a notificação para os aparelhos inscritos da pessoa (uma vez só)
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

function chaveServico(): string {
  const legada = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legada) return legada;
  try { const v = Object.values(JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}")) as string[]; if (v[0]) return v[0]; } catch (_) { /* segue */ }
  throw new Error("chave de serviço ausente");
}
const sb = createClient(Deno.env.get("SUPABASE_URL")!, chaveServico(), {
  auth: { persistSession: false, autoRefreshToken: false },
});
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "content-type, apikey, authorization, x-client-info",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { ...CORS, "Content-Type": "application/json" } });

async function chaves(): Promise<{ publica: string; privada: string }> {
  const { data } = await sb.from("push_config").select("valor").eq("chave", "vapid").maybeSingle();
  if (data?.valor?.publica) return data.valor;
  const k = webpush.generateVAPIDKeys();
  const valor = { publica: k.publicKey, privada: k.privateKey };
  const { error } = await sb.from("push_config").insert({ chave: "vapid", valor });
  if (error) {
    const r = await sb.from("push_config").select("valor").eq("chave", "vapid").single();
    return r.data!.valor;
  }
  return valor;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    const k = await chaves();
    if (req.method === "GET") return json({ publica: k.publica });

    const { id } = await req.json().catch(() => ({}));
    if (!id) return json({ erro: "id ausente" }, 400);
    const { data: n } = await sb.from("notificacoes").select("*").eq("id", id).maybeSingle();
    if (!n || n.push_enviado) return json({ ok: true, ignorado: true });
    await sb.from("notificacoes").update({ push_enviado: true }).eq("id", id);

    const { data: subs } = await sb.from("push_inscricoes").select("*").eq("membro_id", n.membro_id);
    if (!subs?.length) return json({ ok: true, enviados: 0 });
    webpush.setVapidDetails("mailto:sistemageracaolivre@gmail.com", k.publica, k.privada);
    const corpo = JSON.stringify({ titulo: n.titulo, texto: n.texto, link: n.link, id: n.id });
    let enviados = 0;
    for (const s of subs) {
      try {
        await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, corpo, { TTL: 86400 });
        enviados++;
      } catch (e) {
        const st = (e as { statusCode?: number })?.statusCode;
        if (st === 404 || st === 410) await sb.from("push_inscricoes").delete().eq("id", s.id);
      }
    }
    return json({ ok: true, enviados });
  } catch (e) {
    return json({ erro: String(e) }, 500);
  }
});
