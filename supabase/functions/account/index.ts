// Suppression du compte par le joueur lui-même, depuis l'app (JWT requis).
//   POST { action: "delete", confirm: "SUPPRIMER" }
// Ordre : arrêt de l'abonnement Stripe, effacement des données, photo, puis compte de connexion.
// Si une étape échoue, rien de la suite n'est fait et le joueur peut recommencer.
import Stripe from "npm:stripe@17";
import { createClient } from "npm:@supabase/supabase-js@2";

const stripe = new Stripe(Deno.env.get("STRIPE_SECRET_KEY")!, { httpClient: Stripe.createFetchHttpClient() });
const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method" }, 405);
  const jwt = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const { data: { user } } = await admin.auth.getUser(jwt);
  if (!user) return json({ error: "auth" }, 401);
  let body: { action?: string; confirm?: string } = {};
  try { body = await req.json(); } catch { /* corps vide */ }
  if (body.action !== "delete" || body.confirm !== "SUPPRIMER") return json({ error: "confirm" }, 400);

  try {
    // 1. Plus aucun prélèvement après la suppression.
    const { data: sub, error: subErr } = await admin.from("subscriptions").select("stripe_customer_id").eq("user_id", user.id).maybeSingle();
    if (subErr) throw subErr;
    if (sub?.stripe_customer_id) {
      const list = await stripe.subscriptions.list({ customer: sub.stripe_customer_id, status: "all", limit: 100 });
      for (const s of list.data) {
        if (!["canceled", "incomplete_expired"].includes(s.status)) await stripe.subscriptions.cancel(s.id);
      }
    }
    // 2. Groupes, soirées, fiche joueur, notifications, moyens de remboursement.
    const { data: done, error } = await admin.rpc("kicker_delete_account", { p_uid: user.id });
    if (error) throw error;
    // 3. Photos de profil.
    const { data: files } = await admin.storage.from("avatars").list(user.id, { limit: 100 });
    if (files?.length) await admin.storage.from("avatars").remove(files.map((f) => `${user.id}/${f.name}`));
    // 4. Compte de connexion (e-mail, mot de passe, Face ID).
    const { error: delErr } = await admin.auth.admin.deleteUser(user.id);
    if (delErr) throw delErr;
    return json({ ok: true, ...(done || {}) });
  } catch (e) {
    console.error("suppression", e);
    return json({ error: "failed" }, 500);
  }
});

