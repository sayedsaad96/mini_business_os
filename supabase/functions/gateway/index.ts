// Mini Business OS gateway: the HTTP boundary the app talks to.
//
//   POST /activation/redeem   -> public.redeem_activation_code + signed licence
//   GET  /sync/health         -> capability probe (posting bundles)
//   POST /sync/push           -> sync.push_bundle per posting bundle
//   GET  /sync/delta          -> sync.pull_delta
//   GET  /sync/licence        -> fresh signed licence + device token
//   /admin/*                  -> operator panel operations (see bottom)
//
// The app never calls Supabase directly. This function verifies the caller
// first (device token for sync, operator identity for /admin), enforces
// tenant scope against the verified claims, and only then calls the
// service_role-only database functions. Deploy with:
//   supabase functions deploy gateway
// and point the app build at
//   MBOS_SERVER_URL=https://<project>.supabase.co/functions/v1/gateway
//
// Required secrets (supabase secrets set ...):
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, SUPABASE_ANON_KEY
//   DEVICE_TOKEN_SECRET          HMAC key for device tokens
//   LICENCE_SIGNING_KEY_PKCS8_B64 EC P-256 private key, PKCS#8 DER base64
//     Generate: openssl genpkey -algorithm EC \
//       -pkeyopt ec_paramgen_curve:prime256v1 -out licence.pem
//     Derive the public key baked into the app build (raw 65-byte
//     uncompressed point, base64url) from the same key so the device can
//     verify licences offline.
//   ADMIN_EMAILS                 comma list allowed to use /admin (optional
//                                when operators carry app_metadata.role)
//   ADMIN_REQUIRE_MFA=true       require an aal2 Supabase session for /admin
//   ADMIN_BEARER_TOKEN           local-dev shared secret fallback; leave
//                                unset in production so only Supabase Auth
//                                operator sessions (with MFA) are accepted.

type Json = Record<string, unknown>;

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PUT, PATCH, OPTIONS",
  "Access-Control-Allow-Headers": "Authorization, Content-Type, Apikey, X-Client-Info",
};

function env(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`missing secret ${name}`);
  return value;
}

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function errorResponse(status: number, message: string): Response {
  return jsonResponse({ error: message }, status);
}

// ---------------------------------------------------------------------------
// base64url + crypto helpers
// ---------------------------------------------------------------------------

function bytesToB64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function b64UrlToBytes(text: string): Uint8Array<ArrayBuffer> {
  const padded = text.replaceAll("-", "+").replaceAll("_", "/")
    + "=".repeat((4 - (text.length % 4)) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(new ArrayBuffer(binary.length));
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function hexToBytes(hex: string): Uint8Array {
  const clean = hex.trim().replace(/^0x/, "");
  if (clean.length % 2 !== 0 || /[^0-9a-fA-F]/.test(clean)) {
    throw new Error("invalid hex secret");
  }
  const bytes = new Uint8Array(clean.length / 2);
  for (let i = 0; i < bytes.length; i++) {
    bytes[i] = Number.parseInt(clean.slice(i * 2, i * 2 + 2), 16);
  }
  return bytes;
}

async function hmacKey(secret: string, usages: KeyUsage[]): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    usages,
  );
}

// ---------------------------------------------------------------------------
// Device tokens: compact HS256 tokens bound to merchant/branch/device/epoch.
// ---------------------------------------------------------------------------

interface DeviceClaims {
  merchant_id: string;
  branch_id: string;
  device_id: string;
  writer_id: string;
  writer_epoch: number;
  exp: number;
}

export async function issueDeviceToken(claims: Omit<DeviceClaims, "exp">): Promise<string> {
  const header = bytesToB64Url(new TextEncoder().encode(JSON.stringify({ alg: "HS256", typ: "DEV" })));
  const payload = bytesToB64Url(new TextEncoder().encode(JSON.stringify({
    ...claims,
    exp: Math.floor(Date.now() / 1000) + 180 * 24 * 60 * 60,
  })));
  const signingInput = `${header}.${payload}`;
  const key = await hmacKey(env("DEVICE_TOKEN_SECRET"), ["sign"]);
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(signingInput));
  return `${signingInput}.${bytesToB64Url(new Uint8Array(signature))}`;
}

