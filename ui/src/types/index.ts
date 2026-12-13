/**
 * TypeScript mirrors of the gateway's YAML configuration contract.
 *
 * These shapes match, field for field, the serde structs the Rust side
 * deserializes from `config/gateway.yaml` and serves over the Admin API,
 * so objects can round-trip between the editor and the gateway unchanged.
 *
 * @module types
 */

/**
 * A routing rule binding a request matcher to a named policy.
 *
 * @remarks
 * Served and persisted by the CRUD handlers in src/admin/routes.rs.
 */
export interface Route {
  /** Unique route name, used as the identifier in Admin API paths. */
  name: string;
  /** Conditions an incoming request must satisfy for this route to apply. */
  match: MatchRule;
  /** Name of the {@link Policy} executed for requests matching this route. */
  policy: string;
}

/**
 * Request-matching criteria for a route; omitted fields match anything.
 */
export interface MatchRule {
  /** Path pattern to match (supports trailing wildcards, e.g. `/api/*`). */
  path?: string;
  /** HTTP methods accepted by the route (e.g. `["GET", "POST"]`). */
  methods?: string[];
  /** Header name/value pairs that must all be present on the request. */
  headers?: Record<string, string>;
  /**
   * Legacy single Host pattern; merged with {@link hosts} at match time.
   * The UI reads it but always writes `hosts`.
   */
  host?: string;
  /**
   * Host patterns the request host (port ignored) must match one of: the
   * HTTP/2 `:authority` pseudo-header or the host of an absolute-form
   * request target when the request has one, otherwise the `Host` header.
   * An exact hostname or a one-label wildcard such as `*.example.com`.
   */
  hosts?: string[];
}

/**
 * A node-graph policy: the request/response pipeline the gateway executes
 * for a matched route.
 *
 * @remarks
 * Compiled into a CompiledGraph and executed with success/error port
 * routing by src/graph/engine.rs.
 */
export interface Policy {
  /** Unique policy name, referenced by {@link Route.policy}. */
  name: string;
  /** Optional id of the node the engine jumps to on unrouted errors. */
  error_handler?: string;
  /** Plugin instances making up the graph. */
  nodes: PolicyNode[];
  /** Directed connections between node ports. */
  edges: PolicyEdge[];
}

/**
 * A single plugin instance within a policy graph.
 */
export interface PolicyNode {
  /** Graph-unique node id, referenced by edge endpoints. */
  id: string;
  /** Plugin type name (e.g. `upstream`, `rate-limit`, `script`). */
  type: string;
  /** Plugin-specific configuration; its shape is described per type by the pluginConfig schema registry. */
  config: Record<string, unknown>;
  /** Optional name of a shared plugin config to inherit from (local keys win). */
  config_ref?: string;
  /** Canvas coordinates for the editor; ignored by the gateway engine. */
  position?: { x: number; y: number };
}

/**
 * A directed edge between two node ports.
 *
 * Endpoints use the `node_id.port` format (e.g. `from: rewrite.success`,
 * `to: client.in`); valid ports are `out`, `success`, `error`, and `in`.
 *
 * @remarks
 * Parsed on the Rust side by parse_edge_endpoint in src/graph/engine.rs.
 */
export interface PolicyEdge {
  /** Source endpoint, `node_id.port` (typically an `out`/`success`/`error` port). */
  from: string;
  /** Destination endpoint, `node_id.port` (typically an `in` port). */
  to: string;
}

/**
 * A reusable named subgraph with a fixed input/output/error boundary,
 * usable in any policy as a single node of type `supernode`.
 *
 * @remarks
 * Served and persisted by the CRUD handlers in src/admin/supernodes.rs;
 * inlined into policies at compile time by src/graph/expand.rs.
 */
export interface Supernode {
  /** Unique supernode name, referenced from policy nodes' `config.name`. */
  name: string;
  /** Optional human-readable description shown in the library. */
  description?: string;
  /** Inner plugin nodes plus the `input`/`output`/`error` boundary nodes. */
  nodes: PolicyNode[];
  /** Directed connections; boundary edges use `input.out` / `output.in` / `error.in`. */
  edges: PolicyEdge[];
}

