# RootWalker

AI-powered incident root cause analysis using graph-native walkers. Built with [Jac](https://www.jac-lang.org/) (jaclang 0.9.0) and [jac-cloud](https://github.com/Jaseci-Labs/jac-cloud).

RootWalker models your microservice architecture as a graph and deploys walkers that traverse backward from a failing service, calling `by llm()` at each hop to identify root causes.

## Architecture

```
api-gateway → auth-service
           → order-service → postgres-db
                           → redis-cache
                           → rabbitmq
                           → inventory-service
                           → payment-service
```

Walker traversal follows `DependsOn` edges (dependent → dependency) to find the root cause. When LLM is unavailable, rule-based heuristics kick in as fallback.

## Prerequisites

- Python 3.13
- `jaclang>=0.9.0`, `jac-cloud>=0.1.0`, `byllm>=0.4.0`

## Setup

```bash
python3.13 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

Optionally set your OpenAI key for full LLM-powered analysis:

```bash
export OPENAI_API_KEY=sk-...
```

Without the key, rule-based heuristics are used automatically.

## Running

```bash
source .venv/bin/activate
PYTHONPATH=. jac serve main.jac --port 8000
```

The API is now available at `http://localhost:8000`.

## Usage

### 1. Seed demo topology

```bash
curl -X POST http://localhost:8000/walker/seed_demo -H "Content-Type: application/json" -d '{}'
```

Creates 10 e-commerce services with realistic logs showing a postgres-db connection pool exhaustion incident.

### 2. Run root cause analysis

```bash
curl -X POST http://localhost:8000/walker/analyze_incident \
  -H "Content-Type: application/json" \
  -d '{"trigger_service": "api-gateway", "error_message": "Gateway timeout 504"}'
```

Returns a full incident report with:
- `root_cause`: identified root cause service + description
- `causal_chain`: ordered list of services traversed with status and reasoning
- `assessments`: per-service health assessments with confidence scores
- `remediation_steps`: suggested recovery actions
- `summary`: human-readable incident summary

### 3. Generate recovery plan

```bash
curl -X POST http://localhost:8000/walker/generate_recovery_plan \
  -H "Content-Type: application/json" \
  -d '{"root_cause_service": "order-service", "failure_description": "DB connection pool exhausted"}'
```

### 4. List all incidents

```bash
curl http://localhost:8000/walker/list_incidents
```

### 5. View topology

```bash
curl http://localhost:8000/walker/get_topology
```

### 6. Open the dashboard

Open `frontend/index.html` in your browser. Point it at `http://localhost:8000`.

## API Reference

| Method | Endpoint | Description |
|--------|----------|-------------|
| POST | `/walker/seed_demo` | Seed demo e-commerce topology |
| POST | `/walker/analyze_incident` | Run AI-powered RCA |
| POST | `/walker/generate_recovery_plan` | Generate per-service recovery plan |
| GET | `/walker/list_incidents` | List all stored incidents |
| POST | `/walker/add_service` | Add a service node |
| POST | `/walker/add_dependency` | Add a dependency edge |
| GET | `/walker/get_topology` | Get full topology graph |
| POST | `/walker/ingest_logs` | Push logs to a service |
| POST | `/walker/update_metrics` | Update service metrics |
| GET | `/walker/health_check` | API health check |

## How It Works

1. Services and their dependencies are stored as nodes and edges in a Jac graph (persisted via jac-cloud's LocalDB)
2. When `analyze_incident` is called, the walker starts at the trigger service and traverses its `DependsOn` edges
3. At each node, `assess_node_health()` is called — either via LLM (`by llm()` with gpt-4o-mini) or rule-based heuristics
4. Services are classified as `healthy`, `victim`, `degraded`, or `root_cause`
5. Traversal stops on `healthy` branches and records `root_cause` when found
6. `compile_report` fires when traversal completes, generating remediation steps and a summary

## Project Structure

```
rootwalker/
├── main.jac                    # Entry point
├── models/
│   ├── topology.jac            # Service node, DependsOn edge
│   └── incidents.jac           # IncidentNode, NodeAssessment, IncidentOf
├── utils/
│   └── analyzers.jac           # LLM functions (assess_node_health, etc.)
├── walkers/
│   ├── topology_walker.jac     # CRUD walkers for services/dependencies
│   ├── incident_walker.jac     # Core RCA walker
│   ├── remediation_walker.jac  # Recovery plan walker
│   └── health_walker.jac       # Health check
├── frontend/
│   └── index.html              # D3.js force-directed graph dashboard
└── requirements.txt
```
