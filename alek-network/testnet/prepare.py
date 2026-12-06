#!/usr/bin/env python3
"""Build a testnet-only Besu operator config; never uses wallet private keys."""
import argparse
import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
MAX_SUPPLY = 1_000_000 * 10**18

def build(address):
    if not re.fullmatch(r"0x[0-9a-fA-F]{40}", address):
        raise ValueError("Expected a 20-byte EVM public address")
    if int(address, 16) < 256:
        raise ValueError("Reserved or zero address")
    data = json.loads((HERE / "qbft-template.json").read_text())
    genesis = data["genesis"]
    if genesis["config"]["qbft"]["blockreward"] != "0" or genesis["alloc"]:
        raise ValueError("Unsafe template")
    genesis["alloc"][address[2:].lower()] = {"balance": hex(MAX_SUPPLY)}
    if sum(int(a["balance"], 16) for a in genesis["alloc"].values()) != MAX_SUPPLY:
        raise ValueError("Allocation mismatch")
    return data

def self_test():
    address = "0x" + "ab" * 20
    data = build(address)
    assert int(data["genesis"]["alloc"][address[2:]]["balance"], 16) == MAX_SUPPLY
    assert data["genesis"]["config"]["qbft"]["blockreward"] == "0"
    assert data["blockchain"]["nodes"]["count"] == 1
    for bad in ["0x0", "0x" + "0"*40, "not-an-address"]:
        try:
            build(bad)
        except ValueError:
            continue
        raise AssertionError("Invalid address accepted")
    print("Self-tests passed")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--address", help="Public address of a disposable test-only wallet")
    parser.add_argument("--output", type=Path, default=Path("qbft-local.json"))
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return
    if not args.address:
        parser.error("--address is required (public test wallet address only)")
    data = build(args.address)
    with args.output.open("x") as f:
        json.dump(data, f, indent=2)
        f.write("\n")
    print("Testnet config created:", args.output)

if __name__ == "__main__":
    main()