/**
 * A named, typed shared plugin configuration, referenced by plugin nodes
 * via {@link PolicyNode.config_ref}; resolved at compile time by the gateway.
 *
 * @remarks
 * Served and persisted by the CRUD handlers in src/admin/plugin_configs.rs.
 */
export interface PluginConfigDef {
  /** Unique name, referenced by `config_ref`. */
  name: string;
  /** Plugin type this config is for; only nodes of the same type may reference it. */
  type: string;
  /** Optional human-readable description shown in the library. */
  description?: string;
  /** The shared plugin configuration (same shape as a node's `config`). */
  config: Record<string, unknown>;
}

/**
 * A named shared store: a redis/valkey connection referenced by plugin
 * config (`store` / `session_store`).
 *
 * @remarks
 * Mirrors src/config/gateway.rs::StoreConfig (YAML key `type` ↔ `store_type`);
 * served raw — `${ENV}` placeholders are never resolved by the Admin API.
 */
export interface StoreConfig {
  /** Unique name, referenced by plugin config. */
  name: string;
  /** Backend type: `redis` or `valkey` (aliases for the same RESP backend). */
  type: string;
  /** Optional human-readable description shown in the sidebar. */
  description?: string;
  /** Connection URL (`redis://` or `rediss://`); may hold `${ENV}` placeholders. */
  url: string;
  /** Optional password; overrides any password embedded in the URL. */
  password?: string;
  /** Namespace prefix for every key this store writes (server default `fb`). */
  key_prefix: string;
  /** Reserved for HA topologies; v1 accepts only `standalone`. */
  topology?: string;
  /** Reserved for HA topologies; rejected in v1. */
  urls?: string[];
  /** Connect/response timeout in milliseconds (server default 2000). */
  connect_timeout_ms: number;
  connect_budget_ms: number;
  /** Optional TLS options for `rediss://`. */
  tls?: StoreTlsConfig;
}

/**
 * TLS options for a `rediss://` store.
 *
 * @remarks Mirrors src/config/gateway.rs::StoreTlsConfig.
 */
export interface StoreTlsConfig {
  /** PEM CA bundle path for a private CA. */
  ca_cert_path?: string;
}

/**
 * Metadata envelope for one server-side session (payloads never leave the store).
 *
 * @remarks Mirrors src/sessions/mod.rs::SessionMeta; served by src/admin/sessions.rs.
 */
export interface SessionMeta {
  /** The session id (the value in the browser's cookie). */
  id: string;
  /** Authenticated subject; may be empty (opaque token with no claims). */
  subject: string;
  /** Plugin type that established the session. */
  plugin: string;
  /** Policy name the session was established under. */
  policy: string;
  /** Route name the session was established under. */
  route: string;
  /** Unix seconds. */
  created_at: number;
  /** Unix seconds. */
  expires_at: number;
}

/**
 * One page of session metadata.
 *
 * @remarks Mirrors src/sessions/mod.rs::SessionPage (cursor = Redis SCAN cursor).
 */
export interface SessionPage {
  /** The page's sessions. */
  sessions: SessionMeta[];
  /** Opaque cursor for the next page; null when exhausted. */
  next_cursor: string | null;
}

/**
 * Result of a store connectivity check.
 *
 * @remarks Inline JSON from src/admin/stores.rs::ping_store.
 */
export interface StorePing {
  /** Always `ok` on success. */
  status: string;
  /** Round-trip latency in milliseconds. */
  latency_ms: number;
  /** Server version (redis_version / valkey_version). */
  version: string;
}

/**
 * One declared output port on a plugin type.
 *
 * @remarks
 * Mirrors `src/plugins/ports.rs::PortDecl` field for field. `kind` drives
 * both graph-compiler validation (`success`/`outcome` ports must be wired;
 * `error` is optional) and the editor's handle color.
 */
export interface PortDecl {
  /** Port name, serialized as the `node_id.port` edge endpoint (e.g. `denied`, `success`). */
  name: string;
  /** Port flavor: `success` (normal completion), `outcome` (an alternate named exit,
   * mandatory wiring like `success`), or `error` (failure, optional wiring). */
  kind: 'success' | 'outcome' | 'error';
  /** One-line human-readable explanation, shown as the handle's tooltip. */
  description: string;
}

