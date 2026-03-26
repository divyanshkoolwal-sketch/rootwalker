import from models.topology { Service }
import from datetime { datetime }

"""Walker that traverses all services, evaluates their health based on
metrics and logs, updates their status, and returns a system-wide health summary."""
walker health_check {
    class __specs__ {
        has methods: list = ["get"];
        has auth: bool = False;
    }

    can scan with `root entry {
        healthy_count = 0;
        degraded_count = 0;
        critical_count = 0;
        service_reports = [];
        ts = str(datetime.now());

        for svc in [-->(`?Service)] {
            issues = [];
            severity = "healthy";

            # Check error rate
            if "error_rate" in svc.metrics {
                if svc.metrics["error_rate"] > 50.0 {
                    issues.append(f"Critical error rate: {svc.metrics['error_rate']}%");
                    severity = "critical";
                } elif svc.metrics["error_rate"] > 5.0 {
                    issues.append(f"Elevated error rate: {svc.metrics['error_rate']}%");
                    if severity != "critical" {
                        severity = "degraded";
                    }
                }
            }

            # Check CPU utilization
            if "cpu" in svc.metrics {
                if svc.metrics["cpu"] > 95.0 {
                    issues.append(f"CPU critical: {svc.metrics['cpu']}%");
                    severity = "critical";
                } elif svc.metrics["cpu"] > 90.0 {
                    issues.append(f"CPU high: {svc.metrics['cpu']}%");
                    if severity != "critical" {
                        severity = "degraded";
                    }
                }
            }

            # Check latency (p99 in milliseconds)
            if "latency_p99" in svc.metrics {
                if svc.metrics["latency_p99"] > 10000 {
                    issues.append(f"Latency critical: {svc.metrics['latency_p99']}ms p99");
                    severity = "critical";
                } elif svc.metrics["latency_p99"] > 2000 {
                    issues.append(f"Latency high: {svc.metrics['latency_p99']}ms p99");
                    if severity != "critical" {
                        severity = "degraded";
                    }
                }
            }

            # Check memory utilization
            if "memory" in svc.metrics {
                if svc.metrics["memory"] > 95.0 {
                    issues.append(f"Memory critical: {svc.metrics['memory']}%");
                    severity = "critical";
                } elif svc.metrics["memory"] > 85.0 {
                    issues.append(f"Memory high: {svc.metrics['memory']}%");
                    if severity != "critical" {
                        severity = "degraded";
                    }
                }
            }

            # Check recent log errors (count ERROR-level entries)
            error_log_count = 0;
            for log_entry in svc.logs {
                if "level" in log_entry {
                    if log_entry["level"] == "ERROR" {
                        error_log_count = error_log_count + 1;
                    }
                }
            }
            if error_log_count > 5 {
                issues.append(f"High error log count: {error_log_count} ERROR entries");
                if severity == "healthy" {
                    severity = "degraded";
                }
            }

            # Update service status on the node
            svc.status = severity;
            svc.last_health_check = ts;

            # Tally counts
            if severity == "healthy" {
                healthy_count = healthy_count + 1;
            } elif severity == "degraded" {
                degraded_count = degraded_count + 1;
            } else {
                critical_count = critical_count + 1;
            }

            service_reports.append({
                "service": svc.name,
                "service_type": svc.service_type,
                "status": severity,
                "issues": issues,
                "metrics_snapshot": {
                    "cpu": svc.metrics.get("cpu", 0),
                    "memory": svc.metrics.get("memory", 0),
                    "error_rate": svc.metrics.get("error_rate", 0),
                    "latency_p99": svc.metrics.get("latency_p99", 0)
                },
                "error_log_count": error_log_count,
                "last_health_check": ts
            });
        }

        total = healthy_count + degraded_count + critical_count;

        # Determine overall system health
        overall_status = "healthy";
        if critical_count > 0 {
            overall_status = "critical";
        } elif degraded_count > 0 {
            overall_status = "degraded";
        }

        report {
            "overall_status": overall_status,
            "summary": {
                "total_services": total,
                "healthy": healthy_count,
                "degraded": degraded_count,
                "critical": critical_count
            },
            "services": service_reports,
            "checked_at": ts
        };
        disengage;
    }
}
