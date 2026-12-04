"""Run from the owner's cPanel Terminal; secrets never leave the server."""
import io
import json
import os
from pathlib import Path
import pwd
import secrets
import subprocess
import tarfile
import urllib.request

revision = '8d7db78bff2a083d3a72bf51baf2bfd506a0db7c'
owner = pwd.getpwuid(os.getuid()).pw_name
root = Path.home() / 'bvp-player-api'
assert owner == 'yugo5493' and str(root) == '/home/yugo5493/bvp-player-api'
root.mkdir(exist_ok=True)
state_path = root / '.deployment-state.json'
state = json.loads(state_path.read_text()) if state_path.exists() else {}


def private_json(path, value):
    descriptor = os.open(path, os.O_CREAT | os.O_TRUNC | os.O_WRONLY, 0o600)
    with os.fdopen(descriptor, 'w') as stream:
        json.dump(value, stream)
    path.chmod(0o600)


def save_state():
    private_json(state_path, state)


def run_json(command):
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            universal_newlines=True)
    if result.returncode:
        raise RuntimeError('Command failed: ' + command[0])
    return json.loads(result.stdout)


def sql_api(function, **arguments):
    response = run_json(['uapi', '--output=json', 'Mysql', function] +
                        [f'{key}={value}' for key, value in arguments.items()])['result']
    if response['status'] != 1:
        raise RuntimeError('cPanel MySQL operation failed: ' + function)
    print('MySQL ' + function + ': OK', flush=True)


if not state.get('sourceInstalled'):
    assert not (root / 'src').exists(), 'Refusing to overwrite an untracked API installation'
    url = f'https://codeload.github.com/Argoss84/Abstergo-Chase/tar.gz/{revision}'
    with urllib.request.urlopen(url, timeout=60) as response:
        archive = response.read()
    with tarfile.open(fileobj=io.BytesIO(archive), mode='r:gz') as source:
        for member in source.getmembers():
            parts = Path(member.name).parts
            if len(parts) < 3 or parts[1] != 'ServerBDD' or not member.isfile():
                continue
            relative = Path(*parts[2:])
            assert not relative.is_absolute() and '..' not in relative.parts
            if relative.parts[0] not in ('src', 'migrations', 'public') and str(relative) not in ('app.cjs', 'package.json', 'package-lock.json'):
                continue
            destination = root / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(source.extractfile(member).read())
            destination.chmod(0o644)

    def replace(name, old, new):
        path = root / name
        content = path.read_text()
        assert content.count(old) == 1, 'Unexpected source: ' + name
        path.write_text(content.replace(old, new))

    replace('src/config/env.js', "  passenger: process.env.PASSENGER === 'true',", "  passenger: process.env.PASSENGER === 'true',\n  migrateOnStart: process.env.MIGRATE_ON_START !== 'false',")
    replace('src/db/migrate.js', 'export async function runMigrations(database = pool) {', "export async function verifyMigrations(database = pool) {\n  const expected = (await readdir(migrations)).filter((name) => name.endsWith('.sql'));\n  const [rows] = await database.query('SELECT filename FROM schema_migrations');\n  const applied = new Set(rows.map((row) => row.filename));\n  if (expected.some((filename) => !applied.has(filename))) {\n    throw new Error('Database migrations must be applied before starting this release');\n  }\n}\n\nexport async function runMigrations(database = pool) {")
    replace('src/server.js', "import { runMigrations } from './db/migrate.js';", "import { runMigrations, verifyMigrations } from './db/migrate.js';")
    replace('src/server.js', '  await runMigrations();', '  if (env.migrateOnStart) await runMigrations();\n  else await verifyMigrations();')
    replace('src/app.js', "app.set('trust proxy', env.trustProxy);", "app.set('trust proxy', env.trustProxy);\n// Passenger can preserve the application's mount path in the forwarded URL.\nconst basePath = (process.env.APP_BASE_PATH ?? '').replace(/\\/$/, '');\napp.use((req, _res, next) => {\n  if (basePath && (req.url === basePath || req.url.startsWith(basePath + '/') || req.url.startsWith(basePath + '?'))) {\n    req.url = req.url.slice(basePath.length) || '/';\n  }\n  next();\n});")
    replace('src/modules/games/games.repository.js', '    return { round_key: round.round_key, round_number: current.round_number, bonuses_by_player: bonusesByPlayer };', '    // MariaDB returns the MAX(...) + 1 expression as a decimal string.\n    return { round_key: round.round_key, round_number: Number(current.round_number), bonuses_by_player: bonusesByPlayer };')
    state['sourceInstalled'] = True
    save_state()
    print('Pinned API source and tested corrections: OK', flush=True)

