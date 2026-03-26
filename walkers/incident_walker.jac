import from utils.analyzers { assess_node_health, generate_remediation, summarize_incident }
import from models.topology { Service, DependsOn }
import from models.incidents { NodeAssessment, IncidentNode, IncidentOf }
import sys;
import from datetime { datetime }

"""Walker that performs AI-driven root cause analysis by traversing the
service dependency graph backward from a trigger service."""
walker analyze_incident {
    has trigger_service: str;
    has error_message: str = "";
    has incident_id: str = "";

    # Internal state
    has visited: list = [];
    has causal_chain: list = [];
    has root_cause_found: bool = False;
    has root_cause_service: str = "";
    has root_cause_type: str = "";
    has root_cause_description: str = "";
    has assessments: dict = {};

    class __specs__ {
        has methods: list = ["post"];
        has auth: bool = False;
    }

    can init_analysis with `root entry {
        # Generate incident ID if not provided
        if self.incident_id == "" {
            self.incident_id = f"INC-{str(datetime.now().timestamp()).replace('.', '')[:13]}";
        }
        # Find the trigger service and start traversal
        found = False;
        for svc in [-->(`?Service)] {
            if svc.name == self.trigger_service {
                visit svc;
                found = True;
            }
        }
        if not found {
            report {"error": f"Trigger service '{self.trigger_service}' not found"};
        }
    }

    can analyze_node with Service entry {
        # Skip already-visited nodes to avoid cycles
        if here.name in self.visited {
            return;
        }
        # Stop propagating if root cause already identified
        if self.root_cause_found {
            return;
        }

        self.visited.append(here.name);

        # Build downstream evidence string from already-visited services
        downstream_parts = [];
        for entry in self.causal_chain {
            downstream_parts.append(
                f"Service '{entry['service']}' (status: {entry['status']}, confidence: {entry['confidence']}): {entry['reasoning']}"
            );
        }
        downstream_evidence = "\n".join(downstream_parts) if len(downstream_parts) > 0 else "No downstream evidence yet — this is the first service analyzed.";

        # Gather names of services this node depends on
        connected_services = [];
        for dep in [-->(`?Service)] {
            connected_services.append(dep.name);
        }

        # Call the LLM analyzer with rule-based fallback
        assessment = None;
        try {
            assessment = assess_node_health(
                service_name=here.name,
                service_type=here.service_type,
                logs=here.logs,
                metrics=here.metrics,
                downstream_evidence=downstream_evidence,
                connected_services=connected_services
            );
        } except Exception as e {
            # Fallback: rule-based heuristics when LLM is unavailable
            error_rate = here.metrics.get("error_rate", 0) if here.metrics else 0;
            cpu = here.metrics.get("cpu", 0) if here.metrics else 0;
            error_logs = [l for l in here.logs if l.get("level") == "ERROR"] if here.logs else [];
            upstream_count = len(connected_services);

            status = "healthy";
            confidence = 0.7;
            reasoning = f"Rule-based analysis (LLM unavailable: {str(e)[:50]}).";
            evidence = [];

            if error_rate > 30 or cpu > 90 {
                if upstream_count == 0 or error_rate > 40 {
                    status = "root_cause";
                    confidence = 0.85;
                    reasoning = f"High error rate ({error_rate}%) with no clear upstream dependency — likely root cause.";
                    evidence = [l.get("msg", "") for l in error_logs[:3]];
                } else {
                    status = "degraded";
                    confidence = 0.65;
                    reasoning = f"Elevated error rate ({error_rate}%) but may be downstream effect.";
                }
            } elif error_rate > 5 or len(error_logs) > 3 {
                status = "victim";
                confidence = 0.6;
                reasoning = f"Service shows errors ({len(error_logs)} ERROR logs) but appears to be a victim of upstream failures.";
            }

            assessment = NodeAssessment(
                service_name=here.name,
                status=status,
                confidence=confidence,
                reasoning=reasoning,
                evidence=evidence
            );
        }

        # Stamp timestamp on assessment
        assessment.timestamp = str(datetime.now());

        # Store assessment
        self.assessments[here.name] = {
            "service_name": assessment.service_name,
            "status": assessment.status,
            "confidence": assessment.confidence,
            "reasoning": assessment.reasoning,
            "evidence": assessment.evidence,
            "timestamp": assessment.timestamp
        };

        # Add to causal chain
        self.causal_chain.append({
            "service": here.name,
            "service_type": here.service_type,
            "status": assessment.status,
            "confidence": assessment.confidence,
            "reasoning": assessment.reasoning
        });

        if assessment.status == "root_cause" {
            # Found the root cause — record it; exit fires naturally when queue empties
            self.root_cause_found = True;
            self.root_cause_service = here.name;
            self.root_cause_type = here.service_type;
            self.root_cause_description = assessment.reasoning;
            here.status = "critical";
        } elif assessment.status == "healthy" {
            # This branch is clean — don't visit further up the chain
        } else {
            # degraded or victim — continue traversing dependencies (what this service depends on)
            visit [-->(`?Service)];
        }
    }

    can compile_report with exit {
        if not self.root_cause_found {
            report {
                "incident_id": self.incident_id,
                "status": "inconclusive",
                "message": "Root cause not definitively identified within the traversal depth",
                "trigger_service": self.trigger_service,
                "services_analyzed": self.visited,
                "causal_chain": self.causal_chain,
                "assessments": self.assessments
            };
            return;
        }

        # Generate remediation steps using LLM (with fallback)
        remediation_steps = [];
        try {
            remediation_steps = generate_remediation(
                root_cause_service=self.root_cause_service,
                root_cause_type=self.root_cause_type,
                causal_chain=self.causal_chain,
                failure_description=self.root_cause_description
            );
        } except Exception as e {
            remediation_steps = [
                f"1. Investigate {self.root_cause_service} immediately",
                f"2. Check error logs on {self.root_cause_service} for root cause details",
                "3. Scale up resources or restart the affected service",
                "4. Monitor dependent services for recovery",
                "5. Add alerting for early detection in the future"
            ];
        }

        # Generate human-readable incident summary (with fallback)
        summary = "";
        try {
            summary = summarize_incident(
                root_cause=self.root_cause_service,
                causal_chain=self.causal_chain,
                remediation_steps=remediation_steps,
                total_services_affected=len(self.visited)
            );
        } except Exception as e {
            affected = ", ".join([entry["service"] for entry in self.causal_chain]);
            summary = f"Incident triggered at {self.trigger_service}. Root cause identified as {self.root_cause_service}. Affected services: {affected}. {len(self.visited)} services analyzed.";
        }

        # Build final report
        final_report = {
            "incident_id": self.incident_id,
            "status": "resolved",
            "trigger_service": self.trigger_service,
            "error_message": self.error_message,
            "root_cause": {
                "service": self.root_cause_service,
                "service_type": self.root_cause_type,
                "description": self.root_cause_description
            },
            "causal_chain": self.causal_chain,
            "services_analyzed": self.visited,
            "total_services_affected": len(self.visited),
            "assessments": self.assessments,
            "remediation_steps": remediation_steps,
            "summary": summary,
            "created_at": str(datetime.now())
        };

        # Persist incident node on the graph
        incident_node = root ++> IncidentNode(
            incident_id=self.incident_id,
            trigger_service=self.trigger_service,
            error_message=self.error_message,
            report=final_report,
            status="open",
            created_at=str(datetime.now())
        );

        # Link incident to the root cause service
        for svc in [root -->(`?Service)] {
            if svc.name == self.root_cause_service {
                incident_node +>:IncidentOf():+> svc;
            }
        }

        report final_report;
    }
}

"""Walker to list all stored incident records."""
walker list_incidents {
    class __specs__ {
        has methods: list = ["get"];
        has auth: bool = False;
    }

    can fetch with `root entry {
        incidents = [];
        for inc in [-->(`?IncidentNode)] {
            incidents.append({
                "incident_id": inc.incident_id,
                "trigger_service": inc.trigger_service,
                "error_message": inc.error_message,
                "status": inc.status,
                "created_at": inc.created_at,
                "summary": inc.report.get("summary", "") if inc.report else ""
            });
        }
        report {"incidents": incidents, "count": len(incidents)};
        disengage;
    }
}
