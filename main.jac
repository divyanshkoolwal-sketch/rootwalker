import from models.topology { Service, DependsOn }
import from models.incidents { NodeAssessment, IncidentNode, IncidentOf }
import from utils.analyzers { assess_node_health, generate_remediation, summarize_incident }
import from walkers.topology_walker { add_service, list_services, add_dependency, get_topology, ingest_logs, update_metrics, remove_service, seed_demo }
import from walkers.incident_walker { analyze_incident, list_incidents }
import from walkers.health_walker { health_check }
import from walkers.remediation_walker { generate_recovery_plan }
import from walkers.ingest_walker { ingest_codebase }
import from walkers.scenarios_walker { seed_scenario }

with entry:__main__ {
    import sys;
    print("RootWalker API server starting...");
    print("Documentation at http://localhost:8000/docs");
}
