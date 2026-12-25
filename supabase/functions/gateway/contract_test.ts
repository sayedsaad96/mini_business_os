// Gateway contract tests: route guards, device-token binding and licence
// signing. These run without Supabase because every case is rejected before
// the service-role RPC (or exercises the offline verification contract).
//
//   deno test --allow-env supabase/functions/gateway/contract_test.ts

import { strict as assert } from "node:assert";
import {
  handleRequest,
  issueDeviceToken,
  signLicence,
  verifyDeviceToken,
} from "./index.ts";

Deno.env.set("DEVICE_TOKEN_SECRET", "contract-test-device-secret");
Deno.env.set("SUPABASE_URL", "https://contract-test.invalid");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "contract-test-service-role");
Deno.env.set("ENVIRONMENT", "development");
Deno.env.set("ADMIN_ALLOW_DEV_SHARED_TOKEN", "true");
Deno.env.set("ADMIN_ALLOW_AAL1_DEV", "true");
Deno.env.set("ADMIN_BEARER_TOKEN", "contract-test-admin");
Deno.env.delete("ADMIN_REQUIRE_MFA");
Deno.env.delete("ADMIN_EMAILS");

function request(path: string, init?: RequestInit): Request {
  return new Request(`http://localhost/gateway${path}`, init);
}

function base64UrlToBytes(value: string): Uint8Array<ArrayBuffer> {
  const padded = value.replaceAll("-", "+").replaceAll("_", "/") +
    "=".repeat((4 - (value.length % 4)) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(new ArrayBuffer(binary.length));
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

const deviceClaims = {
  merchant_id: "11111111-1111-1111-1111-111111111111",
  branch_id: "22222222-2222-2222-2222-222222222222",
  device_id: "33333333-3333-3333-3333-333333333333",
  role: "writer" as const,
  writer_id: "44444444-4444-4444-4444-444444444444",
  writer_epoch: 3,
};

const ownerClaims = {
  merchant_id: deviceClaims.merchant_id,
  branch_id: deviceClaims.branch_id,
  device_id: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
  role: "owner" as const,
  writer_id: null,
  writer_epoch: 0,
};

function bytesToB64(value: Uint8Array): string {
  let binary = "";
  for (const byte of value) binary += String.fromCharCode(byte);
  return btoa(binary);
}

function decodeTokenSegment(token: string, index: number): Record<string, unknown> {
  const segment = token.split(".")[index];
  return JSON.parse(new TextDecoder().decode(base64UrlToBytes(segment))) as Record<string, unknown>;
}

async function generateP256KeyPair(): Promise<{ keyPair: CryptoKeyPair; pkcs8B64: string }> {
  const keyPair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  ) as CryptoKeyPair;
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", keyPair.privateKey));
  return { keyPair, pkcs8B64: bytesToB64(pkcs8) };
}

async function verifyLicenceSignature(
  publicKey: CryptoKey,
  token: string,
): Promise<boolean> {
  const [payloadSegment, signatureSegment] = token.split(".");
  return await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    publicKey,
    base64UrlToBytes(signatureSegment),
    new TextEncoder().encode(
      new TextDecoder().decode(base64UrlToBytes(payloadSegment)),
    ),
  );
}

async function withStubbedFetch<T>(
  handler: (url: string, body: Record<string, unknown> | null) => Response | Promise<Response>,
  run: () => Promise<T>,
): Promise<T> {
  const original = globalThis.fetch;
  globalThis.fetch = async (input: RequestInfo | URL, init?: RequestInit) => {
    const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
    const body = typeof init?.body === "string"
      ? JSON.parse(init.body) as Record<string, unknown>
      : null;
    return await handler(url, body);
  };
  try {
    return await run();
  } finally {
    globalThis.fetch = original;
  }
}

function jsonBody(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.test("OPTIONS answers the CORS preflight", async () => {
  const response = await handleRequest(request("/sync/push", { method: "OPTIONS" }));
  assert.equal(response.status, 204);
  assert.equal(response.headers.get("Access-Control-Allow-Origin"), "*");
});

Deno.test("unknown routes return 404", async () => {
  const response = await handleRequest(request("/not-a-route"));
  assert.equal(response.status, 404);
});

Deno.test("activation rejects incomplete requests before any RPC", async () => {
  const response = await handleRequest(request("/activation/redeem", {
    method: "POST",
    body: JSON.stringify({ code: "ACT-ONLY" }),
  }));
  assert.equal(response.status, 400);
});

Deno.test("device routes refuse missing or malformed tokens", async () => {
  const missing = await handleRequest(request("/sync/push", {
    method: "POST",
    body: JSON.stringify({ events: [] }),
  }));
  assert.equal(missing.status, 401);

  const malformed = await handleRequest(request("/sync/delta?merchant_id=m&branch_id=b", {
    headers: { Authorization: "Bearer not-a-token" },
  }));
  assert.equal(malformed.status, 401);
});

Deno.test("health without a device token advertises no capabilities", async () => {
  const response = await handleRequest(request("/sync/health"));
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.ok, true);
  assert.deepEqual(body.capabilities, []);
});

Deno.test("health with a device token advertises scoped pulls", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const response = await handleRequest(request("/sync/health", {
    headers: { Authorization: `Bearer ${token}` },
  }));
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.ok(body.capabilities.includes("posting_bundles_v2"));
  assert.ok(body.capabilities.includes("sync_scope_v1"));
});

Deno.test("admin routes refuse anonymous callers", async () => {
  const response = await handleRequest(request("/admin/merchants"));
  assert.equal(response.status, 401);
});

Deno.test("device tokens round-trip their merchant/branch/device/role/epoch binding", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const claims = await verifyDeviceToken(token);
  assert.equal(claims.merchant_id, deviceClaims.merchant_id);
  assert.equal(claims.branch_id, deviceClaims.branch_id);
  assert.equal(claims.device_id, deviceClaims.device_id);
  assert.equal(claims.role, "writer");
  assert.equal(claims.writer_id, deviceClaims.writer_id);
  assert.equal(claims.writer_epoch, deviceClaims.writer_epoch);
  assert.ok(claims.exp > Math.floor(Date.now() / 1000));
});

