import from datetime { datetime }

"""Represents a service, database, queue, or any infrastructure component."""
node Service {
    has name: str;
    has service_type: str = "service";
    has status: str = "healthy";
    has metadata: dict = {};
    has logs: list = [];
    has metrics: dict = {};
    has last_health_check: str = "";
    has created_at: str = "";
}

"""Represents a dependency between two services."""
edge DependsOn {
    has protocol: str = "http";
    has description: str = "";
    has latency_ms: float = 0.0;
    has error_rate: float = 0.0;
}
