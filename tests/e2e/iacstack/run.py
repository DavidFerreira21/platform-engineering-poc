#!/usr/bin/env python3
"""Provisiona um Kind descartável e exercita o IaCStack de ponta a ponta."""
import argparse
import copy
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import uuid

import yaml


ROOT = Path(__file__).resolve().parents[3]
HERE = Path(__file__).resolve().parent
CONTROLLER = ROOT / "control-plane/iacstack/controller"
PIPELINE = ROOT / "workflow-plane/argo-workflows/iacstack"
WORKFLOWS = "argo-workflows"
STACKS = "platform-system"
TARGET = "e2e-target"
SOURCE = "git://fixture-git.argo-workflows.svc.cluster.local/fixture"
BASELINE = "10.81.0.0/16"
CHANGE = "10.82.0.0/16"
EXTERNAL = "10.99.0.0/16"
S3_ENDPOINT = "http://artifact-store.argo-workflows.svc.cluster.local:9000"


def command(*args, data=None, capture=True, check=True):
    process = subprocess.run(
        [str(arg) for arg in args], input=data, text=True,
        capture_output=capture, cwd=ROOT, timeout=900,
    )
    if check and process.returncode:
        raise RuntimeError(f"{' '.join(map(str, args))}: {process.stderr or process.stdout or process.returncode}")
    return process


def require(predicate, message):
    if not predicate:
        raise AssertionError(message)


def configmap(name, namespace, data):
    return {
        "apiVersion": "v1", "kind": "ConfigMap",
        "metadata": {"name": name, "namespace": namespace}, "data": data,
    }


def reference_script():
    script = (PIPELINE / "pipeline.sh").read_text()
    resolver = (HERE / "resolve-local.sh").read_text().rstrip()
    script, resolved = re.subn(r"(?ms)^resolve\(\) \{.*?^\}", lambda _: resolver, script)
    binding = 'bind_state() {\n  [[ "$(bound .binding)" == "kind:e2e-target/$(value .intent.stack)" ]]\n}'
    script, bound = re.subn(r"(?ms)^bind_state\(\) \{.*?^\}", lambda _: binding, script)
    require((resolved, bound) == (1, 1), "Ajuste os pontos de integração do runner local.")
    region = 'export AWS_REGION="$(bound .backend.region)"'
    require(script.count(region) == 1, "Atualize a adaptação local da região do backend.")
    return script.replace(region, "export AWS_REGION=us-east-1")


def parameter(name, global_name=None, path=None):
    return {
        "name": name, "globalName": global_name or name,
        "valueFrom": {"path": path or f"/tmp/{name}", "default": ""},
    }


def independent_template(name, claim, image):
    def task(stage, outputs):
        env = [
            {"name": "INTENT", "value": "{{workflow.parameters.intent}}"},
            {"name": "WORKFLOW", "value": "{{workflow.name}}"},
            {"name": "REQUIRES_CLAIM", "value": str(claim).lower()},
        ]
        if stage == "mutate":
            env.append({"name": "REVISION", "value": "{{workflow.outputs.parameters.fixture-revision}}"})
        return {
            "name": stage, "activeDeadlineSeconds": 180,
            "container": {
                "image": image, "imagePullPolicy": "IfNotPresent",
                "command": ["bash", "/fixture/independent.sh"], "args": [stage], "env": env,
                "volumeMounts": [{"name": "fixture", "mountPath": "/fixture", "readOnly": True}],
            },
            "outputs": {"parameters": outputs},
        }

    stages = ["identify", "request", "mutate"] if claim else ["identify", "mutate"]
    templates = [
        {"name": "run", "steps": [[{"name": stage, "template": stage}] for stage in stages]},
        task("identify", [parameter("resolved-source"), parameter("revision", "fixture-revision")]),
        task("mutate", [parameter("execution-state"), parameter("execution-result")]),
    ]
    if claim:
        templates.append(task("request", [parameter("authorization-request")]))
    return {
        "apiVersion": "argoproj.io/v1alpha1", "kind": "WorkflowTemplate",
        "metadata": {"name": name, "namespace": WORKFLOWS},
        "spec": {
            "entrypoint": "run", "arguments": {"parameters": [{"name": "intent"}]},
            "volumes": [{"name": "fixture", "configMap": {"name": "e2e-fixture"}}],
            "templates": templates,
        },
    }


