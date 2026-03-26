import from models.topology { Service, DependsOn }
import from datetime { datetime }
import from jaclang.lib { destroy }

"""Seed one of three pre-built incident scenarios.

scenario = 'ecommerce'  → 10-service e-commerce; root cause: postgres-db connection pool exhaustion
scenario = 'streaming'  → 12-service media streaming; root cause: cassandra-db node failure
scenario = 'fintech'    → 12-service banking; root cause: fraud-detector OOM / CrashLoopBackOff
"""
walker seed_scenario {
    has scenario: str = "ecommerce";

    class __specs__ {
        has methods: list = ["post"];
        has auth: bool = False;
    }

    can run with `root entry {
        for svc in [-->(`?Service)] {
            destroy(svc);
        }

        ts = str(datetime.now());

        if self.scenario == "streaming" {

            # ── MEDIA STREAMING ──────────────────────────────────────────
            cdn_edge = here ++> Service(
                name="cdn-edge", service_type="gateway", status="degraded",
                metadata={"version": "4.2.1", "region": "global", "pops": 28},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "Origin fetch failed for content_id=MOV-8821: 503 from content-service"},
                    {"level": "ERROR", "ts": ts, "msg": "Cache miss rate spiked to 94% — origin unreachable"},
                    {"level": "WARN",  "ts": ts, "msg": "Fallback to stale cache for 14,200 concurrent streams"},
                    {"level": "ERROR", "ts": ts, "msg": "Video stall rate: 38.4% of active sessions"}
                ],
                metrics={"cpu": 61.4, "memory": 54.2, "error_rate": 38.4, "latency_p99": 18200, "active_streams": 48200},
                created_at=ts
            );
            api_gw = here ++> Service(
                name="api-gateway", service_type="gateway", status="degraded",
                metadata={"version": "3.0.0", "region": "us-east-1", "replicas": 4},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "Upstream timeout from content-service: 15s threshold exceeded"},
                    {"level": "ERROR", "ts": ts, "msg": "Upstream timeout from user-service: recommendation requests stalled"},
                    {"level": "WARN",  "ts": ts, "msg": "Circuit breaker half-open for content-service"},
                    {"level": "INFO",  "ts": ts, "msg": "Auth service nominal — isolating content path failures"}
                ],
                metrics={"cpu": 67.8, "memory": 58.3, "error_rate": 42.1, "latency_p99": 15800},
                created_at=ts
            );
            auth_svc = here ++> Service(
                name="auth-service", service_type="service", status="healthy",
                metadata={"version": "2.1.0", "replicas": 2},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "OAuth2 token validated for device_id=TV-48821"},
                    {"level": "INFO", "ts": ts, "msg": "Session cache hit rate: 97.1%"}
                ],
                metrics={"cpu": 14.2, "memory": 28.1, "error_rate": 0.1, "latency_p99": 22},
                created_at=ts
            );
            user_svc = here ++> Service(
                name="user-service", service_type="service", status="degraded",
                metadata={"version": "2.4.0", "replicas": 3},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "Cassandra query timeout: get_watch_history user_id=44821 (15s)"},
                    {"level": "ERROR", "ts": ts, "msg": "WriteTimeout: Cassandra write failure for watchlist update"},
                    {"level": "WARN",  "ts": ts, "msg": "Retry 3/3 for Cassandra write — all failed"},
                    {"level": "ERROR", "ts": ts, "msg": "Falling back to empty watch history — data unavailable"}
                ],
                metrics={"cpu": 78.4, "memory": 71.2, "error_rate": 61.3, "latency_p99": 15200},
                created_at=ts
            );
            content_svc = here ++> Service(
                name="content-service", service_type="service", status="degraded",
                metadata={"version": "3.1.2", "replicas": 4},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "Cassandra NoHostAvailable: Unable to connect to any server in cluster"},
                    {"level": "ERROR", "ts": ts, "msg": "Content metadata fetch failed for content_id=MOV-8821"},
                    {"level": "ERROR", "ts": ts, "msg": "Cassandra connection pool exhausted: 0/50 connections available"},
                    {"level": "WARN",  "ts": ts, "msg": "Serving stale metadata from local cache — TTL expired 4min ago"}
                ],
                metrics={"cpu": 82.1, "memory": 74.5, "error_rate": 74.2, "latency_p99": 14800},
                created_at=ts
            );
            rec_svc = here ++> Service(
                name="recommendation-service", service_type="service", status="degraded",
                metadata={"version": "1.8.0", "replicas": 2, "ml_model": "collab-filter-v3"},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "Failed to load user embedding from Cassandra: OperationTimedOut"},
                    {"level": "WARN",  "ts": ts, "msg": "Serving popularity-based fallback — personalisation offline"},
                    {"level": "ERROR", "ts": ts, "msg": "Batch scoring stalled: Cassandra reads timing out"}
                ],
                metrics={"cpu": 54.3, "memory": 62.8, "error_rate": 58.7, "latency_p99": 12400},
                created_at=ts
            );
            transcode_svc = here ++> Service(
                name="transcode-service", service_type="service", status="healthy",
                metadata={"version": "2.0.1", "replicas": 6, "gpu_enabled": True},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Transcode job JOB-44821 completed: 1080p → 480p in 142s"},
                    {"level": "INFO", "ts": ts, "msg": "GPU utilization: 68% across 6 workers"}
                ],
                metrics={"cpu": 31.4, "memory": 48.2, "error_rate": 0.2, "gpu_utilization": 68.0},
                created_at=ts
            );
            analytics_svc = here ++> Service(
                name="analytics-service", service_type="service", status="healthy",
                metadata={"version": "1.3.0", "replicas": 2},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Play event ingested for session_id=SES-88421"},
                    {"level": "WARN", "ts": ts, "msg": "Event volume down 38% — upstream stall?"}
                ],
                metrics={"cpu": 22.1, "memory": 34.7, "error_rate": 0.3, "events_per_sec": 2840},
                created_at=ts
            );
            cassandra_db = here ++> Service(
                name="cassandra-db", service_type="database", status="critical",
                metadata={"version": "4.1.3", "cluster_size": 3, "replication_factor": 3},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "FATAL: Node 10.0.1.44 DOWN — unreachable after gossip timeout"},
                    {"level": "ERROR", "ts": ts, "msg": "Consistency level QUORUM not achievable: only 1/3 replicas available"},
                    {"level": "ERROR", "ts": ts, "msg": "Compaction stalled — disk I/O 99%"},
                    {"level": "ERROR", "ts": ts, "msg": "ReadTimeoutException: required 2 responses, received 1"},
                    {"level": "WARN",  "ts": ts, "msg": "Hinted handoff queue: 284,000 hints pending delivery"},
                    {"level": "ERROR", "ts": ts, "msg": "SSTable corruption detected on node 10.0.1.44"}
                ],
                metrics={"cpu": 99.1, "memory": 94.2, "error_rate": 89.4, "latency_p99": 55000, "disk_io": 99.0, "nodes_up": 2, "nodes_down": 1},
                created_at=ts
            );
            redis_cache = here ++> Service(
                name="redis-cache", service_type="cache", status="healthy",
                metadata={"version": "7.0.8", "mode": "cluster", "shards": 3},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Cache hit rate: 91.2% — absorbing Cassandra fallout"},
                    {"level": "WARN", "ts": ts, "msg": "Cache stampede on cassandra-fallback keys"}
                ],
                metrics={"cpu": 38.4, "memory": 72.1, "error_rate": 0.2, "latency_p99": 4, "hit_rate": 91.2},
                created_at=ts
            );
            elasticsearch = here ++> Service(
                name="elasticsearch", service_type="search", status="healthy",
                metadata={"version": "8.11.0", "nodes": 3, "indices": 14},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Search: 'action movies 2024' in 28ms"},
                    {"level": "INFO", "ts": ts, "msg": "Index refresh: 2.1M documents"}
                ],
                metrics={"cpu": 28.4, "memory": 61.2, "error_rate": 0.1, "latency_p99": 45},
                created_at=ts
            );
            kafka = here ++> Service(
                name="kafka", service_type="queue", status="healthy",
                metadata={"version": "3.6.0", "brokers": 3, "topics": 8},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Consumer lag for analytics: 1,241 messages (normal)"},
                    {"level": "INFO", "ts": ts, "msg": "Topic 'stream.events': 48,200 msg/s"}
                ],
                metrics={"cpu": 34.1, "memory": 52.3, "error_rate": 0.1, "messages_per_sec": 48200},
                created_at=ts
            );

            cdn_edge      +>:DependsOn(protocol="http",  description="Fetch video content and metadata",             latency_ms=18200.0, error_rate=38.4):+> api_gw;
            api_gw        +>:DependsOn(protocol="http",  description="Validate viewer session tokens",               latency_ms=22.0,    error_rate=0.1):+>  auth_svc;
            api_gw        +>:DependsOn(protocol="http",  description="Serve content metadata and stream URLs",       latency_ms=14800.0, error_rate=74.2):+> content_svc;
            api_gw        +>:DependsOn(protocol="http",  description="Fetch user watch history and profile",         latency_ms=15200.0, error_rate=61.3):+> user_svc;
            api_gw        +>:DependsOn(protocol="http",  description="Personalised recommendation carousels",        latency_ms=12400.0, error_rate=58.7):+> rec_svc;
            content_svc   +>:DependsOn(protocol="tcp",   description="Content metadata and catalog storage",         latency_ms=55000.0, error_rate=89.4):+> cassandra_db;
            content_svc   +>:DependsOn(protocol="redis", description="Cache hot content metadata",                   latency_ms=4.0,     error_rate=0.2):+>  redis_cache;
            content_svc   +>:DependsOn(protocol="grpc",  description="Submit transcode jobs for new uploads",        latency_ms=280.0,   error_rate=0.2):+>  transcode_svc;
            content_svc   +>:DependsOn(protocol="http",  description="Full-text content search",                     latency_ms=45.0,    error_rate=0.1):+>  elasticsearch;
            user_svc      +>:DependsOn(protocol="tcp",   description="Watch history, watchlist, preferences",        latency_ms=55000.0, error_rate=89.4):+> cassandra_db;
            user_svc      +>:DependsOn(protocol="redis", description="Session tokens and preference cache",          latency_ms=4.0,     error_rate=0.2):+>  redis_cache;
            user_svc      +>:DependsOn(protocol="amqp",  description="Publish watch events to analytics",            latency_ms=8.0,     error_rate=0.1):+>  kafka;
            rec_svc       +>:DependsOn(protocol="tcp",   description="User embeddings and interaction history",      latency_ms=55000.0, error_rate=89.4):+> cassandra_db;
            rec_svc       +>:DependsOn(protocol="redis", description="Cache pre-computed recommendations",           latency_ms=4.0,     error_rate=0.2):+>  redis_cache;
            analytics_svc +>:DependsOn(protocol="amqp",  description="Consume stream events for metrics",            latency_ms=8.0,     error_rate=0.1):+>  kafka;
            transcode_svc +>:DependsOn(protocol="amqp",  description="Publish transcode-complete events",            latency_ms=8.0,     error_rate=0.1):+>  kafka;
            auth_svc      +>:DependsOn(protocol="redis", description="OAuth2 token cache and rate limiting",         latency_ms=4.0,     error_rate=0.1):+>  redis_cache;

            report {
                "message": "Media Streaming scenario seeded",
                "scenario": "streaming",
                "services_created": 12,
                "dependencies_created": 17,
                "incident_hint": "Trigger analysis from cdn-edge. Root cause: cassandra-db node failure (QUORUM not achievable).",
                "suggested_trigger": "cdn-edge",
                "suggested_error": "Video stall rate 38% — content service unavailable"
            };
            disengage;

        } elif self.scenario == "fintech" {

            # ── FINTECH / BANKING ─────────────────────────────────────────
            api_gw = here ++> Service(
                name="api-gateway", service_type="gateway", status="degraded",
                metadata={"version": "5.0.2", "region": "us-east-1", "replicas": 4, "tls_termination": True},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "POST /v1/transactions timeout 30s — fraud check unresponsive"},
                    {"level": "ERROR", "ts": ts, "msg": "Circuit breaker OPEN for transaction-service (failure rate 60%)"},
                    {"level": "WARN",  "ts": ts, "msg": "Transaction acceptance rate: 12% of normal volume"},
                    {"level": "INFO",  "ts": ts, "msg": "Account reads and auth unaffected — isolating transaction path"}
                ],
                metrics={"cpu": 58.4, "memory": 52.1, "error_rate": 61.2, "latency_p99": 30200, "tps": 142},
                created_at=ts
            );
            auth_svc = here ++> Service(
                name="auth-service", service_type="service", status="healthy",
                metadata={"version": "3.2.0", "replicas": 3, "mfa_enabled": True},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "OAuth2 + MFA validated for user_id=USR-88421"},
                    {"level": "INFO", "ts": ts, "msg": "0 suspicious IPs blocked in last 5m"}
                ],
                metrics={"cpu": 16.2, "memory": 29.4, "error_rate": 0.0, "latency_p99": 38},
                created_at=ts
            );
            account_svc = here ++> Service(
                name="account-service", service_type="service", status="healthy",
                metadata={"version": "2.8.1", "replicas": 2},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Balance read for ACC-44821: $12,440.00"},
                    {"level": "INFO", "ts": ts, "msg": "Statement generated for 2026-Q1"}
                ],
                metrics={"cpu": 24.1, "memory": 38.2, "error_rate": 0.2, "latency_p99": 85},
                created_at=ts
            );
            txn_svc = here ++> Service(
                name="transaction-service", service_type="service", status="degraded",
                metadata={"version": "4.1.0", "replicas": 4, "pci_compliant": True},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "gRPC deadline exceeded calling fraud-detector: DeadlineExceeded after 10s"},
                    {"level": "ERROR", "ts": ts, "msg": "Transaction TXN-88421 rejected: fraud check mandatory but unavailable"},
                    {"level": "ERROR", "ts": ts, "msg": "gRPC stream broken: RST_STREAM code=0"},
                    {"level": "WARN",  "ts": ts, "msg": "Manual review queue: 4,821 transactions awaiting fraud clearance"},
                    {"level": "ERROR", "ts": ts, "msg": "Retry 3/3 to fraud-detector — all DeadlineExceeded"}
                ],
                metrics={"cpu": 79.4, "memory": 68.1, "error_rate": 72.4, "latency_p99": 30100, "pending_fraud_checks": 4821},
                created_at=ts
            );
            fraud_svc = here ++> Service(
                name="fraud-detector", service_type="service", status="critical",
                metadata={"version": "2.3.0", "replicas": 3, "ml_model": "xgboost-fraud-v4"},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "OOM Killed: process exceeded 28GB memory limit — JVM heap exhausted"},
                    {"level": "ERROR", "ts": ts, "msg": "GC overhead limit exceeded: 98% time in GC, 0 heap reclaimed"},
                    {"level": "ERROR", "ts": ts, "msg": "Model inference thread pool exhausted: 0/128 threads available"},
                    {"level": "WARN",  "ts": ts, "msg": "Memory leak in feature extraction: 2.4MB/req not reclaimed"},
                    {"level": "ERROR", "ts": ts, "msg": "gRPC health check FAILING — pod restart loop"},
                    {"level": "ERROR", "ts": ts, "msg": "CrashLoopBackOff: pod restarted 7 times in last 10 minutes"}
                ],
                metrics={"cpu": 98.4, "memory": 99.1, "error_rate": 97.8, "latency_p99": 0.0, "jvm_heap_used": 99.1, "gc_overhead": 98.0, "pod_restarts": 7},
                created_at=ts
            );
            payment_proc = here ++> Service(
                name="payment-processor", service_type="service", status="healthy",
                metadata={"version": "1.9.2", "replicas": 2, "provider": "Stripe+SWIFT"},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Stripe charge ch_44821 $250.00 — awaiting fraud clearance"},
                    {"level": "WARN", "ts": ts, "msg": "Reduced transaction volume — upstream fraud check delay"}
                ],
                metrics={"cpu": 12.4, "memory": 24.1, "error_rate": 0.1, "latency_p99": 284},
                created_at=ts
            );
            notif_svc = here ++> Service(
                name="notification-service", service_type="service", status="healthy",
                metadata={"version": "1.5.0", "replicas": 1, "channels": ["email", "sms", "push"]},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Transaction alert SMS sent to +1-555-****-4821"},
                    {"level": "WARN", "ts": ts, "msg": "Notification volume down 68% — fewer completions"}
                ],
                metrics={"cpu": 7.4, "memory": 18.2, "error_rate": 0.2, "latency_p99": 820},
                created_at=ts
            );
            audit_svc = here ++> Service(
                name="audit-service", service_type="service", status="healthy",
                metadata={"version": "2.0.0", "replicas": 2, "compliance": ["PCI-DSS", "SOX"]},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Audit log: TXN-88421 PENDING_FRAUD_REVIEW"},
                    {"level": "WARN", "ts": ts, "msg": "Audit backlog growing: fraud_check_timeout events flooding log"}
                ],
                metrics={"cpu": 18.4, "memory": 32.1, "error_rate": 0.1, "events_per_sec": 284},
                created_at=ts
            );
            pg_primary = here ++> Service(
                name="postgres-primary", service_type="database", status="healthy",
                metadata={"version": "15.4", "instance_type": "db.r6g.2xlarge", "role": "primary"},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "WAL replication lag to replica: 0ms"},
                    {"level": "INFO", "ts": ts, "msg": "Checkpoint completed — 1.2GB written"}
                ],
                metrics={"cpu": 28.4, "memory": 54.2, "error_rate": 0.1, "latency_p99": 4, "active_connections": 84},
                created_at=ts
            );
            pg_replica = here ++> Service(
                name="postgres-replica", service_type="database", status="healthy",
                metadata={"version": "15.4", "instance_type": "db.r6g.xlarge", "role": "read-replica"},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Read-only queries nominal — replication current"},
                    {"level": "INFO", "ts": ts, "msg": "Replica lag: 2ms (healthy)"}
                ],
                metrics={"cpu": 18.1, "memory": 41.4, "error_rate": 0.1, "latency_p99": 6},
                created_at=ts
            );
            redis_cache = here ++> Service(
                name="redis-cache", service_type="cache", status="healthy",
                metadata={"version": "7.0.8", "mode": "sentinel", "purpose": "rate-limiting + sessions"},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "0 accounts throttled"},
                    {"level": "INFO", "ts": ts, "msg": "Session cache hit rate: 98.4%"}
                ],
                metrics={"cpu": 12.4, "memory": 38.4, "error_rate": 0.0, "latency_p99": 2, "hit_rate": 98.4},
                created_at=ts
            );
            kafka = here ++> Service(
                name="kafka", service_type="queue", status="healthy",
                metadata={"version": "3.6.0", "brokers": 3, "topics": 6, "retention": "7d"},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Audit topic 'txn.events': 284 msg/s"},
                    {"level": "WARN", "ts": ts, "msg": "Consumer lag for fraud-events: 18,421 messages behind"}
                ],
                metrics={"cpu": 28.4, "memory": 44.2, "error_rate": 0.1, "messages_per_sec": 284},
                created_at=ts
            );

            api_gw       +>:DependsOn(protocol="http",  description="OAuth2 + MFA authentication",                   latency_ms=38.0,    error_rate=0.0):+>  auth_svc;
            api_gw       +>:DependsOn(protocol="http",  description="Account reads and balance queries",              latency_ms=85.0,    error_rate=0.2):+>  account_svc;
            api_gw       +>:DependsOn(protocol="http",  description="Transaction submission and status",              latency_ms=30100.0, error_rate=72.4):+> txn_svc;
            txn_svc      +>:DependsOn(protocol="grpc",  description="Real-time ML fraud scoring (mandatory path)",    latency_ms=0.0,     error_rate=97.8):+> fraud_svc;
            txn_svc      +>:DependsOn(protocol="http",  description="Execute payment via Stripe/SWIFT",               latency_ms=284.0,   error_rate=0.1):+>  payment_proc;
            txn_svc      +>:DependsOn(protocol="tcp",   description="Record confirmed transactions",                  latency_ms=4.0,     error_rate=0.1):+>  pg_primary;
            txn_svc      +>:DependsOn(protocol="amqp",  description="Publish transaction events for audit",           latency_ms=8.0,     error_rate=0.1):+>  kafka;
            account_svc  +>:DependsOn(protocol="tcp",   description="Primary account and balance writes",             latency_ms=4.0,     error_rate=0.1):+>  pg_primary;
            account_svc  +>:DependsOn(protocol="tcp",   description="Read-only balance and statement queries",        latency_ms=6.0,     error_rate=0.1):+>  pg_replica;
            account_svc  +>:DependsOn(protocol="redis", description="Session tokens and API rate limiting",           latency_ms=2.0,     error_rate=0.0):+>  redis_cache;
            auth_svc     +>:DependsOn(protocol="redis", description="Token store and brute-force rate limiting",      latency_ms=2.0,     error_rate=0.0):+>  redis_cache;
            fraud_svc    +>:DependsOn(protocol="redis", description="Feature store cache and velocity checks",        latency_ms=2.0,     error_rate=0.0):+>  redis_cache;
            fraud_svc    +>:DependsOn(protocol="tcp",   description="Historical transaction data for model features", latency_ms=6.0,     error_rate=0.1):+>  pg_replica;
            payment_proc +>:DependsOn(protocol="amqp",  description="Publish payment-completed events",               latency_ms=8.0,     error_rate=0.1):+>  kafka;
            audit_svc    +>:DependsOn(protocol="amqp",  description="Consume all transaction events for compliance",  latency_ms=8.0,     error_rate=0.1):+>  kafka;
            notif_svc    +>:DependsOn(protocol="amqp",  description="Consume transaction events for alerts",          latency_ms=8.0,     error_rate=0.1):+>  kafka;

            report {
                "message": "FinTech Banking scenario seeded",
                "scenario": "fintech",
                "services_created": 12,
                "dependencies_created": 16,
                "incident_hint": "Trigger from api-gateway. Root cause: fraud-detector OOM crash (CrashLoopBackOff).",
                "suggested_trigger": "api-gateway",
                "suggested_error": "POST /v1/transactions timing out — fraud check unresponsive"
            };
            disengage;

        } else {

            # ── E-COMMERCE (default) ──────────────────────────────────────
            api_gw = here ++> Service(
                name="api-gateway", service_type="gateway", status="degraded",
                metadata={"version": "2.1.0", "region": "us-east-1", "replicas": 3},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "Upstream timeout from order-service after 30s"},
                    {"level": "ERROR", "ts": ts, "msg": "Circuit breaker OPEN for order-service"},
                    {"level": "WARN",  "ts": ts, "msg": "High latency: p99=28432ms"},
                    {"level": "ERROR", "ts": ts, "msg": "Request queue depth critical: 4821 pending"},
                    {"level": "INFO",  "ts": ts, "msg": "Rate limiting activated for /api/orders"}
                ],
                metrics={"cpu": 72.3, "memory": 68.1, "error_rate": 34.2, "latency_p99": 28432, "requests_per_sec": 142},
                created_at=ts
            );
            auth_svc = here ++> Service(
                name="auth-service", service_type="service", status="healthy",
                metadata={"version": "1.4.2", "region": "us-east-1", "replicas": 2},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Token validation OK for user_id=8821"},
                    {"level": "INFO", "ts": ts, "msg": "Auth cache hit rate: 94.2%"}
                ],
                metrics={"cpu": 18.4, "memory": 32.1, "error_rate": 0.1, "latency_p99": 45},
                created_at=ts
            );
            user_svc = here ++> Service(
                name="user-service", service_type="service", status="healthy",
                metadata={"version": "1.2.0", "region": "us-east-1", "replicas": 2},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Profile fetch for user_id=44231"},
                    {"level": "WARN", "ts": ts, "msg": "Slow DB query: 1240ms for user lookup"}
                ],
                metrics={"cpu": 22.7, "memory": 41.5, "error_rate": 0.8, "latency_p99": 1240},
                created_at=ts
            );
            order_svc = here ++> Service(
                name="order-service", service_type="service", status="degraded",
                metadata={"version": "3.0.1", "region": "us-east-1", "replicas": 3},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "Failed to acquire DB connection: pool exhausted (timeout=30s)"},
                    {"level": "ERROR", "ts": ts, "msg": "Connection pool wait queue full: 500 requests waiting"},
                    {"level": "ERROR", "ts": ts, "msg": "Order creation failed: cannot get a connection, pool error Timeout"},
                    {"level": "WARN",  "ts": ts, "msg": "DB pool utilization: 100% (50/50 connections in use)"},
                    {"level": "ERROR", "ts": ts, "msg": "Transaction rollback: connection lost mid-operation"}
                ],
                metrics={"cpu": 88.6, "memory": 79.2, "error_rate": 67.4, "latency_p99": 31200, "db_pool_active": 50, "db_pool_idle": 0, "db_pool_waiting": 500},
                created_at=ts
            );
            payment_svc = here ++> Service(
                name="payment-service", service_type="service", status="healthy",
                metadata={"version": "2.3.1", "region": "us-east-1"},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Payment processed: TXN-55901 $142.00"},
                    {"level": "WARN", "ts": ts, "msg": "Reduced transaction volume — possible upstream issue"}
                ],
                metrics={"cpu": 14.2, "memory": 28.7, "error_rate": 0.2, "latency_p99": 320},
                created_at=ts
            );
            inventory_svc = here ++> Service(
                name="inventory-service", service_type="service", status="healthy",
                metadata={"version": "1.8.0", "region": "us-east-1"},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Stock reservation for sku=PROD-441: qty=2"},
                    {"level": "WARN", "ts": ts, "msg": "Reservation requests dropped — upstream issue?"}
                ],
                metrics={"cpu": 19.8, "memory": 35.4, "error_rate": 0.3, "latency_p99": 180},
                created_at=ts
            );
            notif_svc = here ++> Service(
                name="notification-service", service_type="service", status="healthy",
                metadata={"version": "1.1.3", "region": "us-east-1"},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Email sent: order_confirmation to user@example.com"},
                    {"level": "WARN", "ts": ts, "msg": "Notification queue depth: 892 pending"}
                ],
                metrics={"cpu": 8.1, "memory": 22.3, "error_rate": 0.4, "latency_p99": 950},
                created_at=ts
            );
            postgres_db = here ++> Service(
                name="postgres-db", service_type="database", status="critical",
                metadata={"version": "15.2", "instance_type": "db.r6g.xlarge", "max_connections": 200},
                logs=[
                    {"level": "ERROR", "ts": ts, "msg": "FATAL: remaining connection slots reserved for superuser connections"},
                    {"level": "ERROR", "ts": ts, "msg": "max_connections reached: 200/200 active"},
                    {"level": "ERROR", "ts": ts, "msg": "Connection refused: too many clients already"},
                    {"level": "WARN",  "ts": ts, "msg": "Long-running query 45.2s — missing index on orders.status"},
                    {"level": "WARN",  "ts": ts, "msg": "Connection leak: 47 idle connections not returned >10min"},
                    {"level": "ERROR", "ts": ts, "msg": "Deadlock between TXN-8821 and TXN-8834"}
                ],
                metrics={"cpu": 96.2, "memory": 88.4, "error_rate": 82.1, "latency_p99": 45200, "active_connections": 200, "max_connections": 200, "disk_io": 94.1},
                created_at=ts
            );
            redis_cache = here ++> Service(
                name="redis-cache", service_type="cache", status="healthy",
                metadata={"version": "7.0.8", "maxmemory": "8gb"},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Cache hit rate: 87.3%"},
                    {"level": "WARN", "ts": ts, "msg": "Memory usage: 7.1GB / 8GB (88.8%)"}
                ],
                metrics={"cpu": 24.5, "memory": 88.8, "error_rate": 0.1, "latency_p99": 8, "hit_rate": 87.3},
                created_at=ts
            );
            rabbitmq = here ++> Service(
                name="rabbitmq", service_type="queue", status="healthy",
                metadata={"version": "3.12.0", "vhost": "ecommerce"},
                logs=[
                    {"level": "INFO", "ts": ts, "msg": "Queue 'order.created' depth: 3241 (consumers slow)"},
                    {"level": "WARN", "ts": ts, "msg": "Consumer ack timeout for 'order.created'"}
                ],
                metrics={"cpu": 31.2, "memory": 44.1, "error_rate": 0.6, "messages_per_sec": 284},
                created_at=ts
            );

            api_gw        +>:DependsOn(protocol="http",  description="Authenticate incoming requests",          latency_ms=45.0,    error_rate=0.1):+>  auth_svc;
            api_gw        +>:DependsOn(protocol="http",  description="Route order requests",                    latency_ms=28432.0, error_rate=34.2):+> order_svc;
            api_gw        +>:DependsOn(protocol="http",  description="Fetch user profile data",                 latency_ms=1240.0,  error_rate=0.8):+>  user_svc;
            order_svc     +>:DependsOn(protocol="tcp",   description="Primary data store for orders",           latency_ms=45200.0, error_rate=82.1):+> postgres_db;
            order_svc     +>:DependsOn(protocol="redis", description="Cache order state and sessions",          latency_ms=8.0,     error_rate=0.1):+>  redis_cache;
            order_svc     +>:DependsOn(protocol="amqp",  description="Publish order events",                    latency_ms=12.0,    error_rate=0.6):+>  rabbitmq;
            order_svc     +>:DependsOn(protocol="http",  description="Reserve inventory on order creation",     latency_ms=180.0,   error_rate=0.3):+>  inventory_svc;
            order_svc     +>:DependsOn(protocol="http",  description="Initiate payment processing",             latency_ms=320.0,   error_rate=0.2):+>  payment_svc;
            user_svc      +>:DependsOn(protocol="tcp",   description="User profile and preferences storage",    latency_ms=1240.0,  error_rate=0.8):+>  postgres_db;
            user_svc      +>:DependsOn(protocol="redis", description="Cache user sessions",                     latency_ms=8.0,     error_rate=0.1):+>  redis_cache;
            auth_svc      +>:DependsOn(protocol="redis", description="Store and validate JWT tokens",           latency_ms=5.0,     error_rate=0.0):+>  redis_cache;
            notif_svc     +>:DependsOn(protocol="amqp",  description="Consume order events for notifications",  latency_ms=950.0,   error_rate=0.4):+>  rabbitmq;
            payment_svc   +>:DependsOn(protocol="tcp",   description="Record payment transactions",             latency_ms=320.0,   error_rate=0.2):+>  postgres_db;
            inventory_svc +>:DependsOn(protocol="tcp",   description="Inventory levels storage",               latency_ms=180.0,   error_rate=0.3):+>  postgres_db;
            inventory_svc +>:DependsOn(protocol="redis", description="Cache stock levels",                      latency_ms=8.0,     error_rate=0.1):+>  redis_cache;

            report {
                "message": "E-Commerce scenario seeded",
                "scenario": "ecommerce",
                "services_created": 10,
                "dependencies_created": 15,
                "incident_hint": "Trigger from api-gateway. Root cause: postgres-db connection pool exhaustion.",
                "suggested_trigger": "api-gateway",
                "suggested_error": "Gateway timeout 504 on /api/orders"
            };
            disengage;
        }
    }
}