/**
 * A plugin type's full port declaration.
 *
 * @remarks
 * Mirrors `src/plugins/ports.rs::PortSpec` field for field.
 */
export interface PortSpec {
  /** Description of the single `in` port; `null` = the node has no input (only `listener`). */
  input: string | null;
  /** Declared output ports, in display order. */
  outputs: PortDecl[];
}

/**
 * A plugin type available on the gateway, as listed by `GET /api/plugins`.
 *
 * @remarks
 * The catalog is served by list_plugin_types in src/admin/policies.rs and
 * backed by the plugin factory in src/plugins/mod.rs.
 */
export interface PluginType {
  /** Plugin type name, matching {@link PolicyNode.type}. */
  type: string;
  /** Human-readable one-line description. */
  description: string;
  /** Declared input/output ports, resolved from src/plugins/ports.rs. */
  ports: PortSpec;
}

/**
 * A scripted-plugin source file discovered on the gateway host,
 * as listed by `GET /api/scripts`.
 */
export interface ScriptFile {
  /** Display name of the script. */
  name: string;
  /** Path of the script file on the gateway host. */
  file: string;
  /** Scripting runtime the file targets (e.g. `lua`). */
  runtime: string;
}

/**
 * Gateway summary returned by `GET /api/status`.
 */
export interface GatewayStatus {
  /** Gateway build version. */
  version: string;
  /** Number of configured routes. */
  routes: number;
  /** Number of configured policies. */
  policies: number;
  /** True while the admin API still uses the shipped admin/admin credentials. */
  default_credentials?: boolean;
}

/**
 * Effective debug settings, from `GET /api/debug/config`.
 *
 * This endpoint answers even when debug mode is off, so the UI can explain
 * *why* the Debug panel is unavailable instead of failing silently.
 */
export interface DebugConfig {
  enabled: boolean;
  sandbox: boolean;
  trigger_header: string;
  trace_all: boolean;
  capture_bodies: boolean;
  max_traces: number;
  max_steps: number;
  max_body_bytes: number;
  traces_stored: number;
}

/** A captured request or response body (text present only when enabled). */
export interface BodyCapture {
  len: number;
  text?: string;
  truncated?: boolean;
  unchanged?: boolean;
  /** True when the body is not valid UTF-8 (image, blob, …); `text` is omitted. */
  binary?: boolean;
  /**
   * True when the response body was streamed to the client unbuffered
   * instead of being captured here — the stream itself is never read to
   * produce a trace snapshot, since the client is its only legitimate
   * consumer. `len`/`text`/`truncated`/`binary` are all left at their
   * defaults in this case, so a streamed response otherwise looks like an
   * empty 0-byte body with no explanation.
   */
  streamed?: boolean;
}

/**
 * One row of the context-variable catalog served by `GET /api/vars`.
 *
 * @remarks
 * Mirrors `src/vars/catalog.rs::VarEntry` field for field. `kind: 'static'`
 * entries are fixed names (`uri`, `status`, ...); `kind: 'family'` entries
 * are `prefix_*` patterns (`http_*`, `arg_*`, ...) whose members are only
 * known once a trace is available, in which case `family_source` names the
 * context collection (`request_headers`, `query_params`, ...) that supplies
 * the live members.
 */
export interface VarEntry {
  /** Variable name, e.g. `uri`, or a `prefix_*` pattern for families. */
  name: string;
  /** Whether this is a single fixed name or a `prefix_*` family. */
  kind: 'static' | 'family';
  /** For families, the context collection that populates live members. */
  family_source?: string;
  /** One-line human-readable explanation. */
  description: string;
  /** Example `$var` usage shown in the UI. */
  example: string;
  /**
   * Universal-template namespace spelling (e.g. `request.method`), or `""`
   * when this entry has no direct `{{...}}` equivalent (e.g. `protocol`,
   * `query_string`, `post_arg_*`) — those remain legacy-`$`-only and are
   * skipped when building path-keyed suggestions.
   */
  path: string;
}

/** Redacted point-in-time view of the gateway Context. */
export interface ContextSnapshot {
  request: {
    method: string;
    path: string;
    host: string;
    scheme: string;
    headers: Record<string, string[]>;
    query_params: Record<string, string[]>;
    body: BodyCapture;
  };
  response: {
    status_code: number;
    headers: Record<string, string[]>;
    body: BodyCapture;
  };
  message: Record<string, unknown>;
  errors: { node_id: string; code: string; message: string }[];
}

