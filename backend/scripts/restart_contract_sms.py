#!/usr/bin/env python3
"""Restart the running local backend with its existing PANDORA environment and SMS settings.
Secrets are retained only in the ignored, mode-0600 runtime config. No data is reset.
"""
import json,os,re,secrets,signal,subprocess,time
from pathlib import Path
base=Path(__file__).resolve().parents[1]
config=base/'.runtime/contract-sms.json'
listeners=subprocess.run(['lsof','-tiTCP:8080','-sTCP:LISTEN'],capture_output=True,text=True,check=True).stdout.split()
if len(listeners)!=1: raise SystemExit('Expected exactly one backend listener')
pid=int(listeners[0])
command=subprocess.check_output(['ps','-p',str(pid),'-o','command='],text=True)
if str(base/'target/pandora-backend-0.1.0.jar') not in command: raise SystemExit('Listener is not this project backend')
raw=subprocess.check_output(['ps','eww','-p',str(pid)],text=True)
env=dict(re.findall(r'(PANDORA_[A-Z_]+)=([^ ]*)',raw))
if 'PANDORA_DB_PASSWORD' not in env: raise SystemExit('Cannot retain database credentials')
if config.exists(): settings=json.loads(config.read_text())
else:
    allowed=os.environ.get('PANDORA_HR_SMS_ALLOWED_PHONES','').strip()
    if not allowed: raise SystemExit('Set PANDORA_HR_SMS_ALLOWED_PHONES for initial test setup')
    settings={'PANDORA_SMS_GATEWAY_TOKEN':secrets.token_urlsafe(32),'PANDORA_HR_CONTRACT_SMS_ENABLED':'true',
              'PANDORA_HR_SMS_ALLOWED_PHONES':allowed}
feishu=base/'.runtime/feishu.json'
if feishu.exists():
    extra=json.loads(feishu.read_text())
    if any(not key.startswith('PANDORA_FEISHU_') for key in extra): raise SystemExit('Unexpected Feishu configuration key')
    env.update(extra)
env.update(settings)
config.write_text(json.dumps(settings));config.chmod(0o600)
env_path=base/'.runtime/contract-sms-process.json'
env_path.write_text(json.dumps(env));env_path.chmod(0o600)
os.kill(pid,signal.SIGTERM)
for _ in range(150):
    if subprocess.run(['lsof','-tiTCP:8080','-sTCP:LISTEN'],capture_output=True).returncode: break
    time.sleep(.2)
else:
    current=subprocess.check_output(['ps','-p',str(pid),'-o','command='],text=True)
    if str(base/'target/pandora-backend-0.1.0.jar') not in current: raise SystemExit('Process identity changed')
    os.kill(pid,signal.SIGKILL)
    time.sleep(1)
with (base/'.runtime/contract-sms-console.log').open('ab') as log:
    child=subprocess.Popen(['/usr/bin/java','-jar',str(base/'target/pandora-backend-0.1.0.jar')],cwd=base,
            env={**os.environ,**env},stdin=subprocess.DEVNULL,stdout=log,stderr=log,start_new_session=True)
(base/'.runtime/demo.pid').write_text(str(child.pid))
print('Restarted project backend; database and existing runtime options retained.')
