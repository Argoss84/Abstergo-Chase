"""Provision this isolated collector from its owner's cPanel Terminal.

Passwords are generated on the server, stored privately and never printed.
Only the named application, its database and its database user are modified.
"""
import json
import os
from pathlib import Path
import pwd
import secrets
import subprocess


root = Path(__file__).resolve().parent.parent
user = pwd.getpwuid(os.getuid()).pw_name
assert root == Path.home() / "abstergo-error-collector", "Unexpected application directory"
config = json.loads((root / "deployment-public.json").read_text())
database = f"{user}_abstergo_errors"
database_user = f"{user}_bvperr"
state_file = root / ".deployment-state.json"
state = json.loads(state_file.read_text()) if state_file.exists() else {}


def save_state():
    state_file.write_text(json.dumps(state, indent=2) + "\n")
    state_file.chmod(0o600)


def uapi(function, **arguments):
    result = subprocess.run(
        ["uapi", "--output=json", "Mysql", function]
        + [f"{key}={value}" for key, value in arguments.items()],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True,
    )
    if result.returncode:
        raise RuntimeError(f"cPanel {function} invocation failed")
    response = json.loads(result.stdout)["result"]
    if response["status"] != 1:
        raise RuntimeError(f"cPanel {function} failed: {response.get('errors')}")
    print(f"cPanel {function}: OK", flush=True)


secret_file = root / ".deployment-secrets.json"
if secret_file.exists():
    credentials = json.loads(secret_file.read_text())
else:
    credentials = {"databasePassword": secrets.token_hex(32), "adminToken": secrets.token_hex(32)}
    fd = os.open(secret_file, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as stream:
        json.dump(credentials, stream)
if not state.get("userCreated"):
    uapi("create_user", name=database_user, password=credentials["databasePassword"])
    state["userCreated"] = True
    save_state()
uapi("set_privileges_on_database", user=database_user, database=database,
     privileges="SELECT,INSERT,UPDATE,CREATE")

environment = {
    "NODE_ENV": "production", "PORT": "5180", "TRUST_PROXY": "1",
    "APP_BASE_PATH": config["basePath"],
    "DATABASE_HOST": "localhost", "DATABASE_PORT": "3306", "DATABASE_NAME": database,
    "DATABASE_USER": database_user, "DATABASE_PASSWORD": credentials["databasePassword"],
    "DATABASE_SSL": "false", "COGNITO_ISSUER": config["issuer"],
    "COGNITO_CLIENT_ID": config["clientId"], "ERROR_ADMIN_TOKEN": credentials["adminToken"],
}
environment_file = root / ".env"
fd = os.open(environment_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as stream:
    stream.write("\n".join(f"{key}={value}" for key, value in environment.items()) + "\n")
environment_file.chmod(0o600)

if not state.get("applicationCreated"):
    creation = subprocess.run([
        "cloudlinux-selector", "create", "--json", "--interpreter=nodejs",
        f"--domain={config['domain']}", "--app-root=abstergo-error-collector",
        f"--app-uri={config['basePath'].lstrip('/')}", "--version=22",
        "--app-mode=production", "--startup-file=app.cjs",
    ], stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True, check=True)
    response = json.loads(creation.stdout)
    if response.get("result") != "success":
        raise RuntimeError(f"Node application creation failed: {response}")
    state["applicationCreated"] = True
    save_state()
    print("Node.js 22 application: OK", flush=True)

node_bin = Path("/opt/alt/alt-nodejs22/root/usr/bin")
assert (node_bin / "node").is_file(), "Node.js 22 is unavailable"
process_environment = {**os.environ, "PATH": f"{node_bin}:{os.environ.get('PATH', '')}"}
subprocess.run([str(node_bin / "npm"), "install", "--omit=dev", "--ignore-scripts",
                "--no-audit", "--no-fund"], cwd=root, env=process_environment, check=True)
subprocess.run([str(node_bin / "node"), "src/migrate.js"], cwd=root,
               env=process_environment, check=True)
uapi("set_privileges_on_database", user=database_user, database=database,
     privileges="SELECT,INSERT,UPDATE")
restart = subprocess.run(["cloudlinux-selector", "restart", "--json", "--interpreter=nodejs",
                          "--app-root=abstergo-error-collector"],
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True, check=True)
response = json.loads(restart.stdout)
if response.get("result") != "success":
    raise RuntimeError(f"Node application restart failed: {response}")
state["deployed"] = True
save_state()
print(f"DEPLOYED https://{config['domain']}{config['basePath']}/health", flush=True)