export async function verifyDeviceToken(
  token: string,
  // A just-expired token may still refresh its licence; it cannot push/pull.
  allowExpiredGraceSeconds = 0,
): Promise<DeviceClaims> {
  const parts = token.split(".");
  if (parts.length !== 3) throw new Error("device token is malformed");
  const [header, payload, signature] = parts;
  const key = await hmacKey(env("DEVICE_TOKEN_SECRET"), ["verify"]);
  const valid = await crypto.subtle.verify(
    "HMAC",
    key,
    b64UrlToBytes(signature),
    new TextEncoder().encode(`${header}.${payload}`),
  );
  if (!valid) throw new Error("device token signature is invalid");
  const claims = JSON.parse(new TextDecoder().decode(b64UrlToBytes(payload))) as DeviceClaims;
  const now = Math.floor(Date.now() / 1000);
  if (claims.exp < now - allowExpiredGraceSeconds) {
    throw new Error("device token has expired");
  }
  return claims;
}

function bearerToken(req: Request): string | null {
  const header = req.headers.get("Authorization") ?? "";
  return header.toLowerCase().startsWith("bearer ") ? header.slice(7).trim() : null;
}

// ---------------------------------------------------------------------------
// Licence signing: the payload segment is the exact JSON bytes signed with
// ECDSA P-256/SHA-256; the app verifies against the public key baked into
// the build. Token format: <b64url(payloadJson)>.<b64url(raw r||s signature)>
// ---------------------------------------------------------------------------

let licenceKeyCache: CryptoKey | null = null;

async function licenceSigningKey(): Promise<CryptoKey> {
  if (licenceKeyCache) return licenceKeyCache;
  const der = b64UrlToBytes(env("LICENCE_SIGNING_KEY_PKCS8_B64"));
  licenceKeyCache = await crypto.subtle.importKey(
    "pkcs8",
    der.buffer as ArrayBuffer,
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  return licenceKeyCache;
}

export async function signLicence(payloadFromDb: Json): Promise<{ token: string; claims: Json }> {
  const claims: Json = {
    merchant_id: payloadFromDb.merchant_id,
    branch_id: payloadFromDb.branch_id,
    device_id: payloadFromDb.device_id,
    writer_id: payloadFromDb.writer_id,
    writer_epoch: Number(payloadFromDb.writer_epoch ?? 0),
    subscription_status: payloadFromDb.subscription_status,
    valid_until: payloadFromDb.valid_until,
    offline_grace_until: payloadFromDb.offline_grace_until,
    issued_at: payloadFromDb.issued_at,
  };
  const payloadJson = JSON.stringify(claims);
  const key = await licenceSigningKey();
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    new TextEncoder().encode(payloadJson),
  );
  const token = `${bytesToB64Url(new TextEncoder().encode(payloadJson))}.${bytesToB64Url(new Uint8Array(signature))}`;
  return { token, claims };
}

// ---------------------------------------------------------------------------
// PostgREST RPC via the service role (bypasses RLS; scope enforced above).
// ---------------------------------------------------------------------------

class RpcError extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

async function rpc(fn: string, args: Json, schema = "public"): Promise<unknown> {
  const url = `${env("SUPABASE_URL").replace(/\/$/, "")}/rest/v1/rpc/${fn}`;
  const response = await fetch(url, {
    method: "POST",
    headers: {
      apikey: env("SUPABASE_SERVICE_ROLE_KEY"),
      Authorization: `Bearer ${env("SUPABASE_SERVICE_ROLE_KEY")}`,
      "Content-Type": "application/json",
      // PostgREST selects the RPC schema from Content-Profile on POST.
      "Accept-Profile": schema,
      "Content-Profile": schema,
    },
    body: JSON.stringify(args),
  });
  const text = await response.text();
  if (!response.ok) {
    let message = text;
    try {
      const parsed = JSON.parse(text) as Json;
      if (typeof parsed.message === "string") message = parsed.message;
    } catch {
      // keep raw text
    }
    throw new RpcError(response.status, message);
  }
  return text ? JSON.parse(text) : null;
}