Deno.test("owner device tokens carry role owner with no writer binding", async () => {
  const token = await issueDeviceToken({
    ...ownerClaims,
    // Even if a caller passes a writer binding, owner tokens never carry it.
    writer_id: "ignored-writer",
    writer_epoch: 9,
  });
  const claims = await verifyDeviceToken(token);
  assert.equal(claims.role, "owner");
  assert.equal(claims.writer_id, null);
  assert.equal(claims.writer_epoch, 0);
});

Deno.test("writer device tokens require a writer id and positive epoch", async () => {
  await assert.rejects(
    () => issueDeviceToken({ ...deviceClaims, writer_id: null }),
    /writer_id/,
  );
  await assert.rejects(
    () => issueDeviceToken({ ...deviceClaims, writer_epoch: 0 }),
    /writer_id/,
  );
});

Deno.test("legacy device tokens without a role are treated as writers", async () => {
  const header = bytesToB64(new TextEncoder().encode(JSON.stringify({ alg: "HS256", typ: "DEV" })));
  const payload = btoa(JSON.stringify({
    merchant_id: deviceClaims.merchant_id,
    branch_id: deviceClaims.branch_id,
    device_id: deviceClaims.device_id,
    writer_id: deviceClaims.writer_id,
    writer_epoch: deviceClaims.writer_epoch,
    exp: Math.floor(Date.now() / 1000) + 3600,
  })).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
  const signingInput = `${header}.${payload}`;
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode("contract-test-device-secret"),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = new Uint8Array(
    await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(signingInput)),
  );
  const token = `${signingInput}.${bytesToB64(signature).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "")}`;
  const claims = await verifyDeviceToken(token);
  assert.equal(claims.role, "writer");
  assert.equal(claims.writer_id, deviceClaims.writer_id);
});

Deno.test("owner device tokens cannot push operational bundles", async () => {
  const token = await issueDeviceToken(ownerClaims);
  const response = await handleRequest(request("/sync/push", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({
      events: [{
        id: "event-owner",
        entity_type: "posting_bundle",
        payload: {
          event_id: "event-owner",
          merchant_id: ownerClaims.merchant_id,
          branch_id: ownerClaims.branch_id,
          device_id: ownerClaims.device_id,
          writer_epoch: 0,
        },
      }],
    }),
  }));
  assert.equal(response.status, 403);
  assert.match((await response.json()).error, /owner device/);
});

Deno.test("a token cannot read a branch outside its claim", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const response = await handleRequest(request(
    "/sync/delta?merchant_id=99999999-9999-9999-9999-999999999999&branch_id=" +
      deviceClaims.branch_id,
    { headers: { Authorization: `Bearer ${token}` } },
  ));
  assert.equal(response.status, 403);
});

Deno.test("only control and posting pull scopes are accepted", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const response = await handleRequest(request(
    `/sync/delta?merchant_id=${deviceClaims.merchant_id}` +
      `&branch_id=${deviceClaims.branch_id}&scope=legacy`,
    { headers: { Authorization: `Bearer ${token}` } },
  ));
  assert.equal(response.status, 400);
});

Deno.test("an event id that disagrees with its payload is refused", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const response = await handleRequest(request("/sync/push", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({
      events: [{
        id: "66666666-6666-6666-6666-666666666666",
        entity_type: "posting_bundle",
        payload: {
          event_id: "77777777-7777-7777-7777-777777777777",
          merchant_id: deviceClaims.merchant_id,
          branch_id: deviceClaims.branch_id,
          device_id: deviceClaims.device_id,
          writer_epoch: deviceClaims.writer_epoch,
        },
      }],
    }),
  }));
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.results[0].ok, false);
  assert.equal(body.results[0].error_code, "event_id_mismatch");
});

Deno.test("legacy events are refused without being treated as bundles", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const response = await handleRequest(request("/sync/push", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({
      events: [{ id: "event-1", entity_type: "approval_action", payload: {} }],
    }),
  }));
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.results[0].ok, false);
  assert.match(String(body.results[0].error), /posting bundles required/);
});

Deno.test("a bundle from another device scope is refused", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const response = await handleRequest(request("/sync/push", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({
      events: [{
        id: "event-2",
        entity_type: "posting_bundle",
        payload: {
          event_id: "event-2",
          merchant_id: deviceClaims.merchant_id,
          branch_id: deviceClaims.branch_id,
          device_id: "55555555-5555-5555-5555-555555555555",
          writer_epoch: deviceClaims.writer_epoch,
        },
      }],
    }),
  }));
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.results[0].ok, false);
  assert.equal(body.results[0].error_code, "scope_mismatch");
  assert.match(String(body.results[0].error), /scope does not match/);
});

Deno.test("the licence payload is signed with the gateway P-256 key", async () => {
  Deno.env.delete("LICENCE_SIGNING_KEYRING");
  Deno.env.delete("LICENCE_SIGNING_KEY_ID");
  const { keyPair, pkcs8B64 } = await generateP256KeyPair();
  Deno.env.set("LICENCE_SIGNING_KEY_PKCS8_B64", pkcs8B64);

  const { token, claims } = await signLicence({
    ...deviceClaims,
    subscription_status: "active",
    valid_until: "2027-01-01T00:00:00Z",
    offline_grace_until: "2027-01-08T00:00:00Z",
    issued_at: "2026-12-12T00:00:00Z",
  });
  assert.ok(await verifyLicenceSignature(keyPair.publicKey, token));
  const payload = decodeTokenSegment(token, 0);
  assert.equal(payload.writer_epoch, deviceClaims.writer_epoch);
  assert.equal(payload.role, "writer");
  assert.equal(payload.key_id, "k1");
  assert.equal(claims.device_id, deviceClaims.device_id);
  assert.equal(claims.key_id, "k1");
});