class Lab:
    def __init__(self, args):
        self.args = args
        self.cluster = f"iacstack-e2e-{uuid.uuid4().hex[:8]}"
        self.diagnostics = Path(args.diagnostics).expanduser().resolve() / self.cluster
        self.kubeconfig = self.diagnostics / "kubeconfig"
        self.created = False
        self.controller_image = f"iacstack-controller:{self.cluster}"
        self.runner_image = f"iacstack-runner:{self.cluster}"
        self.artifacts_image = f"iacstack-artifacts:{self.cluster}"
        self.images_built = False

    def kubectl(self, *args, **kwargs):
        return command("kubectl", "--kubeconfig", self.kubeconfig, *args, **kwargs)

    def apply(self, *resources):
        return self.kubectl("apply", "-f", "-", data=yaml.safe_dump_all(resources))

    def get(self, namespace, kind, name=None, *, missing=False, selector=None):
        args = [kind]
        if name:
            args.append(name)
        if selector:
            args.extend(["-l", selector])
        if missing:
            args.append("--ignore-not-found")
        result = self.kubectl("-n", namespace, "get", *args, "-o", "json").stdout
        return json.loads(result) if result.strip() else None

    def wait(self, message, probe, timeout=None):
        deadline = time.monotonic() + (self.args.timeout if timeout is None else timeout)
        while time.monotonic() < deadline:
            value = probe()
            if value:
                return value
            time.sleep(1)
        raise AssertionError(f"Tempo esgotado: {message}")

    def setup(self):
        for tool in ("docker", "kind", "kubectl", "helm"):
            require(shutil.which(tool), f"Dependência ausente: {tool}")
        command("docker", "info")
        self.diagnostics.mkdir(parents=True, mode=0o700)
        command("docker", "build", "-t", self.controller_image, CONTROLLER, capture=False)
        self.images_built = True
        command("docker", "buildx", "build", "--load", "--build-context", f"iacstack-source={CONTROLLER}",
                "-t", self.runner_image, ROOT / "workflow-plane/terraform-executor", capture=False)

        command("docker", "build", "-f", HERE / "artifacts.Dockerfile", "-t", self.artifacts_image, HERE, capture=False)
        self.created = True
        command("kind", "create", "cluster", "--name", self.cluster, "--kubeconfig", self.kubeconfig,
                "--wait", "180s", capture=False)
        command("kind", "load", "docker-image", self.controller_image, self.runner_image, self.artifacts_image,
                "--name", self.cluster, capture=False)
        for namespace in (WORKFLOWS, STACKS, TARGET, "e2e-state"):
            self.kubectl("create", "namespace", namespace)

        command("helm", "upgrade", "--install", "argo-workflows", "argo-workflows",
                "--repo", "https://argoproj.github.io/argo-helm", "--version", "2.0.18",
                "--kubeconfig", self.kubeconfig, "--namespace", WORKFLOWS,
                "-f", ROOT / "workflow-plane/argo-workflows/helm/values.yaml",
                "--wait", "--timeout", "5m", capture=False)
        self.kubectl("wait", "--for=condition=Established",
                     "crd/workflows.argoproj.io", "crd/workflowtemplates.argoproj.io", "--timeout=180s")

        bundle = yaml.safe_load_all(self.kubectl("kustomize", PIPELINE).stdout)
        docs = [doc for doc in bundle if doc]
        template = next(doc for doc in docs if doc["kind"] == "WorkflowTemplate")
        scripts = next(doc for doc in docs if doc["metadata"]["name"].startswith("iacstack-scripts-"))
        scripts["data"]["pipeline.sh"] = reference_script()

        # O resolver local usa apenas o Git e o backend Kubernetes da fixture.
        unused = {"common", "platform", "profile"}
        spec = template["spec"]
        spec["volumes"] = [volume for volume in spec["volumes"] if volume["name"] not in unused]
        for step in spec["templates"]:
            container = step.get("container", {})
            if container.get("image") == "iacstack-runner:local":
                container["image"] = self.runner_image
            if "volumeMounts" in container:
                container["volumeMounts"] = [v for v in container["volumeMounts"] if v["name"] not in unused]
        expiry = copy.deepcopy(template)
        expiry["metadata"]["name"] = "iacstack-expiry"
        next(step for step in expiry["spec"]["templates"] if step["name"] == "approval")["suspend"]["duration"] = "25s"
        self.apply(*docs, expiry, independent_template("iacstack-independent", False, self.runner_image),
                   independent_template("iacstack-claim", True, self.runner_image),
                   configmap("e2e-fixture", WORKFLOWS, {
                       name: (HERE / name).read_text() for name in ("main.tf", "independent.sh")
                   }))
        services = (HERE / "services.yaml").read_text().replace("iacstack-runner:local", self.runner_image)
        services = services.replace("iacstack-artifacts:local", self.artifacts_image)
        self.kubectl("apply", "-f", "-", data=services)
        for namespace in (TARGET, "e2e-state", STACKS):
            self.kubectl("-n", namespace, "create", "rolebinding", "e2e-executor", "--role=e2e-executor",
                         f"--serviceaccount={WORKFLOWS}:iacstack-executor")
        for deployment in ("artifact-store", "fixture-git"):
            self.kubectl("-n", WORKFLOWS, "rollout", "status", f"deployment/{deployment}", "--timeout=240s")
        self.artifact_command("create-bucket", "--bucket", "iacstack-artifacts")

        self.kubectl("apply", "-f", ROOT / "control-plane/iacstack/crd/iacstack.yaml")
        self.kubectl("wait", "--for=condition=Established", "crd/iacstacks.iacstack.io", "--timeout=120s")
        self.kubectl("apply", "-f", CONTROLLER / "rbac.yaml")
        config = yaml.safe_load((CONTROLLER / "controller-config.yaml").read_text())
        for name, claim in (("iacstack-expiry", True), ("iacstack-independent", False), ("iacstack-claim", True)):
            alias = copy.deepcopy(config["workflows"][0])
            alias.update(name=name, templateRef={"name": name}, contract={"authorization": claim})
            config["workflows"].append(alias)
        deployment = yaml.safe_load((CONTROLLER / "deployment.yaml").read_text())
        deployment["spec"]["replicas"] = 1
        deployment["spec"]["template"]["spec"]["containers"][0]["image"] = self.controller_image
        self.apply(deployment, configmap("iacstack-controller-config", STACKS,
                                        {"controller-config.yaml": yaml.safe_dump(config)}))
        self.kubectl("-n", STACKS, "rollout", "status", "deployment/iacstack-controller", "--timeout=240s")

    def artifact_command(self, subcommand, *args):
        return self.kubectl("-n", WORKFLOWS, "exec", "deployment/fixture-git", "--",
                            "aws", "--endpoint-url", S3_ENDPOINT, "s3api", subcommand, *args).stdout

    def stack(self, name):
        return self.get(STACKS, "iacstack", name, missing=True)

    def execution(self, name):
        return (self.stack(name) or {}).get("status", {}).get("execution", {})

    def workflows(self, name):
        return self.get(WORKFLOWS, "workflow", selector=f"iacstack.io/stack-name={name}")["items"]

    def active_workflow(self, name):
        workflow = self.execution(name).get("workflow")
        return self.get(WORKFLOWS, "workflow", workflow, missing=True) if workflow else None

    def reason(self, name):
        conditions = (self.stack(name) or {}).get("status", {}).get("conditions", [])
        return next((c["reason"] for c in conditions if c["status"] == "True"), None)

    def gate(self, name):
        workflow = self.active_workflow(name)
        if workflow:
            for node_id, node in workflow.get("status", {}).get("nodes", {}).items():
                if node.get("type") == "Suspend" and node.get("phase") == "Running":
                    return workflow["metadata"]["name"], node_id
        return None

    def approval(self, gate, decision, *, check=True):
        workflow, node = gate
        selector = f"id={node},phase=Running"
        self.argo("node", "set", workflow, "--node-field-selector", selector,
                  "--output-parameter", f"approval={decision}", "--phase", "Succeeded", check=check)

    def argo(self, *args, check=True):
        return self.kubectl("-n", WORKFLOWS, "exec", "deployment/argo-workflows-server",
                            "--", "argo", "-n", WORKFLOWS, *args, check=check)

    def new(self, name, *, workflow="iacstack", cidr=BASELINE, mode="run", **spec):
        self.control(name, mode)
        self.apply({
            "apiVersion": "iacstack.io/v1alpha1", "kind": "IaCStack",
            "metadata": {"name": name, "namespace": STACKS},
            "spec": {
                "sourceRef": {"repository": SOURCE, "path": "simulator"},
                "workflowRef": {"name": workflow}, "inputs": {"cidr": cidr}, **spec,
            },
        })

    def control(self, name, mode):
        self.apply(configmap(f"control-{name}", TARGET, {"mode": mode}))

    def patch(self, name, **spec):
        self.kubectl("-n", STACKS, "patch", "iacstack", name, "--type=merge",
                     "-p", json.dumps({"spec": spec}))

    def remove_stack(self, name):
        self.kubectl("-n", STACKS, "delete", "iacstack", name, "--wait=false")

    def retry(self, name, workflow):
        self.kubectl("-n", STACKS, "annotate", "iacstack", name,
                     f"iacstack.io/retry-execution={workflow}", "--overwrite")

    def remove_workflow(self, workflow):
        self.kubectl("-n", WORKFLOWS, "delete", "workflow", workflow, "--cascade=foreground", "--timeout=90s")
        self.wait(f"Pods antigos de {workflow} removidos",
                  lambda: not self.get(WORKFLOWS, "pods", selector=f"workflows.argoproj.io/workflow={workflow}")["items"])

    def cidr(self, name):
        resource = self.get(TARGET, "cm", name, missing=True)
        return json.loads(resource["data"]["network.json"])["vpc"]["cidr"] if resource else None

    def external_change(self, name):
        self.kubectl("-n", TARGET, "patch", "configmap", name, "--type=merge",
                     "-p", json.dumps({"data": {"network.json": json.dumps({"vpc": {"cidr": EXTERNAL}})}}))

    def terminal(self, name, result, *, after=0, reason=None):
        def done():
            run = self.execution(name)
            if (run.get("sequence", 0) > after and run.get("finishedAt") and run.get("result") == result
                    and (reason is None or run.get("reason") == reason)):
                return run
            return None
        return self.wait(f"{name} -> {result} após sequência {after}", done)

    def collect(self):
        if not self.kubeconfig.exists():
            return
        commands = {
            "stacks.yaml": ("-n", STACKS, "get", "iacstacks", "-o", "yaml"),
            "workflows.yaml": ("-n", WORKFLOWS, "get", "workflows", "-o", "yaml"),
            "pods.txt": ("-n", WORKFLOWS, "get", "pods", "-o", "wide"),
            "events.txt": ("get", "events", "-A", "--sort-by=.lastTimestamp"),
            "controller.log": ("-n", STACKS, "logs", "deployment/iacstack-controller", "--tail=1000"),
            "argo.log": ("-n", WORKFLOWS, "logs", "deployment/argo-workflows-workflow-controller", "--tail=1000"),
        }
        for filename, args in commands.items():
            result = self.kubectl("--request-timeout=15s", *args, check=False)
            (self.diagnostics / filename).write_text(result.stdout + result.stderr)
        for pod in self.get(WORKFLOWS, "pods").get("items", []):
            name = pod["metadata"]["name"]
            if "workflows.argoproj.io/workflow" in pod["metadata"].get("labels", {}):
                result = self.kubectl("--request-timeout=15s", "-n", WORKFLOWS, "logs", name, "-c", "main", check=False)
                (self.diagnostics / f"{name}.log").write_text(result.stdout + result.stderr)

    def close(self):
        if self.created and not self.args.keep_cluster:
            command("kind", "delete", "cluster", "--name", self.cluster, "--kubeconfig", self.kubeconfig,
                    capture=False)
            self.kubeconfig.unlink(missing_ok=True)
        if self.images_built:
            command("docker", "image", "rm", self.controller_image, self.runner_image, check=False)


