"""
Codebase scanner — extracts service topology from a user-uploaded project.

Detects services and dependencies from:
  - docker-compose.yml / docker-compose.yaml
  - Kubernetes manifests (Service, Deployment resources)
  - .env files and environment variable URLs
  - Source code HTTP client calls (requests, axios, fetch, httpx, got)
  - Database connection strings (postgres, mysql, mongodb, redis, amqp)
  - package.json, pyproject.toml for service naming

Input : base64-encoded ZIP of the project directory
Output: dict { services: [...], dependencies: [...], scan_summary: {...} }
"""

import base64, io, zipfile, tempfile, re, os, json
from pathlib import Path

try:
    import yaml
    YAML_OK = True
except ImportError:
    YAML_OK = False


# ── Keyword lists for type inference ─────────────────────────────────────────

_DB_KW    = {'postgres', 'postgresql', 'mysql', 'mariadb', 'mongodb', 'mongo',
             'sqlite', 'db', 'database', 'rds', 'aurora', 'dynamodb', 'cassandra',
             'cockroach', 'clickhouse', 'mssql', 'sqlserver'}
_CACHE_KW = {'redis', 'memcached', 'cache', 'valkey'}
_QUEUE_KW = {'rabbitmq', 'kafka', 'nats', 'activemq', 'sqs', 'pubsub',
             'queue', 'mq', 'broker', 'pulsar', 'celery'}
_GW_KW    = {'gateway', 'nginx', 'traefik', 'kong', 'envoy', 'haproxy',
             'proxy', 'ingress', 'loadbalancer', 'lb', 'api-gw', 'apigw'}
_SEARCH_KW = {'elasticsearch', 'elastic', 'opensearch', 'solr', 'meilisearch'}

_PROTO_MAP = {
    'postgres': 'tcp', 'postgresql': 'tcp', 'mysql': 'tcp', 'mariadb': 'tcp',
    'mongodb': 'tcp', 'redis': 'redis', 'memcached': 'tcp',
    'rabbitmq': 'amqp', 'kafka': 'tcp', 'nats': 'tcp',
    'http': 'http', 'https': 'https', 'grpc': 'grpc',
    'amqp': 'amqp', 'smtp': 'tcp', 'elasticsearch': 'http',
}

_SKIP_DIRS = {'node_modules', '.git', '__pycache__', '.venv', 'venv',
              'vendor', 'dist', 'build', '.next', 'target', '.gradle',
              'coverage', '.nyc_output', '.cache'}

_CODE_EXTS = {'.py', '.js', '.ts', '.jsx', '.tsx', '.go', '.java', '.rb',
              '.cs', '.php', '.rs', '.kt', '.swift', '.scala'}

# Regex for HTTP calls in source code
_HTTP_RE = [
    re.compile(r'''(?:requests|httpx)\s*\.\s*(?:get|post|put|patch|delete|request)\s*\(\s*[f"']([^'")\s]+)'''),
    re.compile(r'''axios\s*\.\s*(?:get|post|put|patch|delete)\s*\(\s*[`"']([^`'")\s]+)'''),
    re.compile(r'''fetch\s*\(\s*[`"']([^`'")\s]+)'''),
    re.compile(r'''got\s*\.\s*(?:get|post|put|delete)\s*\(\s*[`"']([^`'")\s]+)'''),
    re.compile(r'''urllib[.\w]*\.(?:urlopen|request)\s*\(\s*[f"']([^'")\s]+)'''),
    re.compile(r'''new\s+URL\s*\(\s*[`"']([^`'")\s]+)'''),
    re.compile(r'''http\.(?:get|post|request)\s*\(\s*[`"']([^`'")\s]+)'''),
]

# Regex for connection strings
_CONN_RE = re.compile(
    r'((?:postgres(?:ql)?|mysql|mongodb(?:\+srv)?|redis|amqp|kafka|nats|elasticsearch|grpc)://[^\s\'"<>]+)',
    re.IGNORECASE
)

# Regex for env var URLs
_ENV_URL_RE = re.compile(
    r'^([A-Z][A-Z0-9_]*)_(?:URL|HOST|URI|DSN|ADDR|ADDRESS|ENDPOINT)\s*=\s*(.+)$',
    re.IGNORECASE
)


# ── Public entry point ────────────────────────────────────────────────────────