Deno.test("the signing keyring rotates keys and embeds the active key id", async () => {
  const first = await generateP256KeyPair();
  const second = await generateP256KeyPair();
  Deno.env.set(
    "LICENCE_SIGNING_KEYRING",
    JSON.stringify({ k1: first.pkcs8B64, k2: second.pkcs8B64 }),
  );
  Deno.env.set("LICENCE_SIGNING_KEY_ID", "k2");
  try {
    const payload = {
      ...deviceClaims,
      subscription_status: "active",
      valid_until: "2027-01-01T00:00:00Z",
      offline_grace_until: "2027-01-08T00:00:00Z",
      issued_at: "2026-12-12T00:00:00Z",
    };
    const rotated = await signLicence(payload);
    assert.equal(decodeTokenSegment(rotated.token, 0).key_id, "k2");
    assert.ok(await verifyLicenceSignature(second.keyPair.publicKey, rotated.token));
    assert.equal(
      await verifyLicenceSignature(first.keyPair.publicKey, rotated.token),
      false,
    );

    Deno.env.set("LICENCE_SIGNING_KEY_ID", "k1");
    const original = await signLicence(payload);
    assert.equal(decodeTokenSegment(original.token, 0).key_id, "k1");
    assert.ok(await verifyLicenceSignature(first.keyPair.publicKey, original.token));
  } finally {
    Deno.env.delete("LICENCE_SIGNING_KEYRING");
    Deno.env.delete("LICENCE_SIGNING_KEY_ID");
    // Restore the single-key fallback for any later test.
    const restored = await generateP256KeyPair();
    Deno.env.set("LICENCE_SIGNING_KEY_PKCS8_B64", restored.pkcs8B64);
  }
});

Deno.test("an unknown active signing key id is refused", async () => {
  const key = await generateP256KeyPair();
  Deno.env.set("LICENCE_SIGNING_KEYRING", JSON.stringify({ k1: key.pkcs8B64 }));
  Deno.env.set("LICENCE_SIGNING_KEY_ID", "missing");
  try {
    await assert.rejects(
      () => signLicence({
        ...deviceClaims,
        subscription_status: "active",
        valid_until: "2027-01-01T00:00:00Z",
        offline_grace_until: "2027-01-08T00:00:00Z",
        issued_at: "2026-12-12T00:00:00Z",
      }),
      /not present in the keyring/,
    );
  } finally {
    Deno.env.delete("LICENCE_SIGNING_KEYRING");
    Deno.env.delete("LICENCE_SIGNING_KEY_ID");
  }
});

Deno.test("owner licences sign with null writer and zero epoch", async () => {
  Deno.env.delete("LICENCE_SIGNING_KEYRING");
  Deno.env.delete("LICENCE_SIGNING_KEY_ID");
  const { keyPair, pkcs8B64 } = await generateP256KeyPair();
  Deno.env.set("LICENCE_SIGNING_KEY_PKCS8_B64", pkcs8B64);
  const { token, claims } = await signLicence({
    ...ownerClaims,
    writer_id: "ignored",
    writer_epoch: 5,
    subscription_status: "active",
    valid_until: "2027-01-01T00:00:00Z",
    offline_grace_until: "2027-01-08T00:00:00Z",
    issued_at: "2026-12-12T00:00:00Z",
  });
  assert.ok(await verifyLicenceSignature(keyPair.publicKey, token));
  assert.equal(claims.role, "owner");
  assert.equal(claims.writer_id, null);
  assert.equal(claims.writer_epoch, 0);
  assert.equal(decodeTokenSegment(token, 0).role, "owner");
});

Deno.test("writer licences require a writer id and positive epoch", async () => {
  await assert.rejects(
    () => signLicence({
      ...deviceClaims,
      writer_id: null,
      subscription_status: "active",
      valid_until: "2027-01-01T00:00:00Z",
      offline_grace_until: "2027-01-08T00:00:00Z",
      issued_at: "2026-12-12T00:00:00Z",
    }),
    /writer_id/,
  );
  await assert.rejects(
    () => signLicence({
      ...deviceClaims,
      writer_epoch: 0,
      subscription_status: "active",
      valid_until: "2027-01-01T00:00:00Z",
      offline_grace_until: "2027-01-08T00:00:00Z",
      issued_at: "2026-12-12T00:00:00Z",
    }),
    /writer_id/,
  );
});

Deno.test("activation rejects unsupported kinds before any RPC", async () => {
  const response = await handleRequest(request("/activation/redeem", {
    method: "POST",
    body: JSON.stringify({
      code: "OWN-1234-5678-9ABC-DEF0-1234",
      device_fingerprint: "fp-1",
      kind: "admin_override",
      idempotency_key: "idem-1",
    }),
  }));
  assert.equal(response.status, 400);
  const body = await response.json();
  assert.equal(body.error_code, "invalid_request");
});

Deno.test("activation requires kind and idempotency key", async () => {
  for (const payload of [
    { code: "MBOS-1", device_fingerprint: "fp-1", kind: "operational" },
    { code: "MBOS-1", device_fingerprint: "fp-1", idempotency_key: "idem-1" },
  ]) {
    const response = await handleRequest(request("/activation/redeem", {
      method: "POST",
      body: JSON.stringify(payload),
    }));
    assert.equal(response.status, 400);
    const body = await response.json();
    assert.equal(body.error_code, "invalid_request");
  }
});