def require_cidr(lab, name, expected):
    actual = lab.cidr(name)
    require(actual == expected, f"{name}: CIDR esperado {expected!r}, obtido {actual!r}")


def review_plan(lab, workflow, *, refresh=False, expected=None):
    run = lab.get(WORKFLOWS, "workflow", workflow)
    status = run["status"]
    node = next(n for n in status["nodes"].values() if n.get("templateName") == "plan" and n.get("type") == "Pod")
    review = next(a for a in node["outputs"]["artifacts"] if a["name"] == "plan-review")
    key = review["s3"]["key"]
    lab.artifact_command("get-object", "--bucket", "iacstack-artifacts", "--key", key, "/tmp/e2e-plan-review")
    plan = lab.kubectl("-n", WORKFLOWS, "exec", "deployment/fixture-git", "--", "cat", "/tmp/e2e-plan-review").stdout
    pods = lab.get(WORKFLOWS, "pods", selector=f"workflows.argoproj.io/workflow={workflow}")["items"]
    pod = next(p["metadata"]["name"] for p in pods
               if p["metadata"].get("annotations", {}).get("workflows.argoproj.io/node-name") == node["name"])
    logs = lab.kubectl("-n", WORKFLOWS, "logs", pod, "-c", "main").stdout
    require(plan.strip() and plan.strip() in logs, "O diff completo do artifact deve estar no log de plan.")
    if refresh:
        require("Refreshing state" in logs, "Plan sem progresso de refresh no log.")
    if expected:
        require(expected in plan, f"Plan não contém {expected!r}.")
    return {p["name"]: p["value"] for p in status["outputs"]["parameters"]}