def scan_codebase(zip_b64: str) -> dict:
    """Decode a base64 ZIP, extract it, and return the scanned topology."""
    try:
        zip_bytes = base64.b64decode(zip_b64)
    except Exception as e:
        return {"error": f"Invalid base64 data: {e}", "services": [], "dependencies": []}

    try:
        zf = zipfile.ZipFile(io.BytesIO(zip_bytes))
    except zipfile.BadZipFile as e:
        return {"error": f"Invalid ZIP file: {e}", "services": [], "dependencies": []}

    with tempfile.TemporaryDirectory() as tmpdir:
        zf.extractall(tmpdir)
        zf.close()
        return _scan_directory(Path(tmpdir))


# ── Directory scanner ─────────────────────────────────────────────────────────

def _scan_directory(root: Path) -> dict:
    services: dict[str, dict] = {}   # name → service dict
    dependencies: list[dict] = []
    sources_used: list[str] = []

    # 1. docker-compose (highest confidence)
    for dc in root.rglob('docker-compose*.yml'):
        if not _in_skip_dir(dc, root):
            _parse_docker_compose(dc, services, dependencies)
            sources_used.append(str(dc.relative_to(root)))

    for dc in root.rglob('docker-compose*.yaml'):
        if not _in_skip_dir(dc, root):
            _parse_docker_compose(dc, services, dependencies)
            sources_used.append(str(dc.relative_to(root)))

    # 2. Kubernetes manifests
    for kf in list(root.rglob('*.yaml')) + list(root.rglob('*.yml')):
        if _in_skip_dir(kf, root) or 'docker-compose' in kf.name:
            continue
        changed = _parse_k8s(kf, services, dependencies)
        if changed:
            sources_used.append(str(kf.relative_to(root)))

    # 3. .env files — pick up connection URLs
    for ef in root.rglob('.env*'):
        if not _in_skip_dir(ef, root):
            _parse_env_file(ef, services, dependencies)

    # 4. package.json / pyproject.toml — register service names
    for pj in root.rglob('package.json'):
        if not _in_skip_dir(pj, root):
            _parse_package_json(pj, root, services)

    for pp in root.rglob('pyproject.toml'):
        if not _in_skip_dir(pp, root):
            _parse_pyproject(pp, root, services)

    # 5. Source code — HTTP calls and connection strings
    for cf in _iter_code_files(root):
        _scan_source_file(cf, root, services, dependencies)

    # Deduplicate dependencies
    seen_deps = set()
    deduped = []
    for dep in dependencies:
        key = (dep['source'], dep['target'])
        if key not in seen_deps and dep['source'] != dep['target']:
            seen_deps.add(key)
            deduped.append(dep)

    # Filter deps that reference known services only
    known = set(services.keys())
    deduped = [d for d in deduped if d['source'] in known and d['target'] in known]

    return {
        "services": list(services.values()),
        "dependencies": deduped,
        "scan_summary": {
            "total_services": len(services),
            "total_dependencies": len(deduped),
            "sources_scanned": sources_used,
        }
    }


# ── docker-compose parser ─────────────────────────────────────────────────────

def _parse_docker_compose(path: Path, services: dict, deps: list):
    if not YAML_OK:
        return
    try:
        with open(path) as f:
            data = yaml.safe_load(f)
        if not data or 'services' not in data:
            return
    except Exception:
        return

    svc_map = data.get('services', {}) or {}
    all_names = set(svc_map.keys())

    for svc_name, cfg in svc_map.items():
        if not cfg:
            cfg = {}
        stype = _infer_type(svc_name, cfg.get('image', '') or '')
        image = cfg.get('image', '') or ''
        ports = cfg.get('ports', []) or []

        if svc_name not in services:
            services[svc_name] = {
                "name": svc_name,
                "service_type": stype,
                "metadata": {
                    "image": image,
                    "ports": [str(p) for p in ports],
                    "source": "docker-compose",
                }
            }

        # depends_on
        do = cfg.get('depends_on') or {}
        if isinstance(do, list):
            dep_names = do
        elif isinstance(do, dict):
            dep_names = list(do.keys())
        else:
            dep_names = []

        for dep in dep_names:
            if dep in all_names:
                deps.append({
                    "source": svc_name,
                    "target": dep,
                    "protocol": _proto_for(dep, cfg),
                    "description": f"{svc_name} → {dep} (docker-compose depends_on)"
                })

        # Environment variable URLs
        env = cfg.get('environment') or {}
        if isinstance(env, dict):
            env_items = env.items()
        elif isinstance(env, list):
            env_items = (item.split('=', 1) for item in env if '=' in item)
            env_items = ((k.strip(), v.strip()) for k, v in env_items)
        else:
            env_items = []

        for key, val in env_items:
            if not isinstance(val, str):
                continue
            _extract_conn_deps(svc_name, val, all_names, deps)


