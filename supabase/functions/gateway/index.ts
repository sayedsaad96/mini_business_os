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
//   Production /admin requires an active admin.operators row linked to
//   the Supabase Auth user and an aal2 session.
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
    raw_subscription_status: payloadFromDb.raw_subscription_status,
    value_features: Array.isArray(payloadFromDb.value_features) ? payloadFromDb.value_features : [],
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
      "restore_reconcile_v1",
      "owner_decisions_v1",
      "owner_pulse_v1",
      "owner_branch_totals_v1",
      "admin_control_v2",
      "operator_messages_v1",
      "error_reporting_v1",
      "feature_flags_v1",
      "telemetry_v1",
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

async function handleWatermark(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  const watermark = await rpc("get_branch_watermark", {
    p_merchant: claims.merchant_id,
    p_branch: claims.branch_id,
    p_device: claims.device_id,
  }, "sync") as Json;
  if (
    String(watermark.merchant_id ?? "") !== claims.merchant_id ||
    String(watermark.branch_id ?? "") !== claims.branch_id ||
    String(watermark.device_id ?? "") !== claims.device_id
  ) {
    return errorResponse(403, "device token no longer matches the requested watermark scope");
  }
  return jsonResponse(watermark);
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

async function handleCreateDecision(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 0);
  if (claims.role === "owner") {
    return errorResponse(403, "owner device tokens cannot create operational decision requests");
  }
  const body = await req.json().catch(() => ({})) as Json;
  const requestedBy = String(body.requested_by ?? "").trim();
  const actionType = String(body.action_type ?? "").trim();
  if (!requestedBy || !actionType) {
    return errorResponse(400, "requested_by and action_type are required");
  }
  const data = await rpc("create_decision_request", {
    p_merchant: claims.merchant_id,
    p_branch: claims.branch_id,
    p_device: claims.device_id,
    p_requested_by: requestedBy,
    p_action_type: actionType,
    p_target_entity_id: body.target_entity_id ?? null,
    p_target_description: body.target_description ?? null,
    p_requested_value: Number(body.requested_value ?? 0),
    p_policy_limit: Number(body.policy_limit ?? 0),
    p_transaction_id: body.transaction_id ?? null,
    p_revision_number: Number(body.revision_number ?? 1),
    p_payload_hash: body.payload_hash ?? null,
    p_policy_version: body.policy_version ?? null,
    p_expires_at: body.expires_at ?? null,
  }, "owner");
  return jsonResponse({ ok: true, data }, 201);
}

async function handleConsumeDecision(req: Request, requestId: string): Promise<Response> {
  const claims = await requireDevice(req, 0);
  if (claims.role === "owner") {
    return errorResponse(403, "owner device tokens cannot consume operational decisions");
  }
  const body = await req.json().catch(() => ({})) as Json;
  const transactionId = String(body.transaction_id ?? "").trim();
  const payloadHash = String(body.payload_hash ?? "").trim();
  const policyVersion = String(body.policy_version ?? "").trim();
  if (!requestId || !transactionId || !payloadHash || !policyVersion) {
    return errorResponse(400, "decision id, transaction_id, payload_hash, and policy_version are required");
  }
  const data = await rpc("consume_decision", {
    p_merchant: claims.merchant_id,
    p_branch: claims.branch_id,
    p_device: claims.device_id,
    p_request_id: requestId,
    p_transaction_id: transactionId,
    p_payload_hash: payloadHash,
    p_policy_version: policyVersion,
  }, "owner");
  return jsonResponse({ ok: true, data });
}

async function requireOwnerDevice(req: Request): Promise<DeviceClaims> {
  const claims = await requireDevice(req, 0);
  if (claims.role !== "owner") {
    throw new RpcError(403, "owner device token is required");
  }
  return claims;
}

async function handleOwnerDecisions(req: Request, url: URL): Promise<Response> {
  const claims = await requireOwnerDevice(req);
  const branchId = url.searchParams.get("branch_id");
  const status = url.searchParams.get("status");
  const limitParam = url.searchParams.get("limit");
  const limit = limitParam ? Number(limitParam) : 50;
  const data = await rpc("list_decisions", {
    p_merchant: claims.merchant_id,
    p_owner_device: claims.device_id,
    p_branch: branchId || null,
    p_status: status || null,
    p_limit: Number.isFinite(limit) ? limit : 50,
  }, "owner");
  return jsonResponse({ ok: true, data });
}