def governed(lab):
    name = "opa"
    lab.new(name, reconciliation={"driftCheckInterval": "20s"})
    first = lab.terminal(name, "Ready", reason="Verified")
    require((lab.stack(name)["status"].get("claim") or {}).get("workflow") == first["workflow"],
            "AutoApply deve usar o claim.")
    require_cidr(lab, name, BASELINE)
    review_plan(lab, first["workflow"], expected="Plan: 1 to add")
    unchanged = lab.terminal(name, "Ready", after=first["sequence"], reason="NoChanges")
    require(unchanged["trigger"] == "DriftCheck", "Era esperada uma checagem periódica.")
    lab.external_change(name)
    changed = lab.terminal(name, "Ready", after=unchanged["sequence"], reason="Verified")
    require(changed["trigger"] == "DriftCheck" and changed.get("drift"), "Não houve remediação de drift via OPA.")
    require_cidr(lab, name, BASELINE)
    lab.patch(name, inputs={"cidr": CHANGE})
    gate = lab.wait("gate da atualização", lambda: lab.gate(name))
    outputs = review_plan(lab, gate[0], refresh=True, expected="1 to change")
    require("~1" in outputs.get("plan-summary", ""), "A contagem de alterações não chegou ao Argo.")
    require_cidr(lab, name, BASELINE)
    lab.approval(gate, "Approve")
    lab.terminal(name, "Ready", after=changed["sequence"], reason="Verified")
    require_cidr(lab, name, CHANGE)
    lab.external_change(name)
    gate = lab.wait("drift com aprovação", lambda: lab.gate(name))
    require(lab.execution(name)["trigger"] == "DriftCheck", "A aprovação deveria vir de um drift check.")
    require_cidr(lab, name, EXTERNAL)
    lab.approval(gate, "Approve")
    lab.wait("drift aprovado corrigido", lambda: lab.cidr(name) == CHANGE)
    lab.patch(name, inputs={"cidr": "192.168.0.0/16"})
    lab.terminal(name, "ReconcileBlocked", reason="ExecutionBlocked")
    status = lab.stack(name)["status"]
    require(status.get("result", {}).get("reason") == "PolicyDenied", "OPA deveria negar o CIDR.")
    require_cidr(lab, name, CHANGE)

    lab.patch(name, inputs={"cidr": CHANGE, "name_suffix": "-replacement"})
    replacement = lab.terminal(name, "ReconcileBlocked", after=status["execution"]["sequence"])
    outputs = review_plan(lab, replacement["workflow"], refresh=True, expected="must be replaced")
    require("1 replacements" in outputs.get("plan-summary", ""), "Substituição ausente no resumo.")
    require_cidr(lab, name, CHANGE)
    require_cidr(lab, name + "-replacement", None)


