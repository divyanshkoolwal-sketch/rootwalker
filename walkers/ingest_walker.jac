import from utils.codebase_scanner { scan_codebase }
import from models.topology { Service, DependsOn }
import from datetime { datetime }
import from jaclang.lib { destroy }

"""Walker that accepts a base64-encoded ZIP of a user's project,
scans it for services and inter-service dependencies, then seeds
the RootWalker topology graph with the discovered nodes and edges."""
walker ingest_codebase {
    has zip_b64: str;
    has clear_existing: bool = True;

    class __specs__ {
        has methods: list = ["post"];
        has auth: bool = False;
    }

    can run with `root entry {
        # Run the Python codebase scanner
        result = scan_codebase(self.zip_b64);

        if "error" in result {
            report {"error": result["error"]};
            disengage;
        }

        scanned_services = result.get("services", []);
        scanned_deps     = result.get("dependencies", []);
        summary          = result.get("scan_summary", {});

        if len(scanned_services) == 0 {
            report {
                "error": "No services detected. Make sure your ZIP contains a docker-compose.yml, Kubernetes manifests, or source code with HTTP/DB connections.",
                "scan_summary": summary
            };
            disengage;
        }

        # Optionally wipe existing topology
        if self.clear_existing {
            for svc in [-->(`?Service)] {
                destroy(svc);
            }
        }

        # Collect existing service names (for upsert logic)
        existing_names = [];
        for svc in [-->(`?Service)] {
            existing_names.append(svc.name);
        }

        # Create Service nodes
        ts = str(datetime.now());
        created_services = [];
        service_nodes = {};   # name → node ref (held in graph)

        for svc_data in scanned_services {
            svc_name = svc_data.get("name", "");
            if svc_name == "" {
                continue;
            }
            if svc_name in existing_names {
                # Find and store ref to existing node
                for existing in [-->(`?Service)] {
                    if existing.name == svc_name {
                        service_nodes[svc_name] = existing;
                    }
                }
                continue;
            }

            new_svc = here ++> Service(
                name=svc_name,
                service_type=svc_data.get("service_type", "service"),
                status="healthy",
                metadata=svc_data.get("metadata", {}),
                logs=[],
                metrics={},
                created_at=ts
            );
            service_nodes[svc_name] = new_svc;
            created_services.append(svc_name);
        }

        # Re-scan graph to populate service_nodes for pre-existing services
        for existing in [-->(`?Service)] {
            if existing.name not in service_nodes {
                service_nodes[existing.name] = existing;
            }
        }

        # Create DependsOn edges
        created_deps = [];
        for dep in scanned_deps {
            src_name = dep.get("source", "");
            tgt_name = dep.get("target", "");
            if src_name not in service_nodes or tgt_name not in service_nodes {
                continue;
            }
            src_node = service_nodes[src_name];
            tgt_node = service_nodes[tgt_name];
            src_node +>:DependsOn(
                protocol=dep.get("protocol", "http"),
                description=dep.get("description", ""),
                latency_ms=0.0,
                error_rate=0.0
            ):+> tgt_node;
            created_deps.append({
                "source": src_name,
                "target": tgt_name,
                "protocol": dep.get("protocol", "http")
            });
        }

        report {
            "message": "Codebase ingested successfully",
            "services_created": len(created_services),
            "dependencies_created": len(created_deps),
            "services": created_services,
            "dependencies": created_deps,
            "scan_summary": summary
        };
        disengage;
    }
}
