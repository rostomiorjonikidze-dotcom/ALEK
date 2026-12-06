#!/usr/bin/env python3
"""Generate a review-only migration ledger, never a deployable genesis."""
import argparse,hashlib,json,re
from pathlib import Path
TOKEN="0x6b6ecc1b213af556e240290e677a09d565d085c4"
def build(data):
    if data["chainId"]!=1 or data["contract"].lower()!=TOKEN or data["decimals"]!=18:
        raise ValueError("Unexpected legacy asset")
    if not re.fullmatch(r"0x[0-9a-fA-F]{64}",data["blockHash"]):
        raise ValueError("Missing canonical snapshot hash")
    supply=int(data["totalSupplyBaseUnits"])
    accounts={}
    for h in data["holders"]:
        a=h["address"].lower(); v=int(h["balanceBaseUnits"])
        if not re.fullmatch(r"0x[0-9a-f]{40}",a) or a=="0x"+"0"*40 or a in accounts or v<=0:
            raise ValueError("Invalid or duplicate holder")
        accounts[a]={"legacyBalanceBaseUnits":str(v),"classification":"contract-review" if h["isContract"] else "wallet-review","approvedNativeAllocationBaseUnits":"0","migrationStatus":"awaiting verified lock/burn and destination authorization"}
    if supply<=0 or sum(int(v["legacyBalanceBaseUnits"]) for v in accounts.values())!=supply:
        raise ValueError("Unreconciled supply")
    return {"type":"ALEK_MAINNET_MIGRATION_REVIEW_ONLY","deployable":False,"snapshotBlock":data["snapshotBlock"],"snapshotBlockHash":data["blockHash"],"legacySupplyBaseUnits":str(supply),"approvedNativeSupplyBaseUnits":"0","unmigratedBaseUnits":str(supply),"accounts":accounts,"blockers":["independent audit of legacy contract and migration escrow","explicit holder consent and finality of unique legacy lock or burn","contract and liquidity-pool holder settlement","new chain ID verification and independent validator setup","secure mainnet treasury custody","legal review and signed launch authorization"]}
def main():
    p=argparse.ArgumentParser();p.add_argument("snapshot");p.add_argument("--out",default="migration-review.json");a=p.parse_args()
    raw=Path(a.snapshot).read_bytes()
    report=build(json.loads(raw));report["snapshotSha256"]=hashlib.sha256(raw).hexdigest()
    Path(a.out).write_text(json.dumps(report,indent=2,sort_keys=True)+"\n")
    print("Review ledger only:",len(report["accounts"]),"holders; approved native allocation = 0")
if __name__=="__main__":main()
