import from models.topology { Service, DependsOn }
import from datetime { datetime }
import from jaclang.lib { destroy }

"""Walker to add a new service node to the topology graph."""
walker add_service {
    has name: str;
    has service_type: str = "service";
    has metadata: dict = {};

    class __specs__ {
        has methods: list = ["post"];
        has auth: bool = False;
    }

    can run with `root entry {
        # Check if service already exists
        for svc in [-->(`?Service)] {
            if svc.name == self.name {
                report {"error": "Service already exists", "name": self.name};
                disengage;
            }
        }
        # Create new service node connected to root
        new_svc = here ++> Service(
            name=self.name,
            service_type=self.service_type,
            metadata=self.metadata,
            status="healthy",
            logs=[],
            metrics={},
            created_at=str(datetime.now())
        );
        report {
            "message": "Service created successfully",
            "service": {
                "name": new_svc.name,
                "service_type": new_svc.service_type,
                "status": new_svc.status,
                "created_at": new_svc.created_at
            }
        };
        disengage;
    }
}

"""Walker to list all services in the topology graph."""
walker list_services {
    class __specs__ {
        has methods: list = ["get"];
        has auth: bool = False;
    }

    can fetch with `root entry {
        services = [];
        for svc in [-->(`?Service)] {
            services.append({
                "name": svc.name,
                "service_type": svc.service_type,
                "status": svc.status,
                "metadata": svc.metadata,
                "metrics": svc.metrics,
                "log_count": len(svc.logs),
                "last_health_check": svc.last_health_check,
                "created_at": svc.created_at
            });
        }
        report {"services": services, "count": len(services)};
        disengage;
    }
}

"""Walker to add a dependency edge between two services."""
walker add_dependency {
    has source_name: str;
    has target_name: str;
    has protocol: str = "http";
    has description: str = "";
    has latency_ms: float = 0.0;
    has error_rate: float = 0.0;

    class __specs__ {
        has methods: list = ["post"];
        has auth: bool = False;
    }

    can run with `root entry {
        source = None;
        target = None;
        for svc in [-->(`?Service)] {
            if svc.name == self.source_name {
                source = svc;
            }
            if svc.name == self.target_name {
                target = svc;
            }
        }
        if source == None {
            report {"error": f"Source service '{self.source_name}' not found"};
            disengage;
        }
        if target == None {
            report {"error": f"Target service '{self.target_name}' not found"};
            disengage;
        }
        # Create typed DependsOn edge from source to target
        source +>:DependsOn(
            protocol=self.protocol,
            description=self.description,
            latency_ms=self.latency_ms,
            error_rate=self.error_rate
        ):+> target;
        report {
            "message": "Dependency added successfully",
            "dependency": {
                "source": self.source_name,
                "target": self.target_name,
                "protocol": self.protocol,
                "description": self.description
            }
        };
        disengage;
    }
}