def independent(lab):
    name = "independent"
    lab.new(name, workflow="iacstack-independent",
            reconciliation={"driftCheckInterval": "12s"})
    initial = lab.terminal(name, "Ready", reason="Verified")
    require_cidr(lab, name, BASELINE)
    require(not lab.stack(name)["status"].get("claim"), "Integração sem handshake publicou claim.")
    lab.external_change(name)
    run = lab.terminal(name, "Ready", after=initial["sequence"], reason="Verified")
    require(run["trigger"] == "DriftCheck" and run.get("drift"), "O workflow independente não reportou drift.")
    require_cidr(lab, name, BASELINE)
    lab.patch(name, inputs={"cidr": "192.168.0.0/16"}, reconciliation={"driftCheckInterval": None})
    lab.terminal(name, "Ready", after=run["sequence"], reason="Verified")
    require_cidr(lab, name, "192.168.0.0/16")

    lab.new("with-claim", workflow="iacstack-claim")
    run = lab.terminal("with-claim", "Ready", reason="Verified")
    require(lab.stack("with-claim")["status"].get("claim", {}).get("workflow") == run["workflow"],
            "O workflow independente com handshake não obteve claim.")
    require_cidr(lab, "with-claim", BASELINE)


def approvals(lab):
    lab.new("reject", cidr=CHANGE)
    gate = lab.wait("gate para rejeitar", lambda: lab.gate("reject"))
    lab.approval(gate, "Reject")
    lab.terminal("reject", "ReconcileBlocked")
    require(lab.stack("reject")["status"]["result"]["reason"] == "ApprovalRejected", "Rejeição não refletida.")
    require_cidr(lab, "reject", None)

    lab.new("expiry", cidr=CHANGE, workflow="iacstack-expiry")
    lab.wait("gate com expiração", lambda: lab.gate("expiry"))
    lab.terminal("expiry", "ReconcileBlocked")
    require(lab.stack("expiry")["status"]["result"]["reason"] == "ApprovalRejected", "Expiração deveria rejeitar.")
    require_cidr(lab, "expiry", None)

    lab.new("stale", cidr=CHANGE)
    stale = lab.wait("gate da revisão antiga", lambda: lab.gate("stale"))
    lab.patch("stale", inputs={"cidr": "10.83.0.0/16"})
    current = lab.wait("gate de uma execução nova",
                       lambda: (gate := lab.gate("stale")) and gate[0] != stale[0] and gate)
    lab.approval(stale, "Approve", check=False)
    require_cidr(lab, "stale", None)
    lab.approval(current, "Approve")
    lab.terminal("stale", "Ready", reason="Verified")
    require_cidr(lab, "stale", "10.83.0.0/16")


