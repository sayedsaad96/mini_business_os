-- PostgREST needs schema USAGE in addition to EXECUTE on each RPC.
-- Only the gateway may call the owner RPCs. No direct table grants.
revoke all on schema owner from public, anon, authenticated;
grant usage on schema owner to service_role;