"""Walker to retrieve the full topology graph as nodes and edges."""
walker get_topology {
    class __specs__ {
        has methods: list = ["get"];
        has auth: bool = False;
    }

    can fetch with `root entry {
        nodes = [];
        edges = [];
        for svc in [-->(`?Service)] {
            nodes.append({
                "id": svc.name,
                "name": svc.name,
                "service_type": svc.service_type,
                "status": svc.status,
                "metrics": svc.metrics,
                "log_count": len(svc.logs),
                "metadata": svc.metadata
            });
            # Get services this one depends on via DependsOn edges
            svc_edges = [edge svc-->];
            svc_deps = [svc -->(`?Service)];
            for i in range(len(svc_deps)) {
                dep = svc_deps[i];
                protocol = "http";
                description = "";
                if i < len(svc_edges) and type(svc_edges[i]).__name__ == "DependsOn" {
                    protocol = svc_edges[i].protocol;
                    description = svc_edges[i].description;
                }
                edges.append({
                    "source": svc.name,
                    "target": dep.name,
                    "protocol": protocol,
                    "description": description
                });
            }
        }
        report {"nodes": nodes, "edges": edges};
        disengage;
    }
}

"""Walker to ingest logs into a service node."""
walker ingest_logs {
    has service_name: str;
    has logs: list;

    class __specs__ {
        has methods: list = ["post"];
        has auth: bool = False;
    }

    can run with `root entry {
        for svc in [-->(`?Service)] {
            if svc.name == self.service_name {
                svc.logs = svc.logs + self.logs;
                report {
                    "message": "Logs ingested successfully",
                    "service": self.service_name,
                    "new_log_count": len(self.logs),
                    "total_logs": len(svc.logs)
                };
                disengage;
            }
        }
        report {"error": f"Service '{self.service_name}' not found"};
        disengage;
    }
}

"""Walker to update metrics on a service node."""
walker update_metrics {
    has service_name: str;
    has metrics: dict;

    class __specs__ {
        has methods: list = ["post"];
        has auth: bool = False;
    }

    can run with `root entry {
        for svc in [-->(`?Service)] {
            if svc.name == self.service_name {
                # Merge new metrics with existing
                for key in self.metrics {
                    svc.metrics[key] = self.metrics[key];
                }
                report {
                    "message": "Metrics updated successfully",
                    "service": self.service_name,
                    "metrics": svc.metrics
                };
                disengage;
            }
        }
        report {"error": f"Service '{self.service_name}' not found"};
        disengage;
    }
}

"""Walker to remove a service node from the topology."""
walker remove_service {
    has service_name: str;

    class __specs__ {
        has methods: list = ["delete"];
        has auth: bool = False;
    }

    can run with `root entry {
        for svc in [-->(`?Service)] {
            if svc.name == self.service_name {
                destroy(svc);
                report {
                    "message": f"Service '{self.service_name}' removed successfully"
                };
                disengage;
            }
        }
        report {"error": f"Service '{self.service_name}' not found"};
        disengage;
    }
}

"""Walker to seed a realistic e-commerce topology with demo data.

Creates a full microservice topology with postgres-db showing connection
pool exhaustion as the root cause, with order-service and api-gateway
as degraded/victim services."""
walker seed_demo {
    class __specs__ {
        has methods: list = ["post"];
        has auth: bool = False;
    }

    can run with `root entry {
        # Clear existing services first
        for svc in [-->(`?Service)] {
            destroy(svc);
        }

        ts = str(datetime.now());

        # Create all service nodes
        api_gw = here ++> Service(
            name="api-gateway",
            service_type="gateway",
            status="degraded",
            metadata={"version": "2.1.0", "region": "us-east-1", "replicas": 3},
            logs=[
                {"level": "ERROR", "ts": ts, "msg": "Upstream timeout from order-service after 30s"},
                {"level": "ERROR", "ts": ts, "msg": "Circuit breaker OPEN for order-service"},
                {"level": "WARN",  "ts": ts, "msg": "High latency detected: p99=28432ms"},
                {"level": "ERROR", "ts": ts, "msg": "Request queue depth critical: 4821 pending"},
                {"level": "INFO",  "ts": ts, "msg": "Rate limiting activated for /api/orders endpoint"}
            ],
            metrics={"cpu": 72.3, "memory": 68.1, "error_rate": 34.2, "latency_p99": 28432, "requests_per_sec": 142},
            created_at=ts
        );

        auth_svc = here ++> Service(
            name="auth-service",
            service_type="service",
            status="healthy",
            metadata={"version": "1.4.2", "region": "us-east-1", "replicas": 2},
            logs=[
                {"level": "INFO", "ts": ts, "msg": "Token validation successful for user_id=8821"},
                {"level": "INFO", "ts": ts, "msg": "JWT issued for session_id=abc123"},
                {"level": "INFO", "ts": ts, "msg": "Auth cache hit rate: 94.2%"}
            ],
            metrics={"cpu": 18.4, "memory": 32.1, "error_rate": 0.1, "latency_p99": 45, "requests_per_sec": 890},
            created_at=ts
        );

        user_svc = here ++> Service(
            name="user-service",
            service_type="service",
            status="healthy",
            metadata={"version": "1.2.0", "region": "us-east-1", "replicas": 2},
            logs=[
                {"level": "INFO", "ts": ts, "msg": "Profile fetch for user_id=44231"},
                {"level": "INFO", "ts": ts, "msg": "User preferences cached successfully"},
                {"level": "WARN", "ts": ts, "msg": "Slow DB query: 1240ms for user lookup"}
            ],
            metrics={"cpu": 22.7, "memory": 41.5, "error_rate": 0.8, "latency_p99": 1240, "requests_per_sec": 310},
            created_at=ts
        );

        order_svc = here ++> Service(
            name="order-service",
            service_type="service",
            status="degraded",
            metadata={"version": "3.0.1", "region": "us-east-1", "replicas": 3},
            logs=[
                {"level": "ERROR", "ts": ts, "msg": "Failed to acquire DB connection: pool exhausted (timeout=30s)"},
                {"level": "ERROR", "ts": ts, "msg": "Connection pool wait queue full: 500 requests waiting"},
                {"level": "ERROR", "ts": ts, "msg": "Order creation failed: cannot get a connection, pool error Timeout"},
                {"level": "WARN",  "ts": ts, "msg": "DB connection pool utilization: 100% (50/50 connections in use)"},
                {"level": "ERROR", "ts": ts, "msg": "Transaction rollback: connection lost mid-operation"},
                {"level": "WARN",  "ts": ts, "msg": "Retry attempt 3/3 for order_id=ORD-88421 — all failed"}
            ],
            metrics={"cpu": 88.6, "memory": 79.2, "error_rate": 67.4, "latency_p99": 31200, "requests_per_sec": 89, "db_pool_active": 50, "db_pool_idle": 0, "db_pool_waiting": 500},
            created_at=ts
        );

        payment_svc = here ++> Service(
            name="payment-service",
            service_type="service",
            status="healthy",
            metadata={"version": "2.3.1", "region": "us-east-1", "replicas": 2},
            logs=[
                {"level": "INFO", "ts": ts, "msg": "Payment processed: txn_id=TXN-55901 amount=$142.00"},
                {"level": "INFO", "ts": ts, "msg": "Stripe webhook received: payment_intent.succeeded"},
                {"level": "WARN",  "ts": ts, "msg": "Reduced transaction volume detected — possible upstream issue"}
            ],
            metrics={"cpu": 14.2, "memory": 28.7, "error_rate": 0.2, "latency_p99": 320, "requests_per_sec": 22},
            created_at=ts
        );

        inventory_svc = here ++> Service(
            name="inventory-service",
            service_type="service",
            status="healthy",
            metadata={"version": "1.8.0", "region": "us-east-1", "replicas": 2},
            logs=[
                {"level": "INFO", "ts": ts, "msg": "Stock reservation for sku=PROD-441: qty=2"},
                {"level": "INFO", "ts": ts, "msg": "Inventory sync completed for warehouse_id=WH-01"},
                {"level": "WARN",  "ts": ts, "msg": "Reservation requests dropped significantly — upstream issue?"}
            ],
            metrics={"cpu": 19.8, "memory": 35.4, "error_rate": 0.3, "latency_p99": 180, "requests_per_sec": 45},
            created_at=ts
        );

        notif_svc = here ++> Service(
            name="notification-service",
            service_type="service",
            status="healthy",
            metadata={"version": "1.1.3", "region": "us-east-1", "replicas": 1},
            logs=[
                {"level": "INFO", "ts": ts, "msg": "Email sent: order_confirmation to user@example.com"},
                {"level": "INFO", "ts": ts, "msg": "SMS notification dispatched via Twilio"},
                {"level": "WARN",  "ts": ts, "msg": "Notification queue depth growing: 892 pending — order events backed up"}
            ],
            metrics={"cpu": 8.1, "memory": 22.3, "error_rate": 0.4, "latency_p99": 950, "requests_per_sec": 38},
            created_at=ts
        );

        postgres_db = here ++> Service(
            name="postgres-db",
            service_type="database",
            status="critical",
            metadata={"version": "15.2", "region": "us-east-1", "instance_type": "db.r6g.xlarge", "max_connections": 200},
            logs=[
                {"level": "ERROR", "ts": ts, "msg": "FATAL: remaining connection slots are reserved for non-replication superuser connections"},
                {"level": "ERROR", "ts": ts, "msg": "max_connections limit reached: 200/200 connections active"},
                {"level": "ERROR", "ts": ts, "msg": "Connection refused: too many clients already"},
                {"level": "WARN",  "ts": ts, "msg": "Long-running query detected: 45.2s — SELECT * FROM orders WHERE status='pending' (missing index on status column)"},
                {"level": "WARN",  "ts": ts, "msg": "Connection pool leak detected: 47 idle connections not returned for >10min"},
                {"level": "ERROR", "ts": ts, "msg": "Deadlock detected and resolved between transactions TXN-8821 and TXN-8834"},
                {"level": "WARN",  "ts": ts, "msg": "Disk I/O utilization: 94% — possible I/O bottleneck"},
                {"level": "ERROR", "ts": ts, "msg": "Autovacuum blocked by long-running transaction — table bloat increasing"}
            ],
            metrics={"cpu": 96.2, "memory": 88.4, "error_rate": 82.1, "latency_p99": 45200, "active_connections": 200, "max_connections": 200, "idle_connections": 47, "disk_io": 94.1, "deadlocks_per_min": 3.2},
            created_at=ts
        );

        redis_cache = here ++> Service(
            name="redis-cache",
            service_type="cache",
            status="healthy",
            metadata={"version": "7.0.8", "region": "us-east-1", "maxmemory": "8gb"},
            logs=[
                {"level": "INFO", "ts": ts, "msg": "Cache hit rate: 87.3%"},
                {"level": "WARN",  "ts": ts, "msg": "Memory usage high: 7.1GB / 8GB (88.8%)"},
                {"level": "INFO", "ts": ts, "msg": "Eviction policy: allkeys-lru — 1241 keys evicted this hour"}
            ],
            metrics={"cpu": 24.5, "memory": 88.8, "error_rate": 0.1, "latency_p99": 8, "hit_rate": 87.3, "evictions_per_hour": 1241},
            created_at=ts
        );

        rabbitmq = here ++> Service(
            name="rabbitmq",
            service_type="queue",
            status="healthy",
            metadata={"version": "3.12.0", "region": "us-east-1", "vhost": "ecommerce"},
            logs=[
                {"level": "INFO", "ts": ts, "msg": "Queue 'order.created' depth: 3241 (growing — consumers slow)"},
                {"level": "WARN",  "ts": ts, "msg": "Consumer acknowledgment timeout for queue 'order.created'"},
                {"level": "INFO", "ts": ts, "msg": "Queue 'payment.processed' depth: 12 (normal)"}
            ],
            metrics={"cpu": 31.2, "memory": 44.1, "error_rate": 0.6, "messages_per_sec": 284, "queue_depth_orders": 3241},
            created_at=ts
        );

        # Wire up DependsOn edges reflecting realistic e-commerce architecture
        # api-gateway depends on auth, order, user services
        api_gw +>:DependsOn(protocol="http", description="Authenticate incoming requests", latency_ms=45.0, error_rate=0.1):+> auth_svc;
        api_gw +>:DependsOn(protocol="http", description="Route order requests to order service", latency_ms=28432.0, error_rate=34.2):+> order_svc;
        api_gw +>:DependsOn(protocol="http", description="Fetch user profile data", latency_ms=1240.0, error_rate=0.8):+> user_svc;

        # order-service depends on postgres-db, redis-cache, rabbitmq, inventory, payment
        order_svc +>:DependsOn(protocol="tcp", description="Primary data store for orders", latency_ms=45200.0, error_rate=82.1):+> postgres_db;
        order_svc +>:DependsOn(protocol="redis", description="Cache order state and session data", latency_ms=8.0, error_rate=0.1):+> redis_cache;
        order_svc +>:DependsOn(protocol="amqp", description="Publish order events to queue", latency_ms=12.0, error_rate=0.6):+> rabbitmq;
        order_svc +>:DependsOn(protocol="http", description="Reserve inventory on order creation", latency_ms=180.0, error_rate=0.3):+> inventory_svc;
        order_svc +>:DependsOn(protocol="http", description="Initiate payment processing", latency_ms=320.0, error_rate=0.2):+> payment_svc;

        # user-service depends on postgres-db
        user_svc +>:DependsOn(protocol="tcp", description="User profile and preferences storage", latency_ms=1240.0, error_rate=0.8):+> postgres_db;
        user_svc +>:DependsOn(protocol="redis", description="Cache user sessions", latency_ms=8.0, error_rate=0.1):+> redis_cache;

        # auth-service depends on redis-cache
        auth_svc +>:DependsOn(protocol="redis", description="Store and validate JWT tokens", latency_ms=5.0, error_rate=0.0):+> redis_cache;

        # notification-service depends on rabbitmq
        notif_svc +>:DependsOn(protocol="amqp", description="Consume order and payment events for notifications", latency_ms=950.0, error_rate=0.4):+> rabbitmq;

        # payment-service depends on postgres-db
        payment_svc +>:DependsOn(protocol="tcp", description="Record payment transactions", latency_ms=320.0, error_rate=0.2):+> postgres_db;

        # inventory-service depends on postgres-db and redis-cache
        inventory_svc +>:DependsOn(protocol="tcp", description="Inventory levels and reservations storage", latency_ms=180.0, error_rate=0.3):+> postgres_db;
        inventory_svc +>:DependsOn(protocol="redis", description="Cache frequently accessed stock levels", latency_ms=8.0, error_rate=0.1):+> redis_cache;

        report {
            "message": "Demo topology seeded successfully",
            "services_created": 10,
            "dependencies_created": 14,
            "root_cause_hint": "postgres-db is experiencing connection pool exhaustion — start analysis from api-gateway or order-service",
            "services": [
                "api-gateway", "auth-service", "user-service", "order-service",
                "payment-service", "inventory-service", "notification-service",
                "postgres-db", "redis-cache", "rabbitmq"
            ]
        };
        disengage;
    }
}