function rpcStatusFor(message: string): number {
  const knownClientErrors = [
    "invalid",
    "expired",
    "already consumed",
    "not active",
    "not found",
    "incomplete",
    "out of range",
    "required",
    "positive",
    "unsupported",
    "belongs to another",
    "retired",
    "conflicts",
  ];
  return knownClientErrors.some((fragment) => message.includes(fragment)) ? 400 : 500;
}

// ---------------------------------------------------------------------------
// Routes
// ---------------------------------------------------------------------------

async function handleRedeem(req: Request): Promise<Response> {
  const body = await req.json() as Json;
  const code = String(body.code ?? "");
  const fingerprint = String(body.device_fingerprint ?? "");
  if (!code || !fingerprint) return errorResponse(400, "activation request is incomplete");

  const result = await rpc("redeem_activation_code", {
    p_code: code,
    p_device_name: String(body.device_name ?? "device"),
    p_fingerprint: fingerprint,
    p_platform: String(body.platform ?? "unknown"),
  }) as Json;
  const registration = { ...(result.registration as Json) };

  const licencePayload = (registration.licence as Json | undefined)
    ?? await rpc("get_device_licence", { p_device_id: registration.device_id }) as Json;
  const { token: licenceToken, claims } = await signLicence(licencePayload);
  const deviceToken = await issueDeviceToken({
    merchant_id: String(claims.merchant_id),
    branch_id: String(claims.branch_id),
    device_id: String(claims.device_id),
    writer_id: String(claims.writer_id),
    writer_epoch: Number(claims.writer_epoch),
  });

  registration.licence_token = licenceToken;
  registration.device_token = deviceToken;
  registration.writer_epoch = Number(claims.writer_epoch);
  registration.subscription_status = claims.subscription_status;
  registration.offline_grace_until = claims.offline_grace_until;
  delete registration.licence;
  return jsonResponse({ registration });
}

async function requireDevice(req: Request, allowExpiredGraceSeconds = 0): Promise<DeviceClaims> {
  const token = bearerToken(req);
  if (!token) throw new RpcError(401, "device token is required");
  try {
    return await verifyDeviceToken(token, allowExpiredGraceSeconds);
  } catch (error) {
    throw new RpcError(401, error instanceof Error ? error.message : "device token is invalid");
  }
}

async function handleHealth(req: Request): Promise<Response> {
  let capabilities: string[] = [];
  try {
    await requireDevice(req, 30 * 24 * 60 * 60);
    capabilities = ["posting_bundles_v2", "sync_scope_v1"];
  } catch {
    capabilities = [];
  }
  return jsonResponse({ ok: true, capabilities, server_time: new Date().toISOString() });
}

async function handlePush(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  const body = await req.json() as Json;
  const events = (body.events as Json[] | undefined) ?? [];
  const results: Json[] = [];

  for (const event of events) {
    const id = String(event.id ?? "");
    const payload = (event.payload as Json | undefined) ?? {};
    if (event.entity_type !== "posting_bundle") {
      results.push({ id, ok: false, error: "legacy sync events are not accepted; posting bundles required" });
      continue;
    }
    if (payload.event_id !== id) {
      results.push({
        id,
        ok: false,
        error_code: "event_id_mismatch",
        error: "event id does not match payload.event_id",
      });
      continue;
    }
    if (
      payload.merchant_id !== claims.merchant_id
      || payload.branch_id !== claims.branch_id
      || payload.device_id !== claims.device_id
      || Number(payload.writer_epoch) !== claims.writer_epoch
    ) {
      results.push({
        id,
        ok: false,
        error_code: "scope_mismatch",
        error: "device token scope does not match the bundle",
        retryable: false,
      });
      continue;
    }
    try {
      const accepted = await rpc("push_bundle", { p_bundle: payload }, "sync") as Json;
      results.push({
        id,
        ok: accepted.ok === true,
        payload_hash: accepted.payload_hash ?? payload.payload_hash,
        duplicate: accepted.duplicate === true,
        ...(accepted.ok === true ? {} : {
          error_code: accepted.error_code,
          error: accepted.error ?? "لم يؤكد الخادم استلام هذه العملية.",
          retryable: accepted.retryable === true,
        }),
      });
    } catch (error) {
      results.push({ id, ok: false, error: error instanceof Error ? error.message : "push failed" });
    }
  }
  return jsonResponse({ results });
}

