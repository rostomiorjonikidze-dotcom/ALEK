#!/usr/bin/env python3
"""Persistent single-validator devnet runner. Private RPC; not a public testnet."""
import json, os, re, signal, subprocess, sys, time
from pathlib import Path
from prepare import build
from smoke import rpc, CHAIN_ID

DATA = Path(os.environ.get("ALK_DATA_DIR", "/data"))
ROOT = DATA / "alk-devnet"
PORTS = [30303]
children = []

def write(path, obj):
    path.write_text(json.dumps(obj,indent=2)+"\n")

def init():
    if not DATA.is_mount() and os.environ.get("ALK_ALLOW_EPHEMERAL") != "1":
        raise RuntimeError("Persistent volume required at ALK_DATA_DIR")
    if ROOT.exists():
        if not (ROOT / "ready").is_file():
            raise RuntimeError("Incomplete data directory: inspect; do not overwrite")
        return
    address = os.environ.get("ALK_TEST_TREASURY_ADDRESS","")
    config = build(address)
    os.umask(0o077)
    ROOT.mkdir(mode=0o700)
    write(ROOT/"operator.json",config)
    subprocess.run(["besu","operator","generate-blockchain-config",
        f"--config-file={ROOT/'operator.json'}",f"--to={ROOT/'generated'}",
        "--private-key-file-name=key"],check=True,env={**os.environ,"JAVA_OPTS":"-Xms32m -Xmx128m -XX:ActiveProcessorCount=1 -XX:+UseSerialGC"})
    g = ROOT/"generated"
    (ROOT/"genesis.json").write_bytes((g/"genesis.json").read_bytes())
    keys = sorted((g/"keys").iterdir())
    if len(keys)!=1: raise RuntimeError("Expected 1 validator")
    pubs = [(p/"key.pub").read_text().strip().removeprefix("0x") for p in keys]
    if len(set(pubs))!=1 or any(not re.fullmatch(r"[a-fA-F0-9]{128}",p) for p in pubs):
        raise RuntimeError("Invalid generated validator keys")
    for i, key in enumerate(keys):
        dest=ROOT/f"validator{i+1}"
        dest.mkdir(mode=0o700)
        for f in ["key","key.pub"]:
            (dest/f).write_bytes((key/f).read_bytes())
        write(dest/"static-nodes.json",[f"enode://{p}@127.0.0.1:{PORTS[j]}" for j,p in enumerate(pubs) if i!=j])
    (ROOT/"ready").touch()

def start():
    for i, port in enumerate(PORTS):
        node=ROOT/f"validator{i+1}"
        cmd=["besu",f"--data-path={node}",f"--genesis-file={ROOT/'genesis.json'}",
            f"--static-nodes-file={node/'static-nodes.json'}","--discovery-enabled=false",
            "--p2p-host=127.0.0.1","--p2p-interface=127.0.0.1","--nat-method=NONE",
            f"--p2p-port={port}","--sync-mode=FULL","--min-gas-price=1000000000"]
        if i==0:
            cmd+=["--rpc-http-enabled","--rpc-http-host=127.0.0.1","--rpc-http-api=ETH,NET,WEB3",
                  "--host-allowlist=localhost,127.0.0.1"]
        children.append(subprocess.Popen(cmd,env={**os.environ,"JAVA_OPTS":"-Xms32m -Xmx128m -XX:MaxDirectMemorySize=48m -XX:ActiveProcessorCount=1 -XX:+UseSerialGC"}))
    children.append(subprocess.Popen([sys.executable,str(Path(__file__).with_name("host_status.py"))]))
    while True:
        if any(c.poll() is not None for c in children):
            raise RuntimeError("A node or status process stopped")
        time.sleep(2)

def stop(*_):
    raise SystemExit(0)

if __name__=="__main__":
    signal.signal(signal.SIGTERM,stop)
    signal.signal(signal.SIGINT,stop)
    try:
        init()
        start()
    finally:
        for c in children:
            if c.poll() is None: c.terminate()
        for c in children:
            try: c.wait(timeout=20)
            except subprocess.TimeoutExpired: c.kill(); c.wait()
