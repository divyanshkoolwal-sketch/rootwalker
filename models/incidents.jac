"""Stores the result of analyzing a single node during traversal."""
obj NodeAssessment {
    has service_name: str;
    has status: str;
    has confidence: float;
    has reasoning: str;
    has evidence: list[str] = [];
    has timestamp: str = "";
}

"""Stores an incident record on the graph for persistence."""
node IncidentNode {
    has incident_id: str;
    has trigger_service: str;
    has error_message: str = "";
    has report: dict = {};
    has status: str = "open";
    has created_at: str = "";
}

edge IncidentOf {}
