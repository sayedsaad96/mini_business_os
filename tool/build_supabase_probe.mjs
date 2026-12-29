// Offline generator for an empty, dedicated MiniBusiness database.
// All DDL, pgTAP and synthetic postings are enclosed in one rolled-back transaction.
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import assert from "node:assert/strict";
const files = (dir) =>
  readdirSync("supabase/" + dir).filter((f) => f.endsWith(".sql")).sort();
function read(dir, file) {
  const sql = readFileSync("supabase/" + dir + "/" + file, "utf8").replaceAll(
    "\r",
    "",
  );
  assert(
    !/^\s*(commit\b|end transaction\b|prepare transaction\b|\\)/im.test(sql),
    file,
  );
  return sql;
}
const migrations = files("migrations");
assert.equal(migrations.at(-1), "0014_gateway_owner_access.sql");
const tests = files("tests");
const upgrade = process.argv.includes("--upgrade");
const out = [`begin;
set local lock_timeout='2s';
set local statement_timeout='40s';
set local search_path=public,extensions;
do $$ begin
  if exists (select from pg_tables where schemaname in ('public','sync','owner','private','admin'))
    or exists (select from pg_namespace where nspname in ('sync','owner','private','admin'))
  then raise exception 'Expected a blank application database'; end if;
end $$;
create extension if not exists pgtap with schema extensions;`];
const split = migrations.findIndex((f) => f.startsWith("0013_"));
assert(split > 0);
for (const m of migrations.slice(0, split)) out.push(read("migrations", m));
if (upgrade) {
  const fixture = read("tests", tests.find((f) => f.startsWith("0006_")));
  const start = fixture.indexOf("insert into public.merchants");
  const end = fixture.indexOf("-- Seed an open shift");
  assert(start > 0 && end > start);
  out.push(
    fixture.slice(start, end).replaceAll("31111111-", "d1111111-")
      .replaceAll("41111111-", "e1111111-").replaceAll("MER-A4-", "MER-UP-")
      .replaceAll("fp-a4-", "fp-up-"),
  );
  out.push(
    `create function pg_temp.test_sale(i integer) returns jsonb language sql as $$
    select pg_temp.seal(pg_temp.make_bundle(md5('offline-sale-'||i)::uuid,'upgrade-sale-'||i,
      'd1111111-1111-1111-1111-111111111116','d1111111-1111-1111-1111-111111111112',1,i)
      ||jsonb_build_object('request_hash',md5('request-'||i)));
    $$;
    do $$ begin
      if (sync.push_bundle(pg_temp.test_sale(1))->>'ok') is distinct from 'true' then
        raise exception 'Initial posting failed'; end if;
    end $$;`,
  );
}
for (const m of migrations.slice(split)) out.push(read("migrations", m));
if (upgrade) {
  out.push(`set local role service_role;
do $$
declare m uuid:='d1111111-1111-1111-1111-111111111111';
  b uuid:='d1111111-1111-1111-1111-111111111112';
  d uuid:='d1111111-1111-1111-1111-111111111116';
  r jsonb; p jsonb; q jsonb; w jsonb;
begin
  r:=sync.push_bundle(pg_temp.test_sale(1));
  if (r->>'duplicate') is distinct from 'true' then raise exception 'Lost ACK duplicate'; end if;
  for i in 2..201 loop
    r:=sync.push_bundle(pg_temp.test_sale(i));
    if (r->>'ok') is distinct from 'true' then raise exception 'Failed at %',i; end if;
  end loop;
  w:=sync.get_branch_watermark(m,b,d);
  p:=sync.pull_delta(m,b,null,'posting');
  q:=sync.pull_delta(m,b,p->>'next_cursor','posting');
  if (w->>'server_last_sequence') is distinct from '201'
     or (w->>'branch_last_sequence') is distinct from '201'
     or jsonb_array_length(p->'updates') is distinct from 200
     or jsonb_array_length(q->'updates') is distinct from 1
     or (q#>>'{updates,0,id}') is distinct from (w->>'branch_last_event_id')
     or (p#>>'{updates,0,data,request_hash}') is distinct from md5('request-1')
     or (p#>>'{updates,0,data,payload_hash}') is distinct from (pg_temp.test_sale(1)->>'payload_hash')
     or (sync.pull_delta(m,b,p->>'next_cursor','posting')->'updates') is distinct from (q->'updates')
     or (sync.pull_delta(m,b,q->>'next_cursor','posting')->'updates') is distinct from '[]'::jsonb
     or (select count(distinct x->>'id') from jsonb_array_elements((p->'updates')||(q->'updates')) x) <> 201
  then raise exception 'Pagination, hashes or watermark mismatch'; end if;
end $$;
reset role;
drop function pg_temp.test_sale(integer);
drop function pg_temp.make_bundle(uuid,text,uuid,uuid,integer,bigint,text,jsonb);
drop function pg_temp.seal(jsonb);`);
}
let count = 0;
for (const f of tests) {
  const src = read("tests", f);
  const plan = Number(src.match(/^select plan\((\d+)\);/m)?.[1]);
  assert(
    plan && src.match(/^begin;/gm)?.length === 1 &&
      src.match(/^rollback;/gm)?.length === 1 &&
      src.trim().endsWith("rollback;"),
  );
  assert.equal(src.match(/^select \* from finish\(\);/gm)?.length, 1);
  count += plan;
  out.push(
    src.replace(/^begin;/m, "savepoint check_file;")
      .replace(
        "select * from finish();",
        `do $probe$ declare msg text; begin
      select string_agg(t,E'\\n') into msg from finish() t;
      if coalesce(msg,'') <> '' then raise exception '${f} %',msg; end if;
    end $probe$;`,
      ).replace(
        /^rollback;/m,
        "rollback to savepoint check_file; release savepoint check_file;",
      ),
  );
}
out.push(
  `select '${
    upgrade ? "upgrade-201" : "clean"
  }' as scenario, ${tests.length} as suites,
  ${count} as planned, pgtap_version() as tap, (select count(*) from sync.bundles) as fixture_count;
rollback;`,
);
mkdirSync("build", { recursive: true });
writeFileSync("build/supabase-probe.sql", out.join("\n"));