# ── Kubernetes parser ─────────────────────────────────────────────────────────

def _parse_k8s(path: Path, services: dict, deps: list) -> bool:
    if not YAML_OK:
        return False
    try:
        with open(path) as f:
            docs = list(yaml.safe_load_all(f))
    except Exception:
        return False

    changed = False
    for doc in docs:
        if not isinstance(doc, dict):
            continue
        kind = doc.get('kind', '')
        meta = doc.get('metadata', {}) or {}
        name = meta.get('name', '')
        if not name:
            continue

        if kind == 'Service':
            spec = doc.get('spec', {}) or {}
            ports = spec.get('ports', []) or []
            stype = _infer_type(name, '')
            if name not in services:
                services[name] = {
                    "name": name,
                    "service_type": stype,
                    "metadata": {
                        "source": "kubernetes",
                        "ports": [str(p.get('port', '')) for p in ports if isinstance(p, dict)],
                    }
                }
                changed = True

        elif kind in ('Deployment', 'StatefulSet', 'DaemonSet'):
            # Register service if not already known
            app_name = (meta.get('labels', {}) or {}).get('app', name)
            stype = _infer_type(app_name, '')
            if app_name not in services:
                services[app_name] = {
                    "name": app_name,
                    "service_type": stype,
                    "metadata": {"source": "kubernetes"}
                }
                changed = True

            # Scan env vars in containers
            spec = doc.get('spec', {}) or {}
            template = spec.get('template', {}) or {}
            pod_spec = template.get('spec', {}) or {}
            containers = pod_spec.get('containers', []) or []
            for container in containers:
                for env in (container.get('env', []) or []):
                    val = env.get('value', '')
                    if val and isinstance(val, str):
                        _extract_conn_deps(app_name, val, set(services.keys()), deps)

    return changed


# ── .env file parser ──────────────────────────────────────────────────────────

def _parse_env_file(path: Path, services: dict, deps: list):
    # Infer owning service from parent directory name
    owner = _dir_service_name(path.parent, services)
    try:
        content = path.read_text(errors='ignore')
    except Exception:
        return

    for line in content.splitlines():
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        m = _ENV_URL_RE.match(line)
        if m:
            val = m.group(2).strip().strip('"\'')
            _extract_conn_deps(owner or '__env__', val, set(services.keys()), deps)

        # Also grab raw connection strings
        for m in _CONN_RE.finditer(line):
            url = m.group(1)
            target = _service_from_url(url, set(services.keys()))
            if target and owner and owner != target:
                deps.append({
                    "source": owner,
                    "target": target,
                    "protocol": _proto_from_url(url),
                    "description": f"Connection string in {path.name}"
                })


# ── package.json / pyproject.toml ─────────────────────────────────────────────

def _parse_package_json(path: Path, root: Path, services: dict):
    try:
        data = json.loads(path.read_text())
    except Exception:
        return
    name = data.get('name', '')
    if not name:
        return
    # Normalise scoped package names
    name = name.split('/')[-1]
    if name not in services:
        stype = _infer_type(name, '')
        services[name] = {
            "name": name,
            "service_type": stype,
            "metadata": {
                "source": "package.json",
                "version": data.get('version', ''),
                "path": str(path.parent.relative_to(root)),
            }
        }


def _parse_pyproject(path: Path, root: Path, services: dict):
    try:
        content = path.read_text()
    except Exception:
        return
    m = re.search(r'^\s*name\s*=\s*["\']([^"\']+)["\']', content, re.MULTILINE)
    if not m:
        return
    name = m.group(1)
    if name not in services:
        stype = _infer_type(name, '')
        services[name] = {
            "name": name,
            "service_type": stype,
            "metadata": {
                "source": "pyproject.toml",
                "path": str(path.parent.relative_to(root)),
            }
        }