def dependencies(lab):
    lab.new("parent")
    lab.new("child", cidr=CHANGE, dependsOn=[{"name": "parent"}])
    gate = lab.wait("gate da stack dependente", lambda: lab.gate("child"))
    lab.patch("parent", inputs={"cidr": "192.168.0.0/16"})
    cancelled = lab.terminal("child", "ReconcileBlocked", reason="Cancelled")
    require(cancelled["workflow"] == gate[0], "A tentativa aguardando aprovação deveria ser cancelada.")
    require_cidr(lab, "child", None)
    lab.patch("parent", inputs={"cidr": BASELINE})
    next_gate = lab.wait("retomada da dependência",
                         lambda: (now := lab.gate("child")) and now[0] != gate[0] and now)
    require(lab.execution("child")["trigger"] == "DependencyReady", "A dependência não causou a retomada.")
    lab.approval(next_gate, "Approve")
    lab.terminal("child", "Ready", after=cancelled["sequence"])
    require_cidr(lab, "child", CHANGE)


def retries(lab):
    name = "retries"
    lab.new(name, workflow="iacstack-independent", mode="fail", reconciliation={
        "driftCheckInterval": "5s", "retryPolicy": {"strategy": "Fixed", "interval": "5s", "maxRetries": 3},
    })
    lab.wait("orçamento de retry esgotado", lambda: lab.reason(name) == "RetriesExhausted")
    last = lab.execution(name)
    require(last["sequence"] == 4 and last["attempt"] == 3, "Uma execução inicial mais três retries eram esperados.")
    lab.kubectl("-n", STACKS, "rollout", "restart", "deployment/iacstack-controller")
    lab.kubectl("-n", STACKS, "rollout", "status", "deployment/iacstack-controller", "--timeout=180s")
    time.sleep(8)
    require(len(lab.workflows(name)) == 4, "Drift ou reinício abriu nova execução após esgotamento.")
    require_cidr(lab, name, None)
    lab.control(name, "run")
    lab.retry(name, last["workflow"])
    applied = lab.terminal(name, "Ready", after=4)
    require(applied["sequence"] == 5 and applied["trigger"] == "ManualRetry", "O retry manual não abriu a tentativa esperada.")
    lab.retry(name, last["workflow"])
    lab.terminal(name, "Ready", after=5, reason="NoChanges")
    require(all(w["metadata"]["name"] != last["workflow"] or w["status"]["phase"] == "Failed"
                for w in lab.workflows(name)), "A execução antiga deve continuar encerrada.")
    require(lab.execution(name)["trigger"] == "DriftCheck", "A anotação antiga disparou nova tentativa.")
    require_cidr(lab, name, BASELINE)


