// From the repository root, install the two pinned dependencies in build/sql-audit.
// This test never connects to a network database or reads deployment secrets.
import { createRequire } from "node:module";
import { readdirSync, readFileSync } from "node:fs";
import assert from "node:assert/strict";
const local = createRequire(
  new URL("../build/sql-audit/package.json", import.meta.url),
);
const { PGlite } = local("@electric-sql/pglite");
const { pgcrypto } = local("@electric-sql/pglite/contrib/pgcrypto");
const { pgtap } = local("@electric-sql/pglite-pgtap");
const sql = (path) => readFileSync("supabase/" + path, "utf8");
const files = (dir) =>
  readdirSync("supabase/" + dir).filter((f) => f.endsWith(".sql")).sort();
const migrations = files("migrations");
const tests = files("tests");

for (const upgrade of [false, true]) {
  const db = new PGlite({ extensions: { pgcrypto, pgtap } });
  try {
    await db.exec(
      `create role anon; create role authenticated; create role service_role;
      create schema extensions; create extension pgcrypto with schema extensions;
      create extension pgtap with schema extensions; set search_path=public,extensions;
      grant usage on schema extensions to anon,authenticated,service_role;
      alter default privileges in schema public grant select on tables to authenticated,anon;`,
    );
    const head = migrations.at(-1);
    console.log(
      upgrade ? "upgrade to " + head : "clean install",
      (await db.query("select pgtap_version()")).rows,
    );
    const split = migrations.findIndex((f) => f.startsWith("0013_"));
    assert(split > 0);
    for (const f of migrations.slice(0, split)) {
      await db.exec(sql("migrations/" + f));
    }
    const fixture = sql("tests/0006_writer_replacement_and_recovery.test.sql");
    const scope =
      "'d1111111-1111-1111-1111-111111111111','d1111111-1111-1111-1111-111111111112'";
    const device = "'d1111111-1111-1111-1111-111111111116'";
    const event = "d1111111-1111-1111-1111-111111111201";
    const push =
      `select sync.push_bundle(pg_temp.make_bundle('${event}', 'upgrade-sale',
      ${device}, 'd1111111-1111-1111-1111-111111111112', 1, 1)) as result`;
    const one = async (query) => (await db.query(query)).rows[0].result;
    const mark = () =>
      one(`select sync.get_branch_watermark(${scope},${device}) as result`);
    if (upgrade) {
      const start = fixture.indexOf("insert into public.merchants");
      const stop = fixture.indexOf("-- Seed an open shift");
      assert(start >= 0 && stop > start);
      await db.exec(
        fixture.slice(start, stop).replaceAll("31111111-", "d1111111-")
          .replaceAll("41111111-", "e1111111-").replaceAll("MER-A4-", "MER-UP-")
          .replaceAll("fp-a4-", "fp-up-"),
      );
      assert.equal((await one(push)).ok, true);
      assert.equal((await mark()).branch_last_event_id, event);
    }
    for (const f of migrations.slice(split)) {
      await db.exec(sql("migrations/" + f));
    }
    if (upgrade) {
      assert.equal((await one(push)).ok, true);
      const wm = await mark();
      assert.equal(wm.branch_last_event_id, event);
      assert.equal(wm.server_last_sequence, 1);
      const delta = await one(
        `select sync.pull_delta(${scope},null,'posting') as result`,
      );
      assert.equal(delta.updates.length, 1);
      assert(JSON.stringify(delta.updates[0]).includes(event));
      await db.exec(
        `drop function pg_temp.make_bundle(uuid,text,uuid,uuid,integer,bigint,text,jsonb);
        drop function pg_temp.seal(jsonb);`,
      );
      console.log(
        "Pre-upgrade event survived duplicate retry and initial restore pull",
      );
    }
    let total = 0;
    for (const f of tests) {
      const out = await db.exec(sql("tests/" + f));
      const lines = out.flatMap((x) => x.rows).flatMap((r) => Object.values(r))
        .filter((s) => typeof s === "string");
      const plan = lines.find((s) => /^1\.\.\d+$/.test(s));
      const ok = lines.filter((s) => /^ok \d+/.test(s));
      assert(
        plan && ok.length === Number(plan.slice(3)) &&
          !lines.some((s) => /^not ok|^Bail out!/m.test(s)),
        f + " " + lines.filter((s) => !s.startsWith("ok ")).join("\n"),
      );
      total += ok.length;
      console.log(f, ok.length);
    }
    console.log("PASS", total);
  } catch (e) {
    console.error(e.message, e.where ?? "", e.position ?? "");
    process.exitCode = 1;
  } finally {
    await db.close();
  }
}
