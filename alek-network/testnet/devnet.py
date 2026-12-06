#!/usr/bin/env python3
"""Local-only four-validator ALK devnet. Never use mainnet wallets."""
import argparse
import json
import os
import re
import subprocess
from pathlib import Path
from prepare import build

HERE = Path(__file__).resolve().parent
RUNTIME = HERE / "runtime"
IMAGE = "hyperledger/besu:26.11.3"
IPS = ["172.29.231." + str(i) for i in range(11, 15)]

def run(*args):
    subprocess.run(args, cwd=HERE, check=True)

def write(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n")

def compose_config(public_keys, uid):
    if len(public_keys) != 4 or len(set(public_keys)) != 4:
        raise ValueError("Four distinct public keys required")
    if any(not re.fullmatch(r"[a-fA-F0-9]{128}", k) for k in public_keys):
        raise ValueError("Invalid public key")
    services = {}
    for i, ip in enumerate(IPS):
        name = f"validator{i+1}"
        cmd = ["--data-path=/data", "--genesis-file=/config/genesis.json",
               "--static-nodes-file=/config/static-nodes.json",
               "--discovery-enabled=false", f"--p2p-host={ip}",
               "--p2p-port=30303", "--sync-mode=FULL",
               "--min-gas-price=1000000000"]
        service = {"image": IMAGE, "user": uid,
                   "environment": {"JAVA_OPTS": "-Xmx512m"},
                   "volumes": [f"./{name}:/data", "./genesis.json:/config/genesis.json:ro",
                               f"./{name}/static-nodes.json:/config/static-nodes.json:ro"],
                   "networks": {"alk-private": {"ipv4_address": ip}},
                   "command": cmd}
        if i == 0:
            cmd.extend(["--rpc-http-enabled", "--rpc-http-host=0.0.0.0",
                        "--rpc-http-api=ETH,NET,WEB3", "--host-allowlist=localhost,127.0.0.1"])
            service["ports"] = ["127.0.0.1:8545:8545"]
        services[name] = service
    return {"name": "alek-alk-devnet", "services": services,
            "networks": {"alk-private": {"driver": "bridge", "ipam": {"config": [{"subnet": "172.29.231.0/24"}]}}}}

def init(address):
    if RUNTIME.exists():
        raise SystemExit("runtime exists; refusing to overwrite keys or chain data")
    config = build(address)
    os.umask(0o077)
    RUNTIME.mkdir(mode=0o700)
    write(RUNTIME / "operator.json", config)
    uid = f"{os.getuid()}:{os.getgid()}"
    run("docker", "run", "--rm", "--user", uid, "-v", f"{RUNTIME}:/work", IMAGE,
        "operator", "generate-blockchain-config", "--config-file=/work/operator.json",
        "--to=/work/generated", "--private-key-file-name=key")
    generated = RUNTIME / "generated"
    (RUNTIME / "genesis.json").write_bytes((generated / "genesis.json").read_bytes())
    keys = sorted((generated / "keys").iterdir())
    if len(keys) != 4:
        raise RuntimeError("Unexpected validator count")
    pub = [(p / "key.pub").read_text().strip().removeprefix("0x") for p in keys]
    compose = compose_config(pub, uid)
    for i, p in enumerate(keys):
        dest = RUNTIME / f"validator{i+1}"
        dest.mkdir(mode=0o700)
        for filename in ["key", "key.pub"]:
            (dest / filename).write_bytes((p / filename).read_bytes())
        write(dest / "static-nodes.json", [
            f"enode://{k}@{IPS[j]}:30303" for j, k in enumerate(pub) if j != i
        ])
    write(RUNTIME / "compose.json", compose)

def self_test():
    c = compose_config([f"{i:0128x}" for i in range(1,5)], "1000:1000")
    assert len(c["services"]) == 4
    assert c["services"]["validator1"]["ports"] == ["127.0.0.1:8545:8545"]
    assert all("ports" not in c["services"][f"validator{i}"] for i in [2,3,4])
    assert len({s["networks"]["alk-private"]["ipv4_address"] for s in c["services"].values()}) == 4
    print("Devnet configuration self-tests passed")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["init", "up", "down", "logs", "self-test"])
    parser.add_argument("--address")
    args = parser.parse_args()
    if args.action == "self-test":
        self_test()
    elif args.action == "init":
        if not args.address:
            parser.error("--address required (disposable public test address)")
        init(args.address)
    else:
        if not (RUNTIME / "compose.json").is_file():
            raise SystemExit("Initialize first")
        action = {"up": ["up","-d"], "down": ["down"], "logs": ["logs","--tail=100"]}[args.action]
        run("docker", "compose", "-f", str(RUNTIME / "compose.json"), *action)

if __name__ == "__main__":
    main()