def disappearance(lab):
    lab.new("missing-before", cidr=CHANGE, reconciliation={
        "retryPolicy": {"strategy": "Fixed", "interval": "5s", "maxRetries": 1},
    })
    gate = lab.wait("gate anterior ao claim", lambda: lab.gate("missing-before"))
    lab.remove_workflow(gate[0])
    retry = lab.wait("nova tentativa depois da remoção",
                     lambda: (now := lab.gate("missing-before")) and now[0] != gate[0] and now)
    require(lab.execution("missing-before")["trigger"] == "Retry", "Perda anterior ao claim deveria consumir retry.")
    require_cidr(lab, "missing-before", None)
    lab.approval(retry, "Approve")
    lab.terminal("missing-before", "Ready")
    require_cidr(lab, "missing-before", CHANGE)

    for name, alias in (("missing-claimed", "iacstack-claim"), ("missing-unguarded", "iacstack-independent")):
        lab.new(name, workflow=alias, mode="hold", reconciliation={
            "retryPolicy": {"strategy": "Fixed", "interval": "5s", "maxRetries": 1},
        })
        workflow = lab.wait("mutação em andamento", lambda: next((
            w for w in lab.workflows(name)
            if any(n.get("templateName") == "mutate" and n.get("phase") == "Running"
                   for n in w.get("status", {}).get("nodes", {}).values())
        ), None))
        if alias == "iacstack-claim":
            lab.wait("claim registrado", lambda: (lab.stack(name)["status"].get("claim") or {}).get("workflow"))
        old = workflow["metadata"]["name"]
        lab.remove_workflow(old)
        lab.wait("execução ausente", lambda: lab.reason(name) == "ExecutionMissing")
        time.sleep(7)
        require(not lab.workflows(name) and lab.execution(name)["workflow"] == old, "Houve replay sem reconhecimento.")
        require_cidr(lab, name, None)
        lab.control(name, "run")
        lab.retry(name, old)
        updated = lab.terminal(name, "Ready", after=1)
        require(updated["trigger"] == "ManualRetry", "A recuperação deveria usar a tentativa manual.")
        require_cidr(lab, name, BASELINE)


def deletion(lab):
    lab.new("retain")
    lab.new("destroy", lifecycle={"deletionPolicy": "Destroy"})
    lab.new("explicit-destroy")
    for name in ("retain", "destroy", "explicit-destroy"):
        lab.terminal(name, "Ready")
    lab.remove_stack("retain")
    lab.wait("finalizer de Retain removido", lambda: lab.stack("retain") is None)
    require_cidr(lab, "retain", BASELINE)

    lab.patch("explicit-destroy", lifecycle={"destroy": True})
    gate = lab.wait("gate de destroy explícito", lambda: lab.gate("explicit-destroy"))
    lab.approval(gate, "Approve")
    lab.terminal("explicit-destroy", "Destroyed")
    require_cidr(lab, "explicit-destroy", None)

    lab.remove_stack("destroy")
    gate = lab.wait("gate de teardown", lambda: lab.gate("destroy"))
    lab.approval(gate, "Reject")
    blocked = lab.terminal("destroy", "ReconcileBlocked")
    require(lab.stack("destroy")["metadata"]["finalizers"], "Finalizer deve proteger o teardown rejeitado.")
    require_cidr(lab, "destroy", BASELINE)
    lab.retry("destroy", blocked["workflow"])
    gate = lab.wait("retry do teardown", lambda: lab.gate("destroy"))
    require(gate[0] != blocked["workflow"], "O retry deve criar um workflow novo.")
    lab.approval(gate, "Approve")
    lab.wait("teardown verificado e CR removido", lambda: lab.stack("destroy") is None)
    require_cidr(lab, "destroy", None)


class KnownGap(Exception):
    pass