Deno.test("activation passes kind and idempotency to v2 and maps rejection statuses", async () => {
  const cases: Array<[string, number, boolean]> = [
    ["attempt_limit", 429, true],
    ["expired", 410, false],
    ["cancelled", 410, false],
    ["already_consumed", 410, false],
    ["role_conflict", 409, false],
    ["device_conflict", 409, false],
    ["branch_writer_exists", 409, false],
    ["replacement_conflict", 409, false],
    ["device_scope_conflict", 409, false],
    ["idempotency_conflict", 409, false],
    ["invalid_code", 400, false],
    ["wrong_kind", 400, false],
    ["merchant_inactive", 400, false],
    ["branch_inactive", 400, false],
    ["subscription_inactive", 400, false],
  ];
  for (const [errorCode, expectedStatus, retryable] of cases) {
    let calledUrl = "";
    const calledBody: Record<string, unknown> = {};
    const response = await withStubbedFetch((url, body) => {
      calledUrl = url;
      Object.assign(calledBody, body);
      return jsonBody({
        ok: false,
        error_code: errorCode,
        error: `rejected ${errorCode}`,
        retryable,
      });
    }, () => handleRequest(request("/activation/redeem", {
      method: "POST",
      body: JSON.stringify({
        code: "MBOS-AAAA-BBBB-CCCC-DDDD-EEEE",
        device_name: "Till 1",
        device_fingerprint: "fp-1",
        platform: "windows",
        kind: "operational",
        idempotency_key: "idem-1",
      }),
    })));
    assert.equal(response.status, expectedStatus, errorCode);
    const body = await response.json();
    assert.equal(body.error_code, errorCode);
    assert.equal(body.retryable, retryable);
    assert.match(calledUrl, /\/rpc\/redeem_activation_code_v2$/);
    assert.equal(calledBody?.p_expected_kind, "operational");
    assert.equal(calledBody?.p_idempotency_key, "idem-1");
  }
});

Deno.test("activation success signs a role-aware licence and device token", async () => {
  Deno.env.delete("LICENCE_SIGNING_KEYRING");
  Deno.env.delete("LICENCE_SIGNING_KEY_ID");
  const { pkcs8B64 } = await generateP256KeyPair();
  Deno.env.set("LICENCE_SIGNING_KEY_PKCS8_B64", pkcs8B64);
  const licence = {
    merchant_id: deviceClaims.merchant_id,
    branch_id: deviceClaims.branch_id,
    device_id: deviceClaims.device_id,
    writer_id: deviceClaims.writer_id,
    writer_epoch: 2,
    device_role: "writer",
    subscription_status: "active",
    valid_until: "2027-01-01T00:00:00Z",
    offline_grace_until: "2027-01-08T00:00:00Z",
    issued_at: "2026-12-12T00:00:00Z",
  };
  const calledBody: Record<string, unknown> = {};
  const response = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/redeem_activation_code_v2$/);
    Object.assign(calledBody, body);
    return jsonBody({
      ok: true,
      registration: {
        merchant_id: deviceClaims.merchant_id,
        branch_id: deviceClaims.branch_id,
        device_id: deviceClaims.device_id,
        writer_id: deviceClaims.writer_id,
        writer_epoch: 2,
        role: "writer",
        merchant_code: "M-1",
        business_name: "Shop",
        branch_code: "B1",
        branch_name: "Main",
        business_preset: "general_trade",
        entitlement_expires_at: "2027-01-01T00:00:00Z",
        entitlement_signature: "sig",
        licence,
      },
    });
  }, () => handleRequest(request("/activation/redeem", {
    method: "POST",
    body: JSON.stringify({
      code: "REP-AAAA-BBBB-CCCC-DDDD-EEEE",
      device_name: "Till 1",
      device_fingerprint: "fp-rep",
      platform: "windows",
      kind: "replacement",
      idempotency_key: "idem-rep",
    }),
  })));
  assert.equal(response.status, 200);
  assert.equal(calledBody?.p_expected_kind, "replacement");
  assert.equal(calledBody?.p_idempotency_key, "idem-rep");
  const body = await response.json();
  const registration = body.registration as Record<string, unknown>;
  assert.equal(registration.role, "writer");
  assert.equal(registration.writer_epoch, 2);
  assert.equal(registration.licence, undefined);
  const licenceToken = registration.licence_token as string;
  const licencePayload = decodeTokenSegment(licenceToken, 0);
  assert.equal(licencePayload.role, "writer");
  assert.equal(licencePayload.key_id, "k1");
  const devicePayload = decodeTokenSegment(registration.device_token as string, 1);
  assert.equal(devicePayload.role, "writer");
  assert.equal(devicePayload.writer_id, deviceClaims.writer_id);
  assert.equal(devicePayload.writer_epoch, 2);
});

Deno.test("licence refresh is role aware and refuses retired writers", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const basePayload = {
    merchant_id: deviceClaims.merchant_id,
    branch_id: deviceClaims.branch_id,
    device_id: deviceClaims.device_id,
    writer_id: deviceClaims.writer_id,
    writer_epoch: deviceClaims.writer_epoch,
    device_role: "writer",
    subscription_status: "active",
    valid_until: "2027-01-01T00:00:00Z",
    offline_grace_until: "2027-01-08T00:00:00Z",
    issued_at: "2026-12-12T00:00:00Z",
  };

  let rpcPayload: Record<string, unknown> = basePayload;
  const refresh = (claimsToken: string) => withStubbedFetch(
    (url) => {
      assert.match(url, /\/rpc\/get_device_licence$/);
      return jsonBody(rpcPayload);
    },
    () => handleRequest(request("/sync/licence", {
      headers: { Authorization: `Bearer ${claimsToken}` },
    })),
  );

  const fresh = await refresh(token);
  assert.equal(fresh.status, 200);
  const body = await fresh.json();
  assert.equal(
    decodeTokenSegment(body.licence_token, 0).role,
    "writer",
  );

  rpcPayload = { ...basePayload, writer_epoch: 0, subscription_status: "suspended" };
  const retired = await refresh(token);
  assert.equal(retired.status, 410);

  rpcPayload = { ...basePayload, writer_id: "another-writer" };
  const rebound = await refresh(token);
  assert.equal(rebound.status, 410);

  rpcPayload = { ...basePayload, device_id: "another-device" };
  const foreign = await refresh(token);
  assert.equal(foreign.status, 403);

  const ownerToken = await issueDeviceToken(ownerClaims);
  rpcPayload = {
    ...basePayload,
    device_id: ownerClaims.device_id,
    writer_id: null,
    writer_epoch: 0,
    device_role: "owner",
  };
  const owner = await refresh(ownerToken);
  assert.equal(owner.status, 200);
  const ownerBody = await owner.json();
  const ownerLicence = decodeTokenSegment(ownerBody.licence_token, 0);
  assert.equal(ownerLicence.role, "owner");
  assert.equal(ownerLicence.writer_id, null);
  assert.equal(ownerLicence.writer_epoch, 0);
  const ownerDevice = decodeTokenSegment(ownerBody.device_token, 1);
  assert.equal(ownerDevice.role, "owner");
  assert.equal(ownerDevice.writer_epoch, 0);

  rpcPayload = { ...basePayload };
  const roleSwap = await refresh(ownerToken);
  assert.equal(roleSwap.status, 403);
});

