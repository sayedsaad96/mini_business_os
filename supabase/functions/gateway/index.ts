// Mini Business OS gateway: the HTTP boundary the app talks to.
//
//   POST /activation/redeem   -> public.redeem_activation_code_v2 + signed licence
//   GET  /sync/health         -> capability probe (posting bundles)
//   POST /sync/push           -> sync.push_bundle per posting bundle (writers only)
//   GET  /sync/delta          -> sync.pull_delta
//   GET  /sync/licence        -> fresh signed licence + device token (role aware)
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
//   LICENCE_SIGNING_KEYRING      JSON object mapping keyId -> EC P-256 private
//     key (PKCS#8 DER, standard base64). Kept for rotation: every listed key
//     may verify nothing here; the active key signs and its id is embedded in
//     the licence payload as key_id so builds holding the matching public
//     point verify offline. Example:
//     {"k1":"MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQg...","k2":"..."}
//   LICENCE_SIGNING_KEY_ID       keyId in LICENCE_SIGNING_KEYRING to sign with
//                                (defaults to the first entry).
//     Legacy single-key fallback:
//   LICENCE_SIGNING_KEY_PKCS8_B64 EC P-256 private key, PKCS#8 DER base64
//     (used when LICENCE_SIGNING_KEYRING is unset; key id defaults to k1).
//     Generate: openssl genpkey -algorithm EC \
//       -pkeyopt ec_paramgen_curve:prime256v1 -out licence.pem
//     Derive the public key baked into the app build (raw 65-byte
//     uncompressed point, base64url) from the same key so the device can
//     verify licences offline. Builds carry the public keyring through
//     MBOS_LICENCE_PUBLIC_KEYRING / MBOS_LICENCE_PUBLIC_KEY_ID (or the legacy
//     single MBOS_LICENCE_PUBLIC_KEY).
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

type DeviceRole = "owner" | "writer";

interface DeviceClaims {
  merchant_id: string;
  branch_id: string;
  device_id: string;
  // Legacy tokens signed before role separation carry no role and are writers.
  role: DeviceRole;
  writer_id: string | null;
  writer_epoch: number;
  exp: number;
}

interface DeviceTokenInput {
  merchant_id: string;
  branch_id: string;
  device_id: string;
  role?: DeviceRole;
  writer_id: string | null;
  writer_epoch: number;
}

function normalizeRole(value: unknown): DeviceRole {
  return value === "owner" ? "owner" : "writer";
}