def suspended_deletion(lab):
    name = "suspended-delete"
    lab.new(name, lifecycle={"deletionPolicy": "Destroy"})
    lab.terminal(name, "Ready")
    lab.patch(name, suspend=True)
    lab.wait("stack suspensa", lambda: lab.reason(name) == "Suspended")
    lab.remove_stack(name)
    lab.wait("snapshot de exclusão persistido", lambda: lab.stack(name)["status"].get("deletionIntent"))
    lab.patch(name, suspend=False)
    result = lab.wait("gate de teardown ou diagnóstico do snapshot",
                      lambda: lab.gate(name) or (lab.reason(name) == "InvalidIntent" and "InvalidIntent"))
    if result == "InvalidIntent":
        condition = next(c for c in lab.stack(name)["status"]["conditions"] if c["status"] == "True")
        require("exclusão diverge do snapshot" in condition["message"], condition["message"])
        require_cidr(lab, name, BASELINE)
        raise KnownGap("Retirar suspend durante a exclusão muda a geração e invalida o snapshot congelado.")
    lab.approval(result, "Approve")
    lab.wait("teardown após retirar a suspensão", lambda: lab.stack(name) is None)
    require_cidr(lab, name, None)


def concurrency(lab):
    names = ("parallel-a", "parallel-b", "parallel-c")
    for name in names:
        lab.new(name, workflow="iacstack-claim", mode="hold")
    for name in names:
        lab.wait(f"claim em paralelo para {name}", lambda: (lab.stack(name)["status"].get("claim") or {}).get("workflow"))
    selected = names[0]
    for cidr in ("10.84.0.0/16", "10.85.0.0/16", CHANGE):
        lab.patch(selected, inputs={"cidr": cidr})
        require(len(lab.workflows(selected)) == 1, "Uma segunda execução iniciou com o claim ativo.")
    for name in names:
        require_cidr(lab, name, None)
        lab.control(name, "run")
    lab.terminal(selected, "Ready", after=1)
    require(len(lab.workflows(selected)) == 2, "As mudanças intermediárias deveriam convergir em uma tentativa.")
    require_cidr(lab, selected, CHANGE)
    for name in names[1:]:
        lab.terminal(name, "Ready")
        require_cidr(lab, name, BASELINE)


SCENARIOS = {
    "governed": governed,
    "independent": independent,
    "approvals": approvals,
    "dependencies": dependencies,
    "retries": retries,
    "disappearance": disappearance,
    "deletion": deletion,
    "suspended-deletion": suspended_deletion,
    "concurrency": concurrency,
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scenario", action="append", choices=SCENARIOS, help="Executa apenas os cenários escolhidos.")
    parser.add_argument("--keep-cluster", action="store_true", help="Preserva o cluster e seu kubeconfig para inspeção.")
    parser.add_argument("--strict", action="store_true", help="Considera reproduções de falhas conhecidas como falhas da bateria.")
    parser.add_argument("--timeout", type=int, default=240, help="Tempo limite em segundos por espera.")
    parser.add_argument("--diagnostics", default=Path(tempfile.gettempdir()) / "iacstack-e2e",
                        help="Diretório pai para diagnósticos.")
    args = parser.parse_args()
    lab = Lab(args)
    failed = []
    try:
        lab.setup()
        for name in args.scenario or SCENARIOS:
            print(f"\n=== {name} ===", flush=True)
            try:
                SCENARIOS[name](lab)
                print(f"PASS {name}", flush=True)
            except KnownGap as gap:
                print(f"XFAIL {name}: {gap}", flush=True)
                if args.strict:
                    failed.append(name)
            except (AssertionError, RuntimeError, KeyError, StopIteration, subprocess.TimeoutExpired) as error:
                print(f"FAIL {name}: {error}", file=sys.stderr, flush=True)
                failed.append(name)
    finally:
        if lab.created:
            try:
                lab.collect()
            except (RuntimeError, subprocess.TimeoutExpired) as error:
                print(f"Coleta parcial de diagnóstico: {error}", file=sys.stderr)
            finally:
                lab.close()
        elif lab.images_built:
            lab.close()
        if lab.diagnostics.exists():
            print(f"Diagnóstico: {lab.diagnostics}")
        if args.keep_cluster and lab.kubeconfig.exists():
            print(f"Cluster: {lab.cluster} · Kubeconfig: {lab.kubeconfig}")
    if failed:
        print("Cenários com falha: " + ", ".join(failed), file=sys.stderr)
    return int(bool(failed))


if __name__ == "__main__":
    sys.exit(main())