Deno.test("health advertises control, status and recovery capabilities", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const response = await handleRequest(request("/sync/health", {
    headers: { Authorization: `Bearer ${token}` },
  }));
  assert.equal(response.status, 200);
  const body = await response.json();
  for (
    const capability of [
      "posting_bundles_v2",
      "sync_scope_v1",
      "device_status_v1",
      "control_revocations_v1",
      "recovery_intake_v1",
    ]
  ) {
    assert.ok(body.capabilities.includes(capability), capability);
  }
});

Deno.test("device status route is scoped to the token device and role", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const status = {
    merchant_id: deviceClaims.merchant_id,
    branch_id: deviceClaims.branch_id,
    device_id: deviceClaims.device_id,
    device_role: "writer",
    device_status: "active",
    writer_id: deviceClaims.writer_id,
    writer_epoch: deviceClaims.writer_epoch,
    writer_epoch_status: "active",
    subscription_status: "active",
    valid_until: "2027-01-01T00:00:00Z",
    offline_grace_until: "2027-01-08T00:00:00Z",
    policy_version: 2,
    server_time: "2026-12-24T10:00:00Z",
    last_sync_at: "2026-12-24T09:30:00Z",
    last_sequence: 12,
    recovery_allowed: false,
  };
  let rpcBody: Record<string, unknown> | null = null;
  const response = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/get_device_sync_status$/);
    rpcBody = body;
    return jsonBody(status);
  }, () => handleRequest(request("/sync/device-status", {
    headers: { Authorization: `Bearer ${token}` },
  })));
  assert.equal(response.status, 200);
  assert.deepEqual(rpcBody, { p_device_id: deviceClaims.device_id });
  assert.deepEqual(await response.json(), status);

  const foreign = await withStubbedFetch(
    () => jsonBody({ ...status, device_id: "55555555-5555-5555-5555-555555555555" }),
    () => handleRequest(request("/sync/device-status", {
      headers: { Authorization: `Bearer ${token}` },
    })),
  );
  assert.equal(foreign.status, 403);

  const wrongRole = await withStubbedFetch(
    () => jsonBody({ ...status, device_role: "owner" }),
    () => handleRequest(request("/sync/device-status", {
      headers: { Authorization: `Bearer ${token}` },
    })),
  );
  assert.equal(wrongRole.status, 403);

  const anonymous = await handleRequest(request("/sync/device-status"));
  assert.equal(anonymous.status, 401);
});

Deno.test("recovery intake is writer-only and validates bundles before RPC", async () => {
  const ownerToken = await issueDeviceToken(ownerClaims);
  const ownerResponse = await handleRequest(request("/sync/recovery", {
    method: "POST",
    headers: { Authorization: `Bearer ${ownerToken}` },
    body: JSON.stringify({ events: [] }),
  }));
  assert.equal(ownerResponse.status, 403);

  const token = await issueDeviceToken(deviceClaims);
  const recoveryBundle = (id: string, extra: Record<string, unknown> = {}) => ({
    event_id: id,
    merchant_id: deviceClaims.merchant_id,
    branch_id: deviceClaims.branch_id,
    device_id: deviceClaims.device_id,
    writer_epoch: deviceClaims.writer_epoch,
    payload_hash: "hash-1",
    ...extra,
  });
  const events = [
    { id: "legacy-1", entity_type: "approval_action", payload: {} },
    {
      id: "mismatch-1",
      entity_type: "posting_bundle",
      payload: recoveryBundle("other-id"),
    },
    {
      id: "scope-1",
      entity_type: "posting_bundle",
      payload: recoveryBundle("scope-1", {
        device_id: "55555555-5555-5555-5555-555555555555",
      }),
    },
    {
      id: "recover-1",
      entity_type: "posting_bundle",
      payload: recoveryBundle("recover-1"),
    },
    {
      id: "rejected-1",
      entity_type: "posting_bundle",
      payload: recoveryBundle("rejected-1", { payload_hash: "hash-2" }),
    },
  ];
  let called = 0;
  const response = await withStubbedFetch((url, body) => {
    called++;
    assert.match(url, /\/rpc\/push_recovery_bundle$/);
    const bundle = body?.p_bundle as Record<string, unknown>;
    if (bundle?.event_id === "rejected-1") {
      return jsonBody({
        ok: false,
        error_code: "recovery_not_allowed",
        error: "active writer must use the normal posting path",
        retryable: false,
      });
    }
    return jsonBody({ ok: true, payload_hash: bundle?.payload_hash });
  }, () => handleRequest(request("/sync/recovery", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({ events }),
  })));
  assert.equal(response.status, 200);
  assert.equal(called, 2);
  const body = await response.json();
  assert.equal(body.results[0].ok, false);
  assert.equal(body.results[0].error_code, "unsupported_schema_version");
  assert.equal(body.results[1].ok, false);
  assert.equal(body.results[1].error_code, "event_id_mismatch");
  assert.equal(body.results[2].ok, false);
  assert.equal(body.results[2].error_code, "scope_mismatch");
  assert.equal(body.results[3].ok, true);
  assert.equal(body.results[3].payload_hash, "hash-1");
  assert.equal(body.results[4].ok, false);
  assert.equal(body.results[4].error_code, "recovery_not_allowed");
});