async function handleDelta(req: Request, url: URL): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  const merchantId = url.searchParams.get("merchant_id") ?? "";
  const branchId = url.searchParams.get("branch_id") ?? "";
  if (merchantId !== claims.merchant_id || branchId !== claims.branch_id) {
    return errorResponse(403, "device token scope does not match the requested branch");
  }
  const scope = url.searchParams.get("scope") ?? "posting";
  if (scope !== "control" && scope !== "posting") {
    return errorResponse(400, "unsupported sync scope");
  }
  const delta = await rpc("pull_delta", {
    p_merchant: merchantId,
    p_branch: branchId,
    p_after: url.searchParams.get("after"),
    p_scope: scope,
  }, "sync");
  return jsonResponse(delta);
}

async function handleLicence(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  const payload = await rpc("get_device_licence", { p_device_id: claims.device_id }) as Json;
  const { token: licenceToken, claims: fresh } = await signLicence(payload);
  const deviceToken = await issueDeviceToken({
    merchant_id: String(fresh.merchant_id),
    branch_id: String(fresh.branch_id),
    device_id: String(fresh.device_id),
    writer_id: String(fresh.writer_id),
    writer_epoch: Number(fresh.writer_epoch),
  });
  return jsonResponse({
    licence_token: licenceToken,
    device_token: deviceToken,
    server_time: new Date().toISOString(),
  });
}

// ---------------------------------------------------------------------------
// Operator admin. Production auth is a Supabase Auth session whose user is
// an operator (app_metadata.role = 'operator' or listed in ADMIN_EMAILS);
// ADMIN_REQUIRE_MFA=true additionally requires an aal2 session. The shared
// ADMIN_BEARER_TOKEN is a local-development fallback only.
// ---------------------------------------------------------------------------

async function requireOperator(req: Request): Promise<string> {
  const token = bearerToken(req);
  if (!token) throw new RpcError(401, "operator token is required");

  const shared = Deno.env.get("ADMIN_BEARER_TOKEN");
  if (shared && token === shared) return "operator@shared-token";

  const supabaseUrl = env("SUPABASE_URL").replace(/\/$/, "");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? env("SUPABASE_SERVICE_ROLE_KEY");
  const response = await fetch(`${supabaseUrl}/auth/v1/user`, {
    headers: { apikey: anonKey, Authorization: `Bearer ${token}` },
  });
  if (!response.ok) throw new RpcError(401, "operator session is invalid");
  const user = await response.json() as Json;
  const metadata = (user.app_metadata as Json | undefined) ?? {};
  const allowlist = (Deno.env.get("ADMIN_EMAILS") ?? "")
    .split(",").map((part) => part.trim().toLowerCase()).filter(Boolean);
  const email = String(user.email ?? "").toLowerCase();
  if (metadata.role !== "operator" && !allowlist.includes(email)) {
    throw new RpcError(403, "user is not an operator");
  }
  if (Deno.env.get("ADMIN_REQUIRE_MFA") === "true") {
    // The token was just verified by the Auth server; reading its claims
    // here only selects the assurance level, it does not authenticate.
    const payloadSegment = token.split(".")[1];
    let aal: unknown;
    try {
      aal = (JSON.parse(new TextDecoder().decode(b64UrlToBytes(payloadSegment))) as Json).aal;
    } catch {
      aal = undefined;
    }
    if (aal !== "aal2") throw new RpcError(403, "step-up MFA (aal2) is required");
  }
  return email || String(user.id ?? "operator");
}