async function handleOwnerResolveDecision(req: Request, requestId: string): Promise<Response> {
  const claims = await requireOwnerDevice(req);
  const body = await req.json().catch(() => ({})) as Json;
  const decision = String(body.decision ?? "").trim();
  const reviewerId = String(body.reviewer_id ?? "").trim();
  const note = body.note == null ? null : String(body.note);
  const emergencyOverride = body.emergency_override === true;
  if (!requestId || !["approved", "rejected", "cancelled"].includes(decision) || !reviewerId) {
    return errorResponse(400, "request id, reviewer_id, and valid decision are required");
  }
  if (decision === "rejected" && (!note || note.trim() === "")) {
    return errorResponse(400, "a rejection requires a reason");
  }
  if (emergencyOverride && (!note || note.trim() === "")) {
    return errorResponse(400, "an emergency override requires a reason");
  }
  const data = await rpc("resolve_decision_v2", {
    p_merchant: claims.merchant_id,
    p_request_id: requestId,
    p_decision: decision,
    p_reviewer_id: reviewerId,
    p_reviewer_device_id: claims.device_id,
    p_note: note,
    p_emergency_override: emergencyOverride,
  }, "owner");
  return jsonResponse({ ok: true, data });
}

async function handleBranchTotals(req: Request): Promise<Response> {
  const claims = await requireDevice(req);
  if (claims.role !== "writer") return errorResponse(403, "writer required");
  const input = await req.json() as Json;
  if (!Number.isSafeInteger(input.sequence) || Number(input.sequence) < 0 ||
      input.writer_epoch !== claims.writer_epoch || input.branch_id !== claims.branch_id ||
      input.device_id !== claims.device_id || input.merchant_id !== claims.merchant_id ||
      !/^\d{4}-\d{2}-\d{2}$/.test(String(input.business_date)) ||
      !input.totals || typeof input.totals !== "object") {
    return errorResponse(400, "invalid branch snapshot");
  }
  const ok = await rpc("publish_branch_totals", {
    p_merchant: claims.merchant_id, p_branch: claims.branch_id, p_device: claims.device_id,
    p_epoch: claims.writer_epoch, p_sequence: input.sequence,
    p_date: input.business_date, p_totals: input.totals,
  }, "owner");
  return jsonResponse({ok});
}