secret_path = root / '.deployment-secrets.json'
if secret_path.exists():
    credentials = json.loads(secret_path.read_text())
else:
    credentials = {'databasePassword': secrets.token_hex(32), 'signalingToken': secrets.token_hex(32)}
    private_json(secret_path, credentials)

database = 'yugo5493_broken_veil'
database_user = 'yugo5493_bvpmobile'
if not state.get('userCreated'):
    sql_api('create_user', name=database_user, password=credentials['databasePassword'])
    state['userCreated'] = True
    save_state()
sql_api('set_privileges_on_database', user=database_user, database=database,
        privileges='SELECT,INSERT,UPDATE,DELETE')

environment = {
    'NODE_ENV': 'production', 'PASSENGER': 'true', 'APP_BASE_PATH': '/player-api', 'PORT': '5175', 'TRUST_PROXY': '1',
    'MIGRATE_ON_START': 'false', 'DATABASE_HOST': 'localhost', 'DATABASE_PORT': '3306',
    'DATABASE_NAME': database, 'DATABASE_USER': database_user,
    'DATABASE_PASSWORD': credentials['databasePassword'], 'DATABASE_SSL': 'false',
    'COGNITO_ISSUER': 'https://cognito-idp.eu-west-3.amazonaws.com/eu-west-3_UsmMc4F3e',
    'COGNITO_AUDIENCE': '5i7coe0slu9oju2kq7c9ctb2hl',
    'SIGNALING_INTERNAL_TOKEN': credentials['signalingToken'],
}
descriptor = os.open(root / '.env', os.O_CREAT | os.O_TRUNC | os.O_WRONLY, 0o600)
with os.fdopen(descriptor, 'w') as stream:
    stream.write('\n'.join(f'{key}={value}' for key, value in environment.items()) + '\n')
(root / '.env').chmod(0o600)

if not state.get('applicationCreated'):
    response = run_json(['cloudlinux-selector', 'create', '--json', '--interpreter=nodejs',
                         '--domain=brokenveilprotocol.fr', '--app-root=bvp-player-api',
                         '--app-uri=player-api', '--version=22', '--app-mode=production', '--startup-file=app.cjs'])
    if response.get('result') != 'success':
        raise RuntimeError('Node application creation failed: ' + str(response))
    state['applicationCreated'] = True
    save_state()
    print('Node.js 22 application: OK', flush=True)

node_bin = Path('/opt/alt/alt-nodejs22/root/usr/bin')
process_environment = {**os.environ, 'PATH': f'{node_bin}:{os.environ.get("PATH", "")}'}
subprocess.run([str(node_bin / 'npm'), 'ci', '--omit=dev', '--ignore-scripts', '--no-audit', '--no-fund'],
               cwd=root, env=process_environment, check=True)
subprocess.run([str(node_bin / 'node'), '--input-type=module', '-e',
                "import {verifyMigrations} from './src/db/migrate.js'; import {closePool} from './src/db/pool.js'; try { await verifyMigrations(); console.log('Existing database schema: OK'); } finally { await closePool(); }"],
               cwd=root, env=process_environment, check=True)
response = run_json(['cloudlinux-selector', 'restart', '--json', '--interpreter=nodejs', '--app-root=bvp-player-api'])
if response.get('result') != 'success':
    raise RuntimeError('Node application restart failed')
state['deployed'] = True
save_state()
print('DEPLOYED https://brokenveilprotocol.fr/player-api/health', flush=True)