# ── Source code scanner ───────────────────────────────────────────────────────

def _scan_source_file(path: Path, root: Path, services: dict, deps: list):
    owner = _dir_service_name(path.parent, services)
    if not owner:
        return
    try:
        content = path.read_text(errors='ignore')
    except Exception:
        return

    known = set(services.keys())

    # HTTP calls
    for pattern in _HTTP_RE:
        for m in pattern.finditer(content):
            url = m.group(1)
            target = _service_from_url(url, known)
            if target and target != owner:
                deps.append({
                    "source": owner,
                    "target": target,
                    "protocol": "https" if url.startswith("https") else "http",
                    "description": f"HTTP call in {path.name}"
                })

    # Connection strings
    for m in _CONN_RE.finditer(content):
        url = m.group(1)
        target = _service_from_url(url, known)
        if target and target != owner:
            deps.append({
                "source": owner,
                "target": target,
                "protocol": _proto_from_url(url),
                "description": f"Connection string in {path.name}"
            })


# ── Helpers ───────────────────────────────────────────────────────────────────

def _infer_type(name: str, image: str) -> str:
    combined = (name + ' ' + image).lower()
    if any(k in combined for k in _CACHE_KW):
        return 'cache'
    if any(k in combined for k in _DB_KW):
        return 'database'
    if any(k in combined for k in _QUEUE_KW):
        return 'queue'
    if any(k in combined for k in _GW_KW):
        return 'gateway'
    if any(k in combined for k in _SEARCH_KW):
        return 'search'
    return 'service'


def _proto_for(dep_name: str, cfg: dict) -> str:
    name_lower = dep_name.lower()
    for key, proto in _PROTO_MAP.items():
        if key in name_lower:
            return proto
    # Check ports in cfg
    ports = cfg.get('ports', []) or []
    for p in ports:
        ps = str(p).split(':')[-1]
        if ps in ('5432', '3306', '27017'):
            return 'tcp'
        if ps in ('6379',):
            return 'redis'
        if ps in ('5672', '15672'):
            return 'amqp'
    return 'http'


def _proto_from_url(url: str) -> str:
    scheme = url.split('://')[0].lower()
    return _PROTO_MAP.get(scheme, scheme or 'http')


def _service_from_url(url: str, known: set) -> str | None:
    """Try to match a URL to a known service name."""
    url_lower = url.lower()
    # Direct name match in hostname
    for name in known:
        if name.lower() in url_lower:
            return name
    # Try scheme match to infer infra services
    scheme = url.split('://')[0].lower() if '://' in url else ''
    if scheme in ('postgres', 'postgresql'):
        for name in known:
            if 'postgres' in name.lower() or 'db' in name.lower():
                return name
    if scheme == 'redis':
        for name in known:
            if 'redis' in name.lower() or 'cache' in name.lower():
                return name
    if scheme == 'amqp':
        for name in known:
            if 'rabbit' in name.lower() or 'mq' in name.lower():
                return name
    if scheme == 'mongodb':
        for name in known:
            if 'mongo' in name.lower() or 'db' in name.lower():
                return name
    return None


def _extract_conn_deps(source: str, val: str, known: set, deps: list):
    for m in _CONN_RE.finditer(val):
        url = m.group(1)
        target = _service_from_url(url, known)
        if target and target != source:
            deps.append({
                "source": source,
                "target": target,
                "protocol": _proto_from_url(url),
                "description": f"Connection string → {target}"
            })


def _dir_service_name(directory: Path, services: dict) -> str | None:
    """Walk up the directory tree looking for a matching service name."""
    parts = directory.parts
    for part in reversed(parts):
        name_lower = part.lower()
        for svc_name in services:
            if svc_name.lower() == name_lower or svc_name.lower().replace('-', '') == name_lower.replace('-', ''):
                return svc_name
    return None


def _in_skip_dir(path: Path, root: Path) -> bool:
    try:
        rel = path.relative_to(root)
        return any(part in _SKIP_DIRS for part in rel.parts)
    except ValueError:
        return False


def _iter_code_files(root: Path):
    for path in root.rglob('*'):
        if path.suffix in _CODE_EXTS and path.is_file() and not _in_skip_dir(path, root):
            yield path