export async function issueDeviceToken(claims: DeviceTokenInput): Promise<string> {
  const role = normalizeRole(claims.role);
  if (
    role === "writer" &&
    (typeof claims.writer_id !== "string" ||
      claims.writer_id.trim() === "" ||
      !(Number(claims.writer_epoch) > 0))
  ) {
    throw new Error("writer device token requires writer_id and writer_epoch");
  }
  const header = bytesToB64Url(new TextEncoder().encode(JSON.stringify({ alg: "HS256", typ: "DEV" })));
  const payload = bytesToB64Url(new TextEncoder().encode(JSON.stringify({
    merchant_id: claims.merchant_id,
    branch_id: claims.branch_id,
    device_id: claims.device_id,
    role,
    writer_id: role === "owner" ? null : claims.writer_id,
    writer_epoch: role === "owner" ? 0 : Number(claims.writer_epoch),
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
  const role = normalizeRole(claims.role);
  claims.role = role;
  if (role === "owner") {
    claims.writer_id = null;
    claims.writer_epoch = 0;
  } else if (
    typeof claims.writer_id !== "string" ||
    claims.writer_id.trim() === "" ||
    !(Number(claims.writer_epoch) > 0)
  ) {
    throw new Error("device token writer binding is invalid");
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

interface LicenceSigningMaterial {
  signature: string;
  activeKeyId: string;
  keys: Array<{ id: string; derB64: string }>;
}

let licenceKeyCache:
  | { signature: string; activeKeyId: string; keys: Map<string, CryptoKey> }
  | null = null;

function decodeKeyDer(value: string): Uint8Array<ArrayBuffer> {
  return b64UrlToBytes(value.trim());
}

function licenceSigningMaterial(): LicenceSigningMaterial {
  const rawRing = (Deno.env.get("LICENCE_SIGNING_KEYRING") ?? "").trim();
  if (rawRing !== "") {
    let parsed: unknown;
    try {
      parsed = JSON.parse(rawRing);
    } catch {
      throw new Error("LICENCE_SIGNING_KEYRING is not valid JSON");
    }
    if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
      throw new Error("LICENCE_SIGNING_KEYRING must be a JSON object");
    }
    const entries = Object.entries(parsed as Record<string, unknown>);
    if (entries.length === 0) {
      throw new Error("LICENCE_SIGNING_KEYRING is empty");
    }
    const keys = entries.map(([id, value]) => {
      if (id.trim() === "" || typeof value !== "string" || value.trim() === "") {
        throw new Error(`licence signing key ${id || "(empty)"} is invalid`);
      }
      return { id, derB64: value.trim() };
    });
    const configured = (Deno.env.get("LICENCE_SIGNING_KEY_ID") ?? "").trim();
    const activeKeyId = configured || keys[0].id;
    if (!keys.some((entry) => entry.id === activeKeyId)) {
      throw new Error("LICENCE_SIGNING_KEY_ID is not present in the keyring");
    }
    return { signature: JSON.stringify({ activeKeyId, keys }), activeKeyId, keys };
  }
  const single = env("LICENCE_SIGNING_KEY_PKCS8_B64").trim();
  const activeKeyId = (Deno.env.get("LICENCE_SIGNING_KEY_ID") ?? "").trim() || "k1";
  const keys = [{ id: activeKeyId, derB64: single }];
  return { signature: JSON.stringify({ activeKeyId, keys }), activeKeyId, keys };
}

async function licenceSigningKeys(): Promise<
  { activeKeyId: string; keys: Map<string, CryptoKey> }
> {
  const material = licenceSigningMaterial();
  if (licenceKeyCache && licenceKeyCache.signature === material.signature) {
    return { activeKeyId: licenceKeyCache.activeKeyId, keys: licenceKeyCache.keys };
  }
  const keys = new Map<string, CryptoKey>();
  for (const entry of material.keys) {
    const der = decodeKeyDer(entry.derB64);
    keys.set(
      entry.id,
      await crypto.subtle.importKey(
        "pkcs8",
        der.buffer as ArrayBuffer,
        { name: "ECDSA", namedCurve: "P-256" },
        false,
        ["sign"],
      ),
    );
  }
  licenceKeyCache = { signature: material.signature, activeKeyId: material.activeKeyId, keys };
  return { activeKeyId: material.activeKeyId, keys };
}

export async function signLicence(payloadFromDb: Json): Promise<{ token: string; claims: Json }> {
  const role = normalizeRole(payloadFromDb.role ?? payloadFromDb.device_role);
  const rawWriterId = payloadFromDb.writer_id;
  const writerId = role === "owner" ? null : (rawWriterId as string | null);
  const writerEpoch = role === "owner" ? 0 : Number(payloadFromDb.writer_epoch ?? 0);
  if (
    role === "writer" &&
    (typeof writerId !== "string" || writerId.trim() === "" || !(writerEpoch > 0))
  ) {
    throw new Error("writer licence requires writer_id and a positive writer_epoch");
  }
  const { keys, activeKeyId } = await licenceSigningKeys();
  const key = keys.get(activeKeyId);
  if (!key) throw new Error("active licence signing key is unavailable");
  const claims: Json = {
    merchant_id: payloadFromDb.merchant_id,
    branch_id: payloadFromDb.branch_id,
    device_id: payloadFromDb.device_id,
    role,
    writer_id: writerId,
    writer_epoch: writerEpoch,
    subscription_status: payloadFromDb.subscription_status,
    valid_until: payloadFromDb.valid_until,
    offline_grace_until: payloadFromDb.offline_grace_until,
    issued_at: payloadFromDb.issued_at,
    key_id: activeKeyId,
  };
  const payloadJson = JSON.stringify(claims);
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

function redeemErrorStatus(errorCode: string): number {
  switch (errorCode) {
    case "attempt_limit":
      return 429;
    case "expired":
    case "cancelled":
    case "already_consumed":
      return 410;
    case "role_conflict":
    case "device_conflict":
    case "branch_writer_exists":
    case "replacement_conflict":
    case "device_scope_conflict":
    case "idempotency_conflict":
      return 409;
    case "invalid_request":
    case "invalid_code":
    case "wrong_kind":
    case "merchant_inactive":
    case "branch_inactive":
    case "subscription_inactive":
      return 400;
    default:
      return 400;
  }
}

const activationKinds = new Set(["operational", "owner_pairing", "replacement"]);

async function handleRedeem(req: Request): Promise<Response> {
  const body = await req.json() as Json;
  const code = String(body.code ?? "").trim();
  const fingerprint = String(body.device_fingerprint ?? "").trim();
  const kind = String(body.kind ?? "").trim();
  const idempotencyKey = String(body.idempotency_key ?? "").trim();
  if (!code || !fingerprint || !kind || !idempotencyKey) {
    return jsonResponse({
      error: "activation request is incomplete",
      error_code: "invalid_request",
      retryable: false,
    }, 400);
  }
  if (!activationKinds.has(kind)) {
    return jsonResponse({
      error: "activation kind is not supported",
      error_code: "invalid_request",
      retryable: false,
    }, 400);
  }

  const result = await rpc("redeem_activation_code_v2", {
    p_code: code,
    p_device_name: String(body.device_name ?? "device"),
    p_fingerprint: fingerprint,
    p_platform: String(body.platform ?? "unknown"),
    p_idempotency_key: idempotencyKey,
    p_expected_kind: kind,
  }) as Json;
  if (result.ok !== true) {
    const errorCode = String(result.error_code ?? "invalid_code");
    return jsonResponse({
      error: String(result.error ?? "activation failed"),
      error_code: errorCode,
      retryable: result.retryable === true,
    }, redeemErrorStatus(errorCode));
  }
  const registration = { ...(result.registration as Json) };

  const licencePayload = (registration.licence as Json | undefined)
    ?? await rpc("get_device_licence", { p_device_id: registration.device_id }) as Json;
  const { token: licenceToken, claims } = await signLicence(licencePayload);
  const role = normalizeRole(claims.role);
  const deviceToken = await issueDeviceToken({
    merchant_id: String(claims.merchant_id),
    branch_id: String(claims.branch_id),
    device_id: String(claims.device_id),
    role,
    writer_id: role === "owner" ? null : String(claims.writer_id),
    writer_epoch: Number(claims.writer_epoch),
  });

  registration.role = role;
  registration.writer_id = claims.writer_id;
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
    capabilities = [
      "posting_bundles_v2",
      "sync_scope_v1",
      "device_status_v1",
      "control_revocations_v1",
      "recovery_intake_v1",
    ];
  } catch {
    capabilities = [];
  }
  return jsonResponse({ ok: true, capabilities, server_time: new Date().toISOString() });
}

async function handleDeviceStatus(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  const status = await rpc("get_device_sync_status", {
    p_device_id: claims.device_id,
  }) as Json;
  if (
    String(status.merchant_id ?? "") !== claims.merchant_id ||
    String(status.branch_id ?? "") !== claims.branch_id ||
    String(status.device_id ?? "") !== claims.device_id ||
    normalizeRole(status.device_role ?? status.role) !== claims.role
  ) {
    return errorResponse(403, "device token no longer matches the registered device");
  }
  return jsonResponse(status);
}

async function handleRecovery(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  if (claims.role === "owner") {
    return errorResponse(403, "owner device tokens cannot push recovery bundles");
  }
  const body = await req.json() as Json;
  const events = (body.events as Json[] | undefined) ?? [];
  const results: Json[] = [];
  for (const event of events) {
    const id = String(event.id ?? "");
    const payload = (event.payload as Json | undefined) ?? {};
    if (event.entity_type !== "posting_bundle") {
      results.push({
        id,
        ok: false,
        error_code: "unsupported_schema_version",
        error: "only posting bundles can use recovery intake",
        retryable: false,
      });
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
      || !(Number(payload.writer_epoch) > 0)
    ) {
      results.push({
        id,
        ok: false,
        error_code: "scope_mismatch",
        error: "device token scope does not match the recovery bundle",
        retryable: false,
      });
      continue;
    }
    try {
      const accepted = await rpc("push_recovery_bundle", { p_bundle: payload }, "sync") as Json;
      results.push({
        id,
        ok: accepted.ok === true,
        payload_hash: accepted.payload_hash ?? payload.payload_hash,
        duplicate: accepted.duplicate === true,
        quarantine: accepted.quarantine === true,
        ...(accepted.ok === true ? {} : {
          error_code: accepted.error_code,
          error: accepted.error ?? "لم يؤكد الخادم استلام حزمة الاسترداد.",
          retryable: accepted.retryable === true,
        }),
      });
    } catch (error) {
      results.push({ id, ok: false, error: error instanceof Error ? error.message : "recovery failed" });
    }
  }
  return jsonResponse({ results });
}

async function handlePush(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  if (claims.role === "owner") {
    return errorResponse(403, "owner device tokens cannot push operational bundles");
  }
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
  const payloadRole = normalizeRole(payload.device_role ?? payload.role);
  if (
    String(payload.merchant_id ?? "") !== claims.merchant_id ||
    String(payload.branch_id ?? "") !== claims.branch_id ||
    String(payload.device_id ?? "") !== claims.device_id ||
    payloadRole !== claims.role
  ) {
    return errorResponse(403, "device token no longer matches the registered device");
  }
  if (payloadRole === "writer") {
    const payloadWriterId = typeof payload.writer_id === "string" ? payload.writer_id : "";
    const payloadEpoch = Number(payload.writer_epoch ?? 0);
    if (
      payloadWriterId === "" ||
      payloadWriterId !== claims.writer_id ||
      payloadEpoch <= 0
    ) {
      return errorResponse(410, "device writer epoch is no longer active");
    }
  }
  const { token: licenceToken, claims: fresh } = await signLicence(payload);
  const role = normalizeRole(fresh.role);
  const deviceToken = await issueDeviceToken({
    merchant_id: String(fresh.merchant_id),
    branch_id: String(fresh.branch_id),
    device_id: String(fresh.device_id),
    role,
    writer_id: role === "owner" ? null : String(fresh.writer_id),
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
    if (
      req.method === "POST" &&
      segments[3] === "activation-codes" &&
      segments.length === 4
    ) {
      return jsonResponse({
        ok: true,
        data: await rpc("admin_issue_activation_code", {
          p_actor: actor,
          p_merchant: merchantId,
          p_branch: body.branch_id,
          p_expires_hours: body.expires_hours ?? 48,
          p_kind: body.kind ?? "operational",
          p_max_attempts: body.max_attempts ?? 5,
          p_target_device: body.target_device_id ?? null,
        }),
      });
    }
    if (
      req.method === "POST" &&
      segments[3] === "activation-codes" &&
      segments.length === 6 &&
      segments[5] === "cancel"
    ) {
      const detail = await rpc("admin_get_merchant", {
        p_merchant: merchantId,
      }) as Json;
      const codes = (detail.activation_codes as Json[] | undefined) ?? [];
      if (!codes.some((entry) => String(entry.id ?? "") === segments[4])) {
        return errorResponse(404, "activation code not found for this merchant");
      }
      return jsonResponse({
        ok: true,
        data: await rpc("admin_cancel_activation_code", {
          p_actor: actor,
          p_code_id: segments[4],
          p_reason: body.reason ?? null,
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
    if (req.method === "GET" && path === "/sync/device-status") return await handleDeviceStatus(req);
    if (req.method === "POST" && path === "/sync/recovery") return await handleRecovery(req);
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
