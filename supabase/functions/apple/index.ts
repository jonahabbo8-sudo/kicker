// Kicker+ acheté dans l'app iPhone (App Store).
// À déployer SANS vérification JWT : Apple n'envoie pas de jeton Supabase.
//   - Apple  : POST { signedPayload }        notifications serveur V2 (renouvellement, résiliation, remboursement)
//   - L'app  : POST { transactions: [jws] }  achat ou restauration, avec le jeton du joueur connecté
// Rien n'est cru sur parole : tout doit être signé par Apple, pour notre app et nos deux produits.
import { createClient } from "npm:@supabase/supabase-js@2";
import { verifyApple } from "./verify.ts";

const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const BUNDLE = "com.kickergame.app";
const PLANS: Record<string, string> = { "com.kickergame.app.plus.month": "month", "com.kickergame.app.plus.year": "year" };
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...cors, "Content-Type": "application/json" } });

async function userExists(id: string): Promise<boolean> {
  const { data, error } = await admin.auth.admin.getUserById(id);
  if (data?.user) return true;
  if (error && error.status !== 404) throw error;
  return false;
}

// Renvoie "ok", "other_account", "unknown_user" ou "ignored".
// deno-lint-ignore no-explicit-any
async function save(tx: any, renewal: any, uid: string | null): Promise<string> {
  const plan = PLANS[tx?.productId];
  if (tx?.bundleId !== BUNDLE || !plan || !tx.expiresDate || !tx.originalTransactionId) return "ignored";
  const token = UUID.test(tx.appAccountToken || "") ? String(tx.appAccountToken).toLowerCase() : null;
  let owner = uid;
  if (token && token !== uid) {
    const exists = await userExists(token);
    if (uid && exists) return "other_account"; // acheté avec un autre compte Kicker encore ouvert
    if (!uid) owner = exists ? token : null;
  }
  const expires = Math.max(Number(tx.expiresDate), Number(renewal?.gracePeriodExpiresDate) || 0);
  const status = tx.revocationDate ? "revoked" : expires > Date.now() ? "active" : "expired";
  const { data, error } = await admin.rpc("kicker_apple_save", {
    p_otid: String(tx.originalTransactionId), p_uid: owner, p_product: tx.productId, p_plan: plan, p_status: status,
    p_expires: new Date(expires).toISOString(), p_auto_renew: renewal ? renewal.autoRenewStatus === 1 : null,
    p_env: String(tx.environment || ""), p_signed: new Date(Number(tx.signedDate)).toISOString(),
  });
  if (error?.code === "23503") return "unknown_user"; // compte supprimé entre-temps
  if (error) throw error;
  return data as string;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method" }, 405);
  let body: { signedPayload?: string; transactions?: string[] } = {};
  try { body = await req.json(); } catch { return json({ error: "json" }, 400); }

  // Notification d'Apple
  if (body.signedPayload) {
    let tx, renewal, type = "";
    try {
      const note = await verifyApple(body.signedPayload);
      type = `${note.notificationType}/${note.subtype || ""}`;
      if (note.notificationType === "TEST") { console.log("notification de test reçue"); return json({ ok: true }); }
      if (note.data?.signedTransactionInfo) tx = await verifyApple(note.data.signedTransactionInfo);
      if (note.data?.signedRenewalInfo) renewal = await verifyApple(note.data.signedRenewalInfo);
    } catch (e) { console.error("notification refusée", String(e)); return json({ error: "signature" }, 400); }
    try {
      console.log("apple", type, tx ? await save(tx, renewal, null) : "sans transaction");
      return json({ ok: true });
    } catch (e) { console.error(e); return json({ error: "save" }, 500); } // Apple réessaiera
  }

  // Achat ou restauration envoyés par l'app
  const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const { data: { user } } = await admin.auth.getUser(jwt);
  if (!user) return json({ error: "auth" }, 401);
  const list = Array.isArray(body.transactions) ? body.transactions.slice(0, 10) : [];
  const results: string[] = [];
  for (const jws of list) {
    let tx;
    try { tx = await verifyApple(jws); } catch (e) { console.error("transaction refusée", String(e)); results.push("invalid"); continue; }
    try { results.push(await save(tx, null, user.id)); } catch (e) { console.error(e); results.push("error"); }
  }
  return json({ results });
});
