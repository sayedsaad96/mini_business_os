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
  writer_id: "44444444-4444-4444-4444-444444444444",
  writer_epoch: 3,
};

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

Deno.test("device tokens round-trip their merchant/branch/device/epoch binding", async () => {
  const token = await issueDeviceToken(deviceClaims);
  const claims = await verifyDeviceToken(token);
  assert.equal(claims.merchant_id, deviceClaims.merchant_id);
  assert.equal(claims.branch_id, deviceClaims.branch_id);
  assert.equal(claims.device_id, deviceClaims.device_id);
  assert.equal(claims.writer_id, deviceClaims.writer_id);
  assert.equal(claims.writer_epoch, deviceClaims.writer_epoch);
  assert.ok(claims.exp > Math.floor(Date.now() / 1000));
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
  const keyPair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  ) as CryptoKeyPair;
  const pkcs8 = new Uint8Array(
    await crypto.subtle.exportKey("pkcs8", keyPair.privateKey),
  );
  Deno.env.set(
    "LICENCE_SIGNING_KEY_PKCS8_B64",
    btoa(String.fromCharCode(...pkcs8)),
  );

  const { token, claims } = await signLicence({
    ...deviceClaims,
    subscription_status: "active",
    valid_until: "2027-01-01T00:00:00Z",
    offline_grace_until: "2027-01-08T00:00:00Z",
    issued_at: "2026-12-12T00:00:00Z",
  });
  const [payloadSegment, signatureSegment] = token.split(".");
  const payload = new TextDecoder().decode(base64UrlToBytes(payloadSegment));
  const valid = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    keyPair.publicKey,
    base64UrlToBytes(signatureSegment),
    new TextEncoder().encode(payload),
  );
  assert.ok(valid);
  assert.equal(JSON.parse(payload).writer_epoch, deviceClaims.writer_epoch);
  assert.equal(claims.device_id, deviceClaims.device_id);
});
