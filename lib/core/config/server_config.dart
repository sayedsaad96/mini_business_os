/// Base URL of the production backend, injected at build time.
///
/// Empty in demo builds and in every environment that has not been provisioned
/// with a server, keeping the cloud boundary optional by construction.
const serverBaseUrl = String.fromEnvironment('MBOS_SERVER_URL');

bool get isServerConfigured => serverBaseUrl.isNotEmpty;
