#!/usr/bin/env python3
"""Check live ALK RPC identity, genesis allocation, peers and block progress."""
import argparse
import json
import time
from urllib.request import Request, urlopen

CHAIN_ID = 73190602
SUPPLY = 1_000_000 * 10**18
URL = "http://127.0.0.1:8545"

def rpc(method, params=None):
    req = Request(URL, data=json.dumps({"jsonrpc":"2.0","id":1,"method":method,"params":params or []}).encode(),
                  headers={"Content-Type":"application/json"})
    with urlopen(req, timeout=5) as response:
        payload = json.load(response)
    if "error" in payload:
        raise RuntimeError(payload["error"])
    return payload["result"]

def check(address, timeout=180, min_peers=3):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            chain = int(rpc("eth_chainId"), 16)
            if chain != CHAIN_ID:
                raise SystemExit(f"Wrong chain: {chain}")
            height = int(rpc("eth_blockNumber"), 16)
            peers = int(rpc("net_peerCount"), 16)
            balance = int(rpc("eth_getBalance", [address, "0x0"]),16)
            if balance != SUPPLY:
                raise SystemExit("Unexpected genesis balance")
            if height >= 2 and peers >= min_peers:
                start = height
                time.sleep(8)
                end = int(rpc("eth_blockNumber"),16)
                if end > start:
                    print(json.dumps({"chain_id":chain,"height_before":start,"height_after":end,
                                      "peers":peers,"genesis_alk":balance//10**18}))
                    return
            last = (height, peers)
        except (OSError, RuntimeError, ValueError, KeyError) as exc:
            last = str(exc)
        time.sleep(3)
    raise SystemExit(f"RPC smoke check failed: {last}")

if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--address", required=True)
    p.add_argument("--timeout", type=int, default=180)
    p.add_argument("--min-peers", type=int, default=3)
    a = p.parse_args()
    check(a.address, a.timeout, a.min_peers)