Deno.test("control delta scope reaches pull_delta with the verified branch", async () => {
  const token = await issueDeviceToken(deviceClaims);
  let rpcBody: Record<string, unknown> | null = null;
  const delta = { scope: "control", updates: [], next_cursor: "c1" };
  const response = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/pull_delta$/);
    rpcBody = body;
    return jsonBody(delta);
  }, () => handleRequest(request(
    `/sync/delta?merchant_id=${deviceClaims.merchant_id}` +
      `&branch_id=${deviceClaims.branch_id}&scope=control&after=c0`,
    { headers: { Authorization: `Bearer ${token}` } },
  )));
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), delta);
  assert.deepEqual(rpcBody, {
    p_merchant: deviceClaims.merchant_id,
    p_branch: deviceClaims.branch_id,
    p_after: "c0",
    p_scope: "control",
  });
});

Deno.test("health advertises restore_reconcile_v1 and watermark enforces device scope", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const health = await handleRequest(request("/sync/health", {
    headers: { Authorization: `Bearer ${token}` },
  }));
  assert.equal(health.status, 200);
  const healthBody = await health.json();
  assert.ok(Array.isArray(healthBody.capabilities));
  assert.ok(healthBody.capabilities.includes("restore_reconcile_v1"));

  const anon = await handleRequest(request("/sync/watermark"));
  assert.equal(anon.status, 401);

  const watermark = {
    merchant_id: deviceClaims.merchant_id,
    branch_id: deviceClaims.branch_id,
    device_id: deviceClaims.device_id,
    device_role: "writer",
    device_status: "active",
    writer_id: deviceClaims.writer_id,
    writer_epoch: deviceClaims.writer_epoch,
    writer_epoch_status: "active",
    server_last_sequence: 7,
    branch_last_sequence: 9,
    policy_version: 2,
    server_time: "2026-12-25T00:00:00Z",
  };
  const okResp = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/get_branch_watermark$/);
    assert.deepEqual(body, {
      p_merchant: deviceClaims.merchant_id,
      p_branch: deviceClaims.branch_id,
      p_device: deviceClaims.device_id,
    });
    return jsonBody(watermark);
  }, () => handleRequest(request("/sync/watermark", {
    headers: { Authorization: `Bearer ${token}` },
  })));
  assert.equal(okResp.status, 200);
  assert.deepEqual(await okResp.json(), watermark);

  const mismatch = await withStubbedFetch(
    () => jsonBody({ ...watermark, branch_id: "99999999-9999-9999-9999-999999999999" }),
    () => handleRequest(request("/sync/watermark", {
      headers: { Authorization: `Bearer ${token}` },
    })),
  );
  assert.equal(mismatch.status, 403);
});

Deno.test("admin writer replace and recovery bundle routes enforce operator auth and inputs", async () => {
  const pathReplace = `/admin/merchants/${deviceClaims.merchant_id}/devices/${deviceClaims.device_id}/replace`;
  const noAuth = await handleRequest(request(pathReplace, {
    method: "POST",
    body: JSON.stringify({}),
  }));
  assert.equal(noAuth.status, 401);

  const incomplete = await handleRequest(request(pathReplace, {
    method: "POST",
    headers: { Authorization: "Bearer contract-test-admin" },
    body: JSON.stringify({ branch_id: deviceClaims.branch_id }),
  }));
  assert.equal(incomplete.status, 400);

  const missingEmergencyReason = await handleRequest(request(pathReplace, {
    method: "POST",
    headers: { Authorization: "Bearer contract-test-admin" },
    body: JSON.stringify({
      branch_id: deviceClaims.branch_id,
      new_fingerprint: "fp-new",
      new_device_name: "Replacement",
      new_platform: "windows",
      emergency: true,
      reason: "   ",
    }),
  }));
  assert.equal(missingEmergencyReason.status, 400);

  const replaceOk = await withStubbedFetch((url, body) => {
    if (url.endsWith("/rpc/admin_get_merchant")) {
      return jsonBody({
        branches: [{
          branch: { id: deviceClaims.branch_id },
          devices: [{ id: deviceClaims.device_id }],
        }],
      });
    }
    assert.match(url, /\/rpc\/replace_branch_writer$/);
    assert.equal(body?.p_merchant, deviceClaims.merchant_id);
    assert.equal(body?.p_branch, deviceClaims.branch_id);
    assert.equal(body?.p_old_device, deviceClaims.device_id);
    assert.equal(body?.p_expected_final_sequence, 12);
    return jsonBody({ writer_epoch: 4, retired_epoch: 3 });
  }, () => handleRequest(request(pathReplace, {
    method: "POST",
    headers: { Authorization: "Bearer contract-test-admin" },
    body: JSON.stringify({
      branch_id: deviceClaims.branch_id,
      new_fingerprint: "fp-new",
      new_device_name: "Replacement",
      new_platform: "windows",
      emergency: false,
      reason: "planned swap",
      expected_final_sequence: 12,
    }),
  })));
  assert.equal(replaceOk.status, 200);
  const replaceJson = await replaceOk.json();
  assert.equal(replaceJson.data.writer_epoch, 4);

  const recoveryList = `/admin/merchants/${deviceClaims.merchant_id}/recovery-bundles?branch_id=${deviceClaims.branch_id}`;
  assert.equal((await handleRequest(request(recoveryList))).status, 401);
  const listOk = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/list_recovery_bundles$/);
    assert.deepEqual(body, {
      p_merchant: deviceClaims.merchant_id,
      p_branch: deviceClaims.branch_id,
    });
    return jsonBody([{ event_id: "ev-1", imported: false }]);
  }, () => handleRequest(request(recoveryList, {
    headers: { Authorization: "Bearer contract-test-admin" },
  })));
  assert.equal(listOk.status, 200);

  const importPath = `/admin/merchants/${deviceClaims.merchant_id}/recovery-bundles/ev-1/import`;
  assert.equal((await handleRequest(request(importPath, {
    method: "POST",
    headers: { Authorization: "Bearer contract-test-admin" },
    body: JSON.stringify({ branch_id: deviceClaims.branch_id, reason: "" }),
  }))).status, 400);

  const importOk = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/import_recovery_bundle$/);
    assert.equal(body?.p_recovery_event_id, "ev-1");
    assert.equal(body?.p_reason, "approved compensating entry");
    return jsonBody({ ok: true, recovery_event_id: "ev-1", compensating_event_id: "cmp-1" });
  }, () => handleRequest(request(importPath, {
    method: "POST",
    headers: { Authorization: "Bearer contract-test-admin" },
    body: JSON.stringify({
      branch_id: deviceClaims.branch_id,
      reason: "approved compensating entry",
    }),
  })));
  assert.equal(importOk.status, 200);
});