/** One field-level difference between two consecutive steps. */
export interface Change {
  path: string;
  kind: 'added' | 'removed' | 'modified';
  before?: string;
  after?: string;
}

/** Which edge the engine followed after a node. */
export type EdgeKind =
  | 'success'
  | 'outcome'
  | 'error'
  | 'catch_all'
  | 'terminal'
  | 'end_of_chain'
  | 'unhandled'
  | 'node_not_found';

/** One node execution within a trace. */
export interface NodeStep {
  index: number;
  node_id: string;
  node_type: string;
  outcome: { kind: 'success' } | { kind: 'error'; code: string; message: string };
  duration_us: number;
  edge: EdgeKind;
  /** Set when `edge` is `outcome` — the named port the step left on (e.g. `denied`). */
  port?: string;
  next_node_id?: string;
  after: ContextSnapshot;
  /** Computed server-side when a trace is fetched. */
  changes: Change[];
}

/** Row shape from `GET /api/debug/traces`. */
/**
 * What the trace ring buffer holds and what it has discarded.
 *
 * Returned with every listing so an empty result is readable: a filter that
 * matched nothing and a match that aged out are otherwise identical.
 */
export interface TraceRetention {
  max_traces: number;
  retained: number;
  evicted: number;
  /** `seq` of the oldest trace still held; anything older is gone. */
  oldest_seq: number | null;
  truncated: boolean;
}

export interface TraceSummary {
  id: string;
  seq: number;
  source: 'request' | 'sandbox';
  started_ms: number;
  route?: string;
  policy: string;
  method: string;
  path: string;
  status: number;
  duration_us: number;
  step_count: number;
  error_count: number;
  captured_bodies: boolean;
}

/** Full trace from `GET /api/debug/traces/{id}` (and inside a sandbox result). */
export interface TraceDetail extends TraceSummary {
  initial: ContextSnapshot;
  steps: NodeStep[];
  notes: string[];
}

/** Result of `POST /api/debug/sandbox`. */
export interface SandboxResult {
  mode: 'nodes' | 'policy';
  policy: string;
  warning: string;
  stored_trace_id: string;
  trace: TraceDetail;
}

/** Lifecycle state of an ACME-managed certificate. @remarks Mirrors src/acme/mod.rs::CertState. */
export type AcmeCertState = 'placeholder' | 'issued' | 'renewing' | 'failed';

/** One managed certificate as served by `GET /api/acme/certs` (never includes key material). */
export interface AcmeCert {
  /** Normalized, comma-joined domain set; the renew endpoint's path parameter. */
  id: string;
  domains: string[];
  state: AcmeCertState;
  /** Unix seconds; 0 while a placeholder is served. */
  not_before: number;
  not_after: number;
  issuer: string;
  serial: string;
  next_renewal_at: number | null;
  last_attempt_at: number | null;
  last_error: string | null;
}

/** Envelope of `GET /api/acme/certs`. `enabled: false` = no `acme:` block in system.yaml. */
export interface AcmeCertsResponse {
  enabled: boolean;
  /** `filesystem` or `store:<name>`; absent when disabled. */
  storage?: string;
  certs: AcmeCert[];
}

/** Body of `POST /api/acme/certs/{id}/renew` (200 not_due or 202 scheduled). */
export interface AcmeRenewResponse {
  scheduled: boolean;
  reason?: string;
}

/** `GET /api/mcp/status` — never includes token values. */
export interface McpStatus {
  compiled: boolean;
  enabled: boolean;
  path: string;
  token_count: number;
  scopes: Array<'read' | 'write'>;
}

/** One argument of a precompiled agent prompt. */
export interface PromptArgDef {
  name: string;
  description: string;
  required: boolean;
}

/** A precompiled agent prompt, from `GET /api/mcp/prompts`. */
export interface PromptDef {
  name: string;
  description: string;
  arguments: PromptArgDef[];
}

/** A rendered prompt, from `GET /api/mcp/prompts/{name}`. */
export interface RenderedPrompt {
  name: string;
  description: string;
  text: string;
}
