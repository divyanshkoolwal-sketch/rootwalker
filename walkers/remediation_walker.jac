import from utils.analyzers { generate_remediation }
import from models.topology { Service, DependsOn }
import from datetime { datetime }

"""Walker that starts at the identified root cause service, traverses forward
through the dependency graph, and generates a comprehensive recovery plan
for each affected service."""
walker generate_recovery_plan {
    has root_cause_service: str;
    has failure_description: str = "";
    has incident_id: str = "";

    # Internal traversal state
    has visited: list = [];
    has service_plans: list = [];
    has causal_chain: list = [];

    class __specs__ {
        has methods: list = ["post"];
        has auth: bool = False;
    }

    can run with `root entry {
        # Find the root cause service to start traversal
        found = False;
        for svc in [-->(`?Service)] {
            if svc.name == self.root_cause_service {
                visit svc;
                found = True;
            }
        }
        if not found {
            report {"error": f"Root cause service '{self.root_cause_service}' not found"};
        }
    }

    can plan_service with Service entry {
        # Avoid revisiting
        if here.name in self.visited {
            return;
        }
        self.visited.append(here.name);

        # Build causal chain context
        self.causal_chain.append({
            "service": here.name,
            "service_type": here.service_type,
            "status": here.status
        });

        # Generate remediation steps for this service (with fallback)
        steps = [];
        try {
            steps = generate_remediation(
                root_cause_service=self.root_cause_service,
                root_cause_type=here.service_type,
                causal_chain=self.causal_chain,
                failure_description=self.failure_description if here.name == self.root_cause_service
                    else f"Downstream impact from '{self.root_cause_service}': {self.failure_description}"
            );
        } except Exception as e {
            steps = [
                f"1. Investigate {here.name} immediately",
                f"2. Check logs on {here.name} for errors related to {self.root_cause_service}",
                "3. Restart the affected service if safe to do so",
                "4. Monitor recovery metrics"
            ];
        }

        self.service_plans.append({
            "service": here.name,
            "service_type": here.service_type,
            "current_status": here.status,
            "remediation_steps": steps,
            "planned_at": str(datetime.now())
        });

        # Continue traversal forward to services that depend on this one
        visit [-->(`?Service)];
    }

    can finalize with exit {
        report {
            "incident_id": self.incident_id,
            "root_cause_service": self.root_cause_service,
            "failure_description": self.failure_description,
            "services_in_recovery_plan": self.visited,
            "total_services": len(self.visited),
            "recovery_plans": self.service_plans,
            "causal_chain": self.causal_chain,
            "generated_at": str(datetime.now())
        };
    }
}