Deno.test("owner decision inbox and pulse enforce writer vs owner vs admin boundaries", async () => {
  const writerToken = await issueDeviceToken(deviceClaims);
  const ownerToken = await issueDeviceToken({
    merchant_id: deviceClaims.merchant_id,
    branch_id: deviceClaims.branch_id,
    device_id: "88888888-8888-8888-8888-888888888888",
    role: "owner",
    writer_id: null,
    writer_epoch: 0,
  });

  // Owner cannot create or consume decision requests; writer cannot call /owner/*.
  assert.equal((await handleRequest(request("/sync/decisions", {
    method: "POST",
    headers: { Authorization: `Bearer ${ownerToken}` },
    body: JSON.stringify({ requested_by: "u1", action_type: "discount" }),
  }))).status, 403);
  assert.equal((await handleRequest(request("/sync/decisions/req-1/consume", {
    method: "POST",
    headers: { Authorization: `Bearer ${ownerToken}` },
    body: JSON.stringify({ transaction_id: "tx-1", payload_hash: "h1", policy_version: "1" }),
  }))).status, 403);
  assert.equal((await handleRequest(request("/owner/decisions", {
    headers: { Authorization: `Bearer ${writerToken}` },
  }))).status, 403);
  assert.equal((await handleRequest(request("/owner/decisions/req-1/resolve", {
    method: "POST",
    headers: { Authorization: `Bearer ${writerToken}` },
    body: JSON.stringify({ decision: "approved", reviewer_id: "owner-1" }),
  }))).status, 403);
  assert.equal((await handleRequest(request("/owner/pulse", {
    headers: { Authorization: `Bearer ${writerToken}` },
  }))).status, 403);

  // Admin shared token cannot impersonate a device on /sync/* or /owner/*.
  assert.equal((await handleRequest(request("/owner/pulse", {
    headers: { Authorization: "Bearer contract-test-admin" },
  }))).status, 401);
  assert.equal((await handleRequest(request("/sync/decisions", {
    method: "POST",
    headers: { Authorization: "Bearer contract-test-admin" },
    body: JSON.stringify({}),
  }))).status, 401);

  // Happy path: writer creates decision.
  const createResp = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/create_decision_request$/);
    assert.equal(body?.p_merchant, deviceClaims.merchant_id);
    assert.equal(body?.p_branch, deviceClaims.branch_id);
    assert.equal(body?.p_device, deviceClaims.device_id);
    return jsonBody({ id: "req-1", status: "pending" });
  }, () => handleRequest(request("/sync/decisions", {
    method: "POST",
    headers: { Authorization: `Bearer ${writerToken}` },
    body: JSON.stringify({
      requested_by: "cashier-1",
      action_type: "discount",
      transaction_id: "tx-1",
      payload_hash: "hash-1",
      policy_version: "1",
    }),
  })));
  assert.equal(createResp.status, 201);

  // Owner lists, resolves, and checks pulse.
  const listResp = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/list_decisions$/);
    assert.equal(body?.p_owner_device, "88888888-8888-8888-8888-888888888888");
    return jsonBody([{ id: "req-1", status: "pending" }]);
  }, () => handleRequest(request("/owner/decisions", {
    headers: { Authorization: `Bearer ${ownerToken}` },
  })));
  assert.equal(listResp.status, 200);

  // Rejection requires reason; emergency override requires reason.
  assert.equal((await handleRequest(request("/owner/decisions/req-1/resolve", {
    method: "POST",
    headers: { Authorization: `Bearer ${ownerToken}` },
    body: JSON.stringify({ decision: "rejected", reviewer_id: "owner-1", note: "  " }),
  }))).status, 400);
  assert.equal((await handleRequest(request("/owner/decisions/req-1/resolve", {
    method: "POST",
    headers: { Authorization: `Bearer ${ownerToken}` },
    body: JSON.stringify({
      decision: "approved",
      reviewer_id: "owner-1",
      emergency_override: true,
      note: "",
    }),
  }))).status, 400);

  const resolveResp = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/resolve_decision_v2$/);
    assert.equal(body?.p_decision, "approved");
    assert.equal(body?.p_emergency_override, true);
    return jsonBody({ id: "req-1", status: "approved", emergency_override: true });
  }, () => handleRequest(request("/owner/decisions/req-1/resolve", {
    method: "POST",
    headers: { Authorization: `Bearer ${ownerToken}` },
    body: JSON.stringify({
      decision: "approved",
      reviewer_id: "owner-1",
      emergency_override: true,
      note: "urgent customer",
    }),
  })));
  assert.equal(resolveResp.status, 200);

  // Writer consumes approved decision once.
  const consumeResp = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/consume_decision$/);
    assert.equal(body?.p_request_id, "req-1");
    assert.equal(body?.p_payload_hash, "hash-1");
    return jsonBody({ id: "req-1", status: "consumed" });
  }, () => handleRequest(request("/sync/decisions/req-1/consume", {
    method: "POST",
    headers: { Authorization: `Bearer ${writerToken}` },
    body: JSON.stringify({
      transaction_id: "tx-1",
      payload_hash: "hash-1",
      policy_version: "1",
    }),
  })));
  assert.equal(consumeResp.status, 200);

  const pulseResp = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/get_pulse_summary$/);
    assert.equal(body?.p_merchant, deviceClaims.merchant_id);
    return jsonBody({
      merchant_id: deviceClaims.merchant_id,
      server_time: "2026-12-25T00:00:00Z",
      branches: [],
    });
  }, () => handleRequest(request("/owner/pulse", {
    headers: { Authorization: `Bearer ${ownerToken}` },
  })));
  assert.equal(pulseResp.status, 200);
});

