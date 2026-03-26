import from byllm.llm { Model }
import from models.incidents { NodeAssessment }

glob llm = Model("gpt-4o-mini");

"""Analyze service logs and metrics to determine if this service is the root cause of a downstream incident.

Context:
- You are analyzing a service in a microservice architecture during an incident investigation.
- The downstream_evidence contains findings from services that depend on this one.
- The logs contain recent log entries from this specific service.
- The metrics contain current performance data for this service.

Assessment rules:
- "root_cause": This service has clear errors/failures that explain the downstream impact. High confidence (0.8-1.0).
- "degraded": This service shows problems but they may be symptoms, not causes. Medium confidence (0.5-0.8).
- "victim": This service is affected but the cause is upstream. Continue investigation. Low-medium confidence.
- "healthy": No issues found. This branch of investigation can stop.

Return a structured assessment with specific log evidence."""
def assess_node_health(
    service_name: str,
    service_type: str,
    logs: list,
    metrics: dict,
    downstream_evidence: str,
    connected_services: list
) -> NodeAssessment by llm();

"""Given an identified root cause and the causal chain of affected services,
generate specific, actionable remediation steps.

The steps should be ordered by priority:
1. Immediate mitigation (stop the bleeding)
2. Root cause fix
3. Prevention measures

Be specific to the service type and the nature of the failure.
Return a list of 5-7 actionable steps."""
def generate_remediation(
    root_cause_service: str,
    root_cause_type: str,
    causal_chain: list,
    failure_description: str
) -> list[str] by llm();

"""Generate a concise, human-readable summary of the incident
suitable for a post-incident report or Slack notification.
Be specific about what failed, what was affected, and how it was resolved."""
def summarize_incident(
    root_cause: str,
    causal_chain: list,
    remediation_steps: list,
    total_services_affected: int
) -> str by llm();
