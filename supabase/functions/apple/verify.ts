// Vérifie une donnée signée par l'App Store (JWS) : chaîne de certificats jusqu'à la racine Apple, puis signature.
import "npm:reflect-metadata@0.2.2";
import { X509Certificate } from "npm:@peculiar/x509@1.12.3";

// Empreinte SHA-256 du certificat racine « Apple Root CA - G3 ».
export const APPLE_ROOT = "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";
const LEAF_OID = "1.2.840.113635.100.6.11.1"; // signature des reçus App Store
const INTER_OID = "1.2.840.113635.100.6.2.1"; // autorité intermédiaire Apple

const b64 = (s: string) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));
const hex = (b: ArrayBuffer) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");

// deno-lint-ignore no-explicit-any
export async function verifyApple(jws: string, root = APPLE_ROOT): Promise<any> {
  const parts = String(jws || "").split(".");
  if (parts.length !== 3) throw new Error("format");
  const text = new TextDecoder();
  const header = JSON.parse(text.decode(b64(parts[0])));
  const payload = JSON.parse(text.decode(b64(parts[1])));
  if (header.alg !== "ES256" || !Array.isArray(header.x5c) || header.x5c.length !== 3) throw new Error("en-tête");

  const [leaf, inter, top] = header.x5c.map((c: string) => new X509Certificate(b64(c)));
  if (hex(await crypto.subtle.digest("SHA-256", top.rawData)) !== root) throw new Error("racine");
  if (!leaf.getExtension(LEAF_OID) || !inter.getExtension(INTER_OID)) throw new Error("usage");
  const date = new Date(Number(payload.signedDate) || Date.now());
  if (date.getTime() > Date.now() + 5 * 60_000) throw new Error("date");
  if (!(await leaf.verify({ publicKey: inter.publicKey, date })) || !(await inter.verify({ publicKey: top.publicKey, date }))) throw new Error("chaîne");

  const key = await leaf.publicKey.export({ name: "ECDSA", namedCurve: "P-256" }, ["verify"]);
  const ok = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, b64(parts[2]), new TextEncoder().encode(parts[0] + "." + parts[1]));
  if (!ok) throw new Error("signature");
  return payload;
}