Deno.test("admin control plane v2 enforces production auth, AAL2 MFA, and 5-role RBAC", async () => {
  const prevEnv = Deno.env.get("ENVIRONMENT");
  const prevDev = Deno.env.get("ADMIN_ALLOW_DEV_SHARED_TOKEN");
  const prevAal = Deno.env.get("ADMIN_ALLOW_AAL1_DEV");
  Deno.env.set("ENVIRONMENT", "production");
  Deno.env.delete("ADMIN_ALLOW_DEV_SHARED_TOKEN");
  Deno.env.delete("ADMIN_ALLOW_AAL1_DEV");

  try {
    // Shared dev bearer token MUST be rejected in production.
    const sharedResp = await withStubbedFetch(
      () => new Response("invalid", { status: 401 }),
      () => handleRequest(request("/admin/me", {
        headers: { Authorization: "Bearer contract-test-admin" },
      })),
    );
    assert.equal(sharedResp.status, 401);

    // Fake AAL1 JWT resolves as active operator -> rejected 403 for missing AAL2.
    const aal1Jwt = `hdr.${btoa(JSON.stringify({ aal: "aal1" })).replace(/=/g, "")}.sig`;
    const aal1Resp = await withStubbedFetch((url) => {
      if (url.includes("/auth/v1/user")) {
        return jsonBody({ id: "op-1", email: "op1@mbos.test" });
      }
      if (url.endsWith("/rpc/resolve_operator")) {
        return jsonBody({ user_id: "op-1", email: "op1@mbos.test", role: "super_admin", is_active: true });
      }
      throw new Error("unexpected url " + url);
    }, () => handleRequest(request("/admin/me", {
      headers: { Authorization: `Bearer ${aal1Jwt}` },
    })));
    assert.equal(aal1Resp.status, 403);

    // read_only_admin with AAL2 may read KPIs but is denied billing mutations.
    const aal2Jwt = `hdr.${btoa(JSON.stringify({ aal: "aal2" })).replace(/=/g, "")}.sig`;
    const denyWrite = await withStubbedFetch((url) => {
      if (url.includes("/auth/v1/user")) return jsonBody({ id: "ro-1", email: "ro@mbos.test" });
      if (url.endsWith("/rpc/resolve_operator")) {
        return jsonBody({ user_id: "ro-1", email: "ro@mbos.test", role: "read_only_admin", is_active: true });
      }
      throw new Error("unexpected url " + url);
    }, () => handleRequest(request(`/admin/merchants/${deviceClaims.merchant_id}/payments`, {
      method: "POST",
      headers: { Authorization: `Bearer ${aal2Jwt}` },
      body: JSON.stringify({ amount_minor: 5000, method: "cash", period_days: 30 }),
    })));
    assert.equal(denyWrite.status, 403);
  } finally {
    if (prevEnv !== undefined) Deno.env.set("ENVIRONMENT", prevEnv);
    else Deno.env.delete("ENVIRONMENT");
    if (prevDev !== undefined) Deno.env.set("ADMIN_ALLOW_DEV_SHARED_TOKEN", prevDev);
    if (prevAal !== undefined) Deno.env.set("ADMIN_ALLOW_AAL1_DEV", prevAal);
  }
});

Deno.test("device sync messages, sanitized errors, feature flags, and telemetry reject PII", async () => {
  const writerToken = await issueDeviceToken(deviceClaims);
  const flagResp = await withStubbedFetch((url) => {
    assert.match(url, /\/rpc\/resolve_feature_flags$/);
    return jsonBody({ new_pos: true });
  }, () => handleRequest(request("/sync/feature-flags", {
    headers: { Authorization: `Bearer ${writerToken}` },
  })));
  assert.equal(flagResp.status, 200);

  const piiTel = await handleRequest(request("/sync/telemetry", {
    method: "POST",
    headers: { Authorization: `Bearer ${writerToken}` },
    body: JSON.stringify({
      event_id: "11111111-1111-1111-1111-111111111111",
      event_name: "sale_completed",
      metadata: { phone: "01012345678" },
    }),
  }));
  assert.equal(piiTel.status, 400);

  const errResp = await withStubbedFetch((url, body) => {
    assert.match(url, /\/rpc\/report_error$/);
    assert.ok(!String(body?.p_message_sanitized).includes("01012345678"));
    return jsonBody({ id: "err-1", occurrence_count: 1 });
  }, () => handleRequest(request("/sync/errors", {
    method: "POST",
    headers: { Authorization: `Bearer ${writerToken}` },
    body: JSON.stringify({
      fingerprint_hash: "fp-1",
      app_version: "1.0.0",
      platform: "windows",
      message: "Crash on phone 01012345678",
    }),
  })));
  assert.equal(errResp.status, 200);
});