async function handleOwnerPulse(req: Request, url: URL): Promise<Response> {
  const claims = await requireOwnerDevice(req);
  const branchId = url.searchParams.get("branch_id");
  const data = await rpc("get_pulse_with_totals", {
    p_merchant: claims.merchant_id,
    p_owner_device: claims.device_id,
    p_branch: branchId || null,
  }, "owner");
  return jsonResponse({ ok: true, data });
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
// Operator admin Control Plane v2 (C1-C3).
// Production authentication requires an individual Supabase Auth JWT backed
// by an active row in admin.operators and MFA step-up (aal2). Shared dev
// tokens are strictly refused in production.
// ---------------------------------------------------------------------------

type OperatorRole =
  | "super_admin"
  | "billing_admin"
  | "support_admin"
  | "operations_admin"
  | "read_only_admin";

interface OperatorContext {
  userId: string;
  email: string;
  role: OperatorRole;
  aal: string;
  requestId: string;
}

const ROLE_PERMISSIONS: Record<OperatorRole, string[]> = {
  super_admin: [
    "kpis:read",
    "merchants:read",
    "merchants:write",
    "billing:read",
    "billing:write",
    "devices:read",
    "devices:write",
    "messages:read",
    "messages:write",
    "errors:read",
    "errors:write",
    "tickets:read",
    "tickets:write",
    "grants:read",
    "grants:write",
    "flags:read",
    "flags:write",
    "audit:read",
    "audit:view_details",
  ],
  billing_admin: [
    "kpis:read",
    "merchants:read",
    "billing:read",
    "billing:write",
    "audit:read",
  ],
  support_admin: [
    "kpis:read",
    "merchants:read",
    "devices:read",
    "messages:read",
    "messages:write",
    "errors:read",
    "errors:write",
    "tickets:read",
    "tickets:write",
    "grants:read",
    "audit:read",
  ],
  operations_admin: [
    "kpis:read",
    "merchants:read",
    "merchants:write",
    "devices:read",
    "devices:write",
    "messages:read",
    "messages:write",
    "errors:read",
    "errors:write",
    "flags:read",
    "flags:write",
    "audit:read",
  ],
  read_only_admin: [
    "kpis:read",
    "merchants:read",
    "billing:read",
    "devices:read",
    "messages:read",
    "errors:read",
    "tickets:read",
    "grants:read",
    "flags:read",
    "audit:read",
  ],
};

function requirePermission(ctx: OperatorContext, perm: string): void {
  const perms = ROLE_PERMISSIONS[ctx.role] ?? [];
  if (!perms.includes(perm)) {
    throw new RpcError(403, `role ${ctx.role} lacks permission ${perm}`);
  }
}

const TELEMETRY_FORBIDDEN_KEYS = new Set([
  "customer_name",
  "customer_phone",
  "phone",
  "address",
  "pin",
  "pin_hash",
  "invoice_items",
  "device_token",
]);

function scrubErrorText(raw: string): string {
  return raw
    .replace(/Bearer\s+[A-Za-z0-9._\-]+/gi, "Bearer [REDACTED]")
    .replace(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, "[EMAIL_REDACTED]")
    .replace(/\b(pin|passcode|رمز)\s*[:=]\s*\d{4,8}\b/gi, "$1=[REDACTED]")
    .replace(/\+?\d[\d\s\-]{8,14}\d/g, "[PHONE_REDACTED]");
}

async function requireOperatorContext(req: Request): Promise<OperatorContext> {
  const token = bearerToken(req);
  if (!token) throw new RpcError(401, "operator token is required");
  const requestId = req.headers.get("x-request-id")?.trim() || crypto.randomUUID();
  const isProd = (Deno.env.get("ENVIRONMENT") ?? "production").toLowerCase() === "production";
  const allowDevShared = !isProd && Deno.env.get("ADMIN_ALLOW_DEV_SHARED_TOKEN") === "true";
  const shared = Deno.env.get("ADMIN_BEARER_TOKEN");
  if (allowDevShared && shared && token === shared) {
    return {
      userId: "00000000-0000-0000-0000-000000000000",
      email: "operator@dev-local",
      role: "super_admin",
      aal: "aal2",
      requestId,
    };
  }

  const supabaseUrl = env("SUPABASE_URL").replace(/\/$/, "");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? env("SUPABASE_SERVICE_ROLE_KEY");
  const response = await fetch(`${supabaseUrl}/auth/v1/user`, {
    headers: { apikey: anonKey, Authorization: `Bearer ${token}` },
  });
  if (!response.ok) throw new RpcError(401, "operator session is invalid");
  const user = await response.json() as Json;
  const userId = String(user.id ?? "").trim();
  if (!userId) throw new RpcError(401, "operator identity missing");

  const resolved = await rpc("resolve_operator", { p_user_id: userId }, "admin") as Json | null;
  if (!resolved || resolved.is_active !== true) {
    throw new RpcError(403, "user is not an active operator");
  }
  const role = String(resolved.role ?? "") as OperatorRole;
  if (!(role in ROLE_PERMISSIONS)) {
    throw new RpcError(403, "unsupported operator role");
  }

  const payloadSegment = token.split(".")[1] ?? "";
  let aal = "aal1";
  try {
    const claims = JSON.parse(new TextDecoder().decode(b64UrlToBytes(payloadSegment))) as Json;
    aal = String(claims.aal ?? "aal1");
  } catch {
    aal = "aal1";
  }
  const allowAal1Dev = !isProd && Deno.env.get("ADMIN_ALLOW_AAL1_DEV") === "true";
  if (!allowAal1Dev && aal !== "aal2") {
    throw new RpcError(403, "step-up MFA (aal2) is required");
  }

  return {
    userId,
    email: String(resolved.email ?? user.email ?? "").toLowerCase(),
    role,
    aal,
    requestId,
  };
}

async function handleDeviceMessages(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  const data = await rpc("list_device_messages", {
    p_merchant_id: claims.merchant_id,
    p_branch_id: claims.branch_id,
  }, "admin");
  return jsonResponse({ ok: true, data });
}

async function handleDeviceReportError(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  const body = await req.json().catch(() => ({})) as Json;
  const fingerprint = String(body.fingerprint_hash ?? "").trim();
  const message = scrubErrorText(String(body.message_sanitized ?? body.message ?? "").trim());
  if (!fingerprint || !message) {
    return errorResponse(400, "fingerprint_hash and message are required");
  }
  const stackRaw = body.stack_sanitized ?? body.stack_trace;
  const data = await rpc("report_error", {
    p_merchant_id: claims.merchant_id,
    p_branch_id: claims.branch_id,
    p_device_id: claims.device_id,
    p_fingerprint_hash: fingerprint,
    p_app_version: String(body.app_version ?? "unknown"),
    p_platform: String(body.platform ?? "unknown"),
    p_severity: String(body.severity ?? "medium"),
    p_message_sanitized: message,
    p_stack_sanitized: typeof stackRaw === "string" ? scrubErrorText(stackRaw) : null,
  }, "admin");
  return jsonResponse({ ok: true, data });
}

async function handleDeviceFeatureFlags(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  const data = await rpc("resolve_feature_flags", {
    p_merchant_id: claims.merchant_id,
    p_branch_id: claims.branch_id,
  }, "admin");
  return jsonResponse({ ok: true, data });
}

async function handleDeviceTelemetry(req: Request): Promise<Response> {
  const claims = await requireDevice(req, 30 * 24 * 60 * 60);
  const body = await req.json().catch(() => ({})) as Json;
  const eventId = String(body.event_id ?? "").trim();
  const eventName = String(body.event_name ?? "").trim();
  if (!eventId || !eventName) {
    return errorResponse(400, "event_id and event_name are required");
  }
  const meta = (body.metadata && typeof body.metadata === "object" && !Array.isArray(body.metadata))
    ? body.metadata as Json
    : {};
  for (const key of Object.keys(meta)) {
    if (TELEMETRY_FORBIDDEN_KEYS.has(key.toLowerCase())) {
      return errorResponse(400, `forbidden PII key in telemetry metadata: ${key}`);
    }
  }
  const data = await rpc("record_telemetry_event", {
    p_merchant_id: claims.merchant_id,
    p_branch_id: claims.branch_id,
    p_device_id: claims.device_id,
    p_event_id: eventId,
    p_event_name: eventName,
    p_metadata: meta,
    p_occurred_at: body.occurred_at ?? null,
  }, "admin");
  return jsonResponse({ ok: true, data });
}

// Supabase Auth verifies the SMS. Only the short-lived, single-use provisioning
// ticket is returned to Flutter. Never forward a provider session to a till.
async function handleTrial(req: Request, path: string): Promise<Response> {
  if (Deno.env.get("MBOS_ENABLE_TRIAL") !== "true") return errorResponse(404, "not found");
  const body = await req.json() as Json;
  if (path === "/trial/enrol") {
    const ticket = bearerToken(req);
    if (!ticket) return errorResponse(401,"verification required");
    const result = await rpc("enrol_trial", {
      p_ticket:ticket, p_name:String(body.business_name ?? "").trim(),
      p_branch:String(body.branch_name ?? "").trim(), p_recovery:body.recovery === true,
      p_days:Deno.env.get("MBOS_TRIAL_DAYS") === "30" ? 30 : 14,
    },"admin");
    return jsonResponse(result as Json);
  }
  const phone = String(body.phone ?? "").trim();
  const verify = path === "/trial/verify";
  if (!/^\+[1-9]\d{7,14}$/.test(phone) || (verify && !/^\d{6}$/.test(String(body.otp)))) {
    return errorResponse(400,"invalid phone or code");
  }
  if (await rpc("otp_allow",{p_phone:phone,p_action:verify?"verify":"send"},"admin") !== true) {
    return errorResponse(429,"try later");
  }
  const provider = await fetch(env("SUPABASE_URL").replace(/\/$/,"")+"/auth/v1/"+(verify?"verify":"otp"),{
    method:"POST",headers:{apikey:env("SUPABASE_ANON_KEY"),"Content-Type":"application/json"},
    body:JSON.stringify(verify ? {phone,type:"sms",token:body.otp}
      : {phone,channel:"sms",create_user:body.recovery !== true}),
  });
  if (!provider.ok) {
    await provider.body?.cancel();
    return errorResponse(provider.status===429?429:400,"phone verification unavailable");
  }
  if (!verify) {
    await provider.body?.cancel();
    return jsonResponse({ok:true});
  }
  const {user} = await provider.json();
  if (!user?.id || !user.phone_confirmed_at || String(user.phone).replace(/^\+/,"")!==phone.slice(1)) {
    return errorResponse(403,"phone not verified");
  }
  return jsonResponse(await rpc("phone_ticket",{p_user:user.id,p_phone:phone},"admin") as Json);
}

async function handleAdmin(req: Request, segments: string[]): Promise<Response> {
  const ctx = await requireOperatorContext(req);
  const actor = ctx.email || ctx.userId;
  const body = req.method === "GET" ? {} : await req.json().catch(() => ({})) as Json;
  const operator = {p_user: ctx.userId, p_actor: actor, p_role: ctx.role};
  if (segments.length === 2 && segments[1] === "commercial" && req.method === "GET") {
    requirePermission(ctx, "merchants:read");
    const data = await rpc("commercial_overview", {}, "admin") as Json;
    if (!ROLE_PERMISSIONS[ctx.role].includes("billing:read")) {
      return jsonResponse({ok:true, data:{history:data.history, profile_requests:data.profile_requests}});
    }
    return jsonResponse({ok:true,data});
  }
  if (segments.length === 2 && segments[1] === "plans" && req.method === "POST") {
    requirePermission(ctx, "billing:write");
    return jsonResponse({ok:true,data:await rpc("save_plan",{...operator,p_plan:body},"admin")});
  }

  if (segments[1] === "me" && req.method === "GET" && segments.length === 2) {
    return jsonResponse({
      ok: true,
      data: {
        user_id: ctx.userId,
        email: ctx.email,
        role: ctx.role,
        aal: ctx.aal,
        permissions: ROLE_PERMISSIONS[ctx.role],
      },
    });
  }
  if (segments[1] === "kpis" && req.method === "GET" && segments.length === 2) {
    requirePermission(ctx, "kpis:read");
    const windowDays = Number(new URL(req.url).searchParams.get("window_days") ?? 7);
    return jsonResponse({
      ok: true,
      data: await rpc("get_fleet_kpis", { p_window_days: windowDays }, "admin"),
    });
  }
  if (segments[1] === "merchants" && req.method === "GET" && segments.length === 2) {
    requirePermission(ctx, "merchants:read");
    const search = new URL(req.url).searchParams.get("search") ?? "";
    const data = await rpc("admin_list_merchants", { p_search: search }) as Json[];
    if (!ROLE_PERMISSIONS[ctx.role].includes("billing:read")) {
      for (const row of data) delete row.payment_status;
    }
    return jsonResponse({ ok: true, data });
  }
  if (segments[1] === "merchants" && req.method === "POST" && segments.length === 2) {
    requirePermission(ctx, "merchants:write");
    if (body.idempotency_key || body.start_trial) {
      const {idempotency_key, ...payload} = body;
      return jsonResponse({ok:true, data:await rpc("provision_merchant", {
        p_actor:actor, p_key:idempotency_key ?? null,p_payload:payload,
      },"admin")});
    }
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
    requirePermission(ctx, "audit:read");
    const limit = Number(new URL(req.url).searchParams.get("limit") ?? 100);
    const rows = await rpc("admin_list_audit_logs", { p_limit: limit }) as Json[];
    const canSeeDetails = (ROLE_PERMISSIONS[ctx.role] ?? []).includes("audit:view_details");
    const data = canSeeDetails
      ? rows
      : rows.map(({ before_state: _b, after_state: _a, ...rest }) => rest);
    return jsonResponse({ ok: true, data });
  }
  if (segments[1] === "support-grants" && req.method === "GET") {
    requirePermission(ctx, "grants:read");
    return jsonResponse({ ok: true, data: [] });
  }
  if (segments[1] === "support-grants" && req.method === "POST" && segments.length === 2) {
    requirePermission(ctx, "grants:write");
    return jsonResponse({
      ok: true,
      data: await rpc("create_support_grant", {
        p_actor_user_id: ctx.userId,
        p_actor_email: ctx.email,
        p_actor_role: ctx.role,
        p_operator_user_id: body.operator_user_id,
        p_merchant_id: body.merchant_id,
        p_branch_id: body.branch_id ?? null,
        p_allowed_fields: body.allowed_fields ?? ["metadata"],
        p_reason: body.reason ?? null,
        p_duration_minutes: body.duration_minutes ?? 60,
        p_request_id: ctx.requestId,
      }, "admin"),
    });
  }
  if (segments[1] === "support-grants" && segments.length === 4 && segments[3] === "revoke" && req.method === "POST") {
    requirePermission(ctx, "grants:write");
    return jsonResponse({
      ok: true,
      data: await rpc("revoke_support_grant", {
        p_actor_user_id: ctx.userId,
        p_actor_email: ctx.email,
        p_actor_role: ctx.role,
        p_grant_id: segments[2],
        p_reason: body.reason ?? null,
        p_request_id: ctx.requestId,
      }, "admin"),
    });
  }
  if (segments[1] === "messages" && req.method === "POST" && segments.length === 2) {
    requirePermission(ctx, "messages:write");
    return jsonResponse({
      ok: true,
      data: await rpc("create_message", {
        p_actor_user_id: ctx.userId,
        p_actor_email: ctx.email,
        p_actor_role: ctx.role,
        p_target_scope: body.target_scope,
        p_title: body.title,
        p_body: body.body,
        p_expires_at: body.expires_at,
        p_severity: body.severity ?? "info",
        p_target_merchant_id: body.target_merchant_id ?? null,
        p_target_branch_id: body.target_branch_id ?? null,
        p_target_preset: body.target_preset ?? null,
        p_request_id: ctx.requestId,
      }, "admin"),
    });
  }
  if (segments[1] === "messages" && req.method === "GET") {
    requirePermission(ctx, "messages:read");
    return jsonResponse({ ok: true, data: [] });
  }
  if (segments[1] === "errors" && req.method === "GET") {
    requirePermission(ctx, "errors:read");
    return jsonResponse({ ok: true, data: [] });
  }
  if (segments[1] === "errors" && segments.length === 3 && req.method === "PATCH") {
    requirePermission(ctx, "errors:write");
    return jsonResponse({
      ok: true,
      data: await rpc("update_error_status", {
        p_actor_user_id: ctx.userId,
        p_actor_email: ctx.email,
        p_actor_role: ctx.role,
        p_error_id: segments[2],
        p_status: body.status,
        p_reason: body.reason ?? null,
        p_request_id: ctx.requestId,
      }, "admin"),
    });
  }
  if (segments[1] === "tickets" && req.method === "GET" && segments.length === 2) {
    requirePermission(ctx, "tickets:read");
    return jsonResponse({ ok: true, data: [] });
  }
  if (segments[1] === "tickets" && req.method === "POST" && segments.length === 2) {
    requirePermission(ctx, "tickets:write");
    return jsonResponse({
      ok: true,
      data: await rpc("create_ticket", {
        p_actor_user_id: ctx.userId,
        p_actor_email: ctx.email,
        p_actor_role: ctx.role,
        p_merchant_id: body.merchant_id,
        p_branch_id: body.branch_id ?? null,
        p_error_report_id: body.error_report_id ?? null,
        p_subject: body.subject,
        p_description_sanitized: scrubErrorText(String(body.description_sanitized ?? body.description ?? "")),
        p_priority: body.priority ?? "normal",
        p_attachments: body.attachments ?? [],
        p_request_id: ctx.requestId,
      }, "admin"),
    });
  }
  if (segments[1] === "tickets" && segments.length === 3 && req.method === "PATCH") {
    requirePermission(ctx, "tickets:write");
    return jsonResponse({
      ok: true,
      data: await rpc("update_ticket", {
        p_actor_user_id: ctx.userId,
        p_actor_email: ctx.email,
        p_actor_role: ctx.role,
        p_ticket_id: segments[2],
        p_status: body.status ?? null,
        p_priority: body.priority ?? null,
        p_assigned_to: body.assigned_to_user_id ?? null,
        p_note: body.note ?? null,
        p_request_id: ctx.requestId,
      }, "admin"),
    });
  }
  if (
    segments[1] === "tickets" &&
    segments.length === 5 &&
    segments[3] === "attachments" &&
    req.method === "GET"
  ) {
    requirePermission(ctx, "tickets:read");
    return jsonResponse({
      ok: true,
      data: await rpc("get_ticket_attachment", {
        p_operator_user_id: ctx.userId,
        p_operator_role: ctx.role,
        p_ticket_id: segments[2],
        p_attachment_id: segments[4],
      }, "admin"),
    });
  }
  if (segments[1] === "feature-flags" && req.method === "GET") {
    requirePermission(ctx, "flags:read");
    return jsonResponse({ ok: true, data: {} });
  }
  if (segments[1] === "feature-flags" && (req.method === "PUT" || req.method === "POST")) {
    requirePermission(ctx, "flags:write");
    return jsonResponse({
      ok: true,
      data: await rpc("upsert_feature_flag", {
        p_actor_user_id: ctx.userId,
        p_actor_email: ctx.email,
        p_actor_role: ctx.role,
        p_flag_key: body.flag_key,
        p_scope_type: body.scope_type,
        p_scope_value: body.scope_value ?? "",
        p_enabled: body.enabled === true,
        p_reason: body.reason ?? null,
        p_request_id: ctx.requestId,
      }, "admin"),
    });
  }
  if (segments[1] === "merchants" && segments.length >= 3) {
    const merchantId = segments[2];
    if (req.method==="POST" && segments.length===4 && segments[3]==="profile-review") {
      requirePermission(ctx,"merchants:write");
      if (typeof body.approve!=="boolean") return errorResponse(400,"review decision required");
      return jsonResponse({ok:true,data:await rpc("review_profile",{
        ...operator,p_merchant:merchantId,p_device:body.device_id,p_key:body.request_id,p_approve:body.approve,
      },"admin")});
    }
    if (req.method === "GET" && segments.length === 3) {
      requirePermission(ctx, "merchants:read");
      const data = await rpc("admin_get_merchant", { p_merchant: merchantId }) as Json;
      if (!ROLE_PERMISSIONS[ctx.role].includes("billing:read")) delete data.payments;
      return jsonResponse({ ok: true, data });
    }
    if ((req.method === "PUT" || req.method === "PATCH") && segments.length === 3) {
      requirePermission(ctx, "merchants:write");
      return jsonResponse({
        ok: true,
        data: await rpc("update_merchant_v2", {
          p_actor_user_id: ctx.userId,
          p_actor_email: ctx.email,
          p_actor_role: ctx.role,
          p_merchant_id: merchantId,
          p_business_name: body.business_name ?? null,
          p_contact_name: body.contact_name ?? null,
          p_phone: body.phone ?? null,
          p_owner_name: body.owner_name ?? null,
          p_email: body.email ?? null,
          p_address: body.address ?? null,
          p_plan_code: null, // plan changes require the billing transition
          p_status: body.status ?? null,
          p_reason: body.reason ?? null,
          p_request_id: ctx.requestId,
        }, "admin"),
      });
    }
    if (req.method === "POST" && segments[3] === "branches" && segments.length === 4) {
      requirePermission(ctx, "merchants:write");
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
    if ((req.method === "PATCH" || req.method === "PUT") && segments[3] === "branches" && segments.length === 5) {
      requirePermission(ctx, "merchants:write");
      return jsonResponse({
        ok: true,
        data: await rpc("update_branch_v2", {
          p_actor_user_id: ctx.userId,
          p_actor_email: ctx.email,
          p_actor_role: ctx.role,
          p_merchant_id: merchantId,
          p_branch_id: segments[4],
          p_name: body.name ?? null,
          p_manager_name: body.manager_name ?? null,
          p_address: body.address ?? null,
          p_phone: body.phone ?? null,
          p_operating_mode: body.operating_mode ?? null,
          p_shift_policy: body.shift_policy ?? null,
          p_status: body.status ?? null,
          p_reason: body.reason ?? null,
          p_request_id: ctx.requestId,
        }, "admin"),
      });
    }
    if (
      req.method === "POST" &&
      segments[3] === "activation-codes" &&
      segments.length === 4
    ) {
      requirePermission(ctx, "devices:write");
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
      requirePermission(ctx, "devices:write");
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
    if (req.method === "POST" && segments.length === 4 && segments[3] === "invoices") {
      requirePermission(ctx, "billing:write");
      return jsonResponse({ok:true,data:await rpc("open_invoice",{
        ...operator,p_merchant:merchantId,p_plan:body.plan_code,p_due:body.due_at,p_key:body.idempotency_key,
      },"admin")});
    }
    if (req.method === "POST" && segments[3] === "payments" && segments.length === 4) {
      requirePermission(ctx, "billing:write");
      if (!Number.isSafeInteger(body.amount_minor) || Number(body.amount_minor) <= 0 ||
          typeof body.idempotency_key !== "string" || !body.idempotency_key.trim()) {
        return errorResponse(400, "positive amount and payment key required");
      }
      if (body.invoice_id) {
        return jsonResponse({ok:true,data:await rpc("pay_invoice",{
          ...operator,p_merchant:merchantId,p_invoice:body.invoice_id,p_amount:body.amount_minor,
          p_method:body.method,p_key:body.idempotency_key,p_notes:body.notes ?? null,
        },"admin")});
      }
      return jsonResponse({
        ok: true,
        data: await rpc("record_payment_idempotent", {
          p_actor_user_id: ctx.userId,
          p_actor_email: ctx.email,
          p_actor_role: ctx.role,
          p_merchant_id: merchantId,
          p_amount_minor: body.amount_minor,
          p_method: body.method,
          p_period_days: body.period_days,
          p_currency: body.currency ?? "EGP",
          p_notes: body.notes ?? null,
          p_idempotency_key: body.idempotency_key ?? null,
          p_request_id: ctx.requestId,
        }, "admin"),
      });
    }
    if (req.method === "POST" && segments[3] === "subscription") {
      requirePermission(ctx, "billing:write");
      return jsonResponse({
        ok: true,
        data: await rpc("transition_subscription", {
          p_actor_user_id: ctx.userId,
          p_actor_email: ctx.email,
          p_actor_role: ctx.role,
          p_merchant_id: merchantId,
          p_action: body.action,
          p_reason: body.reason ?? null,
          p_period_days: body.period_days ?? null,
          p_grace_days: body.grace_days ?? null,
          p_plan_code: body.action === "change_plan" ? body.plan_code : null,
          p_request_id: ctx.requestId,
        }, "admin"),
      });
    }
    if (req.method === "POST" && segments[3] === "subscription-status") {
      requirePermission(ctx, "billing:write");
      const action = new Map([["active","reactivate"],["suspended","suspend"],["cancelled","cancel"]]).get(String(body.status));
      if (!action) return errorResponse(400,"unsupported subscription status");
      return jsonResponse({ok:true,data:await rpc("transition_subscription", {
        p_actor_user_id:ctx.userId,p_actor_email:ctx.email,p_actor_role:ctx.role,
        p_merchant_id:merchantId,p_action:action,p_reason:body.reason??null,p_request_id:ctx.requestId,
      },"admin")});
    }
    if (
      req.method === "POST" &&
      segments[3] === "devices" &&
      segments.length === 6 &&
      segments[5] === "manage"
    ) {
      requirePermission(ctx, "devices:write");
      return jsonResponse({
        ok: true,
        data: await rpc("manage_device", {
          p_actor_user_id: ctx.userId,
          p_actor_email: ctx.email,
          p_actor_role: ctx.role,
          p_merchant_id: merchantId,
          p_device_id: segments[4],
          p_action: body.action,
          p_new_name: body.new_name ?? null,
          p_target_branch_id: body.target_branch_id ?? null,
          p_reason: body.reason ?? null,
          p_request_id: ctx.requestId,
        }, "admin"),
      });
    }
    if (
      req.method === "POST" &&
      segments[3] === "devices" &&
      segments.length === 6 &&
      segments[5] === "replace"
    ) {
      requirePermission(ctx, "devices:write");
      const branchId = String(body.branch_id ?? "").trim();
      const newFingerprint = String(body.new_fingerprint ?? "").trim();
      const newDeviceName = String(body.new_device_name ?? "").trim();
      const newPlatform = String(body.new_platform ?? "").trim();
      const emergency = body.emergency === true;
      const reason = String(body.reason ?? "").trim();
      if (!branchId || !newFingerprint || !newDeviceName || !newPlatform) {
        return errorResponse(400, "replacement device fields are incomplete");
      }
      if (emergency && !reason) {
        return errorResponse(400, "emergency replacement requires a reason");
      }
      const detail = await rpc("admin_get_merchant", {
        p_merchant: merchantId,
      }) as Json;
      const branches = (detail.branches as Json[] | undefined) ?? [];
      const foundDevice = branches.some((entry) => {
        const b = entry.branch as Json | undefined;
        if (String(b?.id ?? "") !== branchId) return false;
        const devices = (entry.devices as Json[] | undefined) ?? [];
        return devices.some((d) => String(d.id ?? "") === segments[4]);
      });
      if (!foundDevice) {
        return errorResponse(404, "device not found for this merchant branch");
      }
      const expectedSeq = body.expected_final_sequence;
      return jsonResponse({
        ok: true,
        data: await rpc("replace_branch_writer", {
          p_merchant: merchantId,
          p_branch: branchId,
          p_old_device: segments[4],
          p_new_fingerprint: newFingerprint,
          p_new_device_name: newDeviceName,
          p_new_platform: newPlatform,
          p_emergency: emergency,
          p_reason: reason || null,
          p_actor: actor,
          p_expected_final_sequence: typeof expectedSeq === "number" ? expectedSeq : null,
        }, "sync"),
      });
    }
    if (
      req.method === "GET" &&
      segments[3] === "recovery-bundles" &&
      segments.length === 4
    ) {
      requirePermission(ctx, "devices:read");
      const branchId = new URL(req.url).searchParams.get("branch_id");
      return jsonResponse({
        ok: true,
        data: await rpc("list_recovery_bundles", {
          p_merchant: merchantId,
          p_branch: branchId || null,
        }, "sync"),
      });
    }
    if (
      req.method === "POST" &&
      segments[3] === "recovery-bundles" &&
      segments.length === 6 &&
      segments[5] === "import"
    ) {
      requirePermission(ctx, "devices:write");
      const branchId = String(body.branch_id ?? "").trim();
      const reason = String(body.reason ?? "").trim();
      if (!branchId || !reason) {
        return errorResponse(400, "branch_id and reason are required for recovery import");
      }
      const result = await rpc("import_recovery_bundle", {
        p_merchant: merchantId,
        p_branch: branchId,
        p_recovery_event_id: segments[4],
        p_actor: actor,
        p_reason: reason,
      }, "sync") as Json;
      if (result.ok !== true) {
        const status = result.error_code === "not_found" ? 404 : 409;
        return jsonResponse({ ok: false, error: result.error, error_code: result.error_code, data: result }, status);
      }
      return jsonResponse({ ok: true, data: result });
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
    if (req.method==="POST" && ["/trial/otp","/trial/verify","/trial/enrol"].includes(path)) {
      return await handleTrial(req,path);
    }
    if (req.method==="POST" && path==="/commercial/profile") {
      const device = await requireDevice(req);
      if (device.role!=="writer") return errorResponse(403,"writer required");
      const change = await req.json() as Json;
      return jsonResponse(await rpc("device_profile",{
        p_device:device.device_id,p_merchant:device.merchant_id,p_branch:device.branch_id,
        p_epoch:device.writer_epoch,p_change:change,
      },"admin") as Json);
    }
    if (req.method === "POST" && path === "/commercial/renewal") {
      const device = await requireDevice(req, 30 * 24 * 60 * 60);
      return jsonResponse(await rpc("request_renewal",{p_device:device.device_id},"admin") as Json);
    }
    if (req.method === "POST" && path === "/activation/redeem") return await handleRedeem(req);
    if (req.method === "GET" && path === "/sync/health") return await handleHealth(req);
    if (req.method === "POST" && path === "/sync/push") return await handlePush(req);
    if (req.method === "GET" && path === "/sync/delta") return await handleDelta(req, url);
    if (req.method === "POST" && path === "/sync/device-status") {
      return errorResponse(405, "method not allowed");
    }
    if (req.method === "GET" && path === "/sync/device-status") return await handleDeviceStatus(req);
    if (req.method === "GET" && path === "/sync/watermark") return await handleWatermark(req);
    if (req.method === "POST" && path === "/sync/recovery") return await handleRecovery(req);
    if (req.method === "GET" && path === "/sync/messages") return await handleDeviceMessages(req);
    if (req.method === "POST" && path === "/sync/errors") return await handleDeviceReportError(req);
    if (req.method === "GET" && path === "/sync/feature-flags") return await handleDeviceFeatureFlags(req);
    if (req.method === "POST" && path === "/sync/telemetry") return await handleDeviceTelemetry(req);
    if (req.method === "POST" && path === "/sync/decisions") return await handleCreateDecision(req);
    if (req.method === "POST" && segments[0] === "sync" && segments[1] === "decisions" && segments.length === 4 && segments[3] === "consume") {
      return await handleConsumeDecision(req, segments[2]);
    }
    if (req.method === "GET" && path === "/owner/decisions") return await handleOwnerDecisions(req, url);
    if (req.method === "POST" && segments[0] === "owner" && segments[1] === "decisions" && segments.length === 4 && segments[3] === "resolve") {
      return await handleOwnerResolveDecision(req, segments[2]);
    }
    if (req.method === "POST" && path === "/sync/branch-totals") return await handleBranchTotals(req);
    if (req.method === "GET" && path === "/owner/pulse") return await handleOwnerPulse(req, url);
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