async function handleAdmin(req: Request, segments: string[]): Promise<Response> {
  const actor = await requireOperator(req);
  const body = req.method === "GET" ? {} : await req.json().catch(() => ({})) as Json;

  if (segments[1] === "merchants" && req.method === "GET" && segments.length === 2) {
    const search = new URL(req.url).searchParams.get("search") ?? "";
    return jsonResponse({ ok: true, data: await rpc("admin_list_merchants", { p_search: search }) });
  }
  if (segments[1] === "merchants" && req.method === "POST" && segments.length === 2) {
    return jsonResponse({
      ok: true,
      data: await rpc("admin_create_merchant", {
        p_actor: actor,
        p_business_name: body.business_name,
        p_contact_name: body.contact_name ?? null,
        p_phone: body.phone ?? null,
        p_business_preset: body.business_preset ?? "general_trade",
        p_currency: body.currency ?? "EGP",
        p_branch_name: body.branch_name ?? "الفرع الرئيسي",
        p_business_time_zone: body.business_time_zone ?? "Africa/Cairo",
        p_trial_days: body.trial_days ?? 14,
        p_grace_days: body.grace_days ?? 7,
      }),
    });
  }
  if (segments[1] === "audit-logs" && req.method === "GET") {
    const limit = Number(new URL(req.url).searchParams.get("limit") ?? 100);
    return jsonResponse({ ok: true, data: await rpc("admin_list_audit_logs", { p_limit: limit }) });
  }
  if (segments[1] === "merchants" && segments.length >= 3) {
    const merchantId = segments[2];
    if (req.method === "GET" && segments.length === 3) {
      return jsonResponse({ ok: true, data: await rpc("admin_get_merchant", { p_merchant: merchantId }) });
    }
    if ((req.method === "PUT" || req.method === "PATCH") && segments.length === 3) {
      return jsonResponse({
        ok: true,
        data: await rpc("admin_update_merchant", {
          p_actor: actor,
          p_merchant: merchantId,
          p_business_name: body.business_name ?? null,
          p_contact_name: body.contact_name ?? null,
          p_phone: body.phone ?? null,
          p_status: body.status ?? null,
        }),
      });
    }
    if (req.method === "POST" && segments[3] === "branches") {
      return jsonResponse({
        ok: true,
        data: await rpc("admin_create_branch", {
          p_actor: actor,
          p_merchant: merchantId,
          p_name: body.name,
          p_business_time_zone: body.business_time_zone ?? "Africa/Cairo",
        }),
      });
    }
    if (req.method === "POST" && segments[3] === "activation-codes") {
      return jsonResponse({
        ok: true,
        data: await rpc("admin_issue_activation_code", {
          p_actor: actor,
          p_merchant: merchantId,
          p_branch: body.branch_id,
          p_expires_hours: body.expires_hours ?? 48,
        }),
      });
    }
    if (req.method === "POST" && segments[3] === "payments") {
      return jsonResponse({
        ok: true,
        data: await rpc("admin_record_payment", {
          p_actor: actor,
          p_merchant: merchantId,
          p_amount_minor: body.amount_minor,
          p_method: body.method,
          p_period_days: body.period_days,
          p_currency: body.currency ?? "EGP",
          p_notes: body.notes ?? null,
        }),
      });
    }
    if (req.method === "POST" && segments[3] === "subscription-status") {
      return jsonResponse({
        ok: true,
        data: await rpc("admin_set_subscription_status", {
          p_actor: actor,
          p_merchant: merchantId,
          p_status: body.status,
        }),
      });
    }
  }
  return errorResponse(404, "admin route not found");
}

export async function handleRequest(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }
  try {
    const url = new URL(req.url);
    const gatewayIndex = url.pathname.indexOf("/gateway");
    const path = gatewayIndex >= 0 ? url.pathname.slice(gatewayIndex + "/gateway".length) : url.pathname;
    const segments = path.split("/").filter(Boolean);

    if (segments[0] === "admin") return await handleAdmin(req, segments);
    if (req.method === "POST" && path === "/activation/redeem") return await handleRedeem(req);
    if (req.method === "GET" && path === "/sync/health") return await handleHealth(req);
    if (req.method === "POST" && path === "/sync/push") return await handlePush(req);
    if (req.method === "GET" && path === "/sync/delta") return await handleDelta(req, url);
    if (req.method === "GET" && path === "/sync/licence") return await handleLicence(req);
    return errorResponse(404, "route not found");
  } catch (error) {
    if (error instanceof RpcError) return errorResponse(error.status, error.message);
    const message = error instanceof Error ? error.message : "internal error";
    return errorResponse(
      message.includes("already consumed") || message.includes("expired")
        ? 400
        : rpcStatusFor(message),
      message,
    );
  }
}

if (import.meta.main) Deno.serve(handleRequest);
