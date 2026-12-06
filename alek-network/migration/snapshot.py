#!/usr/bin/env python3
"""Read-only Ethereum snapshot. Never signs or sends transactions."""
import argparse, hashlib, json, os, re, time
from urllib.request import Request, urlopen
from pathlib import Path
TOKEN="0x6b6ecc1b213af556e240290e677a09d565d085c4"
TRANSFER="0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
ZERO="0x"+"0"*40
def rpc(url,method,params):
    for attempt in range(3):
        try:
            q=Request(url,data=json.dumps({"jsonrpc":"2.0","id":1,"method":method,"params":params}).encode(),headers={"Content-Type":"application/json","User-Agent":"ALEK-snapshot/1"})
            with urlopen(q,timeout=25) as f:d=json.load(f)
            if "error" in d:raise RuntimeError(str(d["error"]))
            return d["result"]
        except Exception:
            if attempt==2:raise
            time.sleep(2**attempt)
def num(x):return int(x,16)
def call(url,selector,block,arg=""):
    return rpc(url,"eth_call",[{"to":TOKEN,"data":"0x"+selector+arg},hex(block)])
def code(url,block):
    return rpc(url,"eth_getCode",[TOKEN,hex(block)])
def logs(url,lo,hi):
    try:return rpc(url,"eth_getLogs",[{"address":TOKEN,"fromBlock":hex(lo),"toBlock":hex(hi),"topics":[TRANSFER]}])
    except Exception:
        if lo==hi:raise
        mid=(lo+hi)//2
        return logs(url,lo,mid)+logs(url,mid+1,hi)
def creation_transaction():
    url='https://eth.blockscout.com/api/v2/addresses/'+TOKEN
    with urlopen(Request(url,headers={'User-Agent':'Mozilla/5.0'}),timeout=30) as f:d=json.load(f)
    tx=d.get('creation_transaction_hash')
    if not isinstance(tx,str) or not re.fullmatch(r'0x[0-9a-fA-F]{64}',tx):
        raise ValueError('Creation transaction not verified')
    return tx

def snapshot(url,block,creation):
    assert num(rpc(url,"eth_chainId",[]))==1
    head=rpc(url,"eth_getBlockByNumber",[hex(block),False])
    assert head and code(url,block)!="0x"
    receipt=rpc(url,"eth_getTransactionReceipt",[creation])
    assert receipt and receipt["status"]=="0x1" and (receipt.get("contractAddress") or "").lower()==TOKEN
    first=num(receipt["blockNumber"])
    assert 0<first<=block
    supply=num(call(url,"18160ddd",block))
    decimals=num(call(url,"313ce567",block))
    assert supply>0 and decimals==18
    seen=set()
    balances={}
    for start in range(first,block+1,10000):
        for log in logs(url,start,min(start+9999,block)):
            assert log["address"].lower()==TOKEN and not log.get("removed",False)
            assert len(log["topics"])==3 and len(log["data"])==66
            key=(log["transactionHash"],log["logIndex"])
            assert key not in seen;seen.add(key)
            a,b=["0x"+t[-40:].lower() for t in log["topics"][1:]]
            value=num(log["data"])
            if a!=ZERO:balances[a]=balances.get(a,0)-value
            if b!=ZERO:balances[b]=balances.get(b,0)+value
    holders=[]
    for a,v in sorted(balances.items()):
        direct=num(call(url,"70a08231",block,a[2:].rjust(64,"0")))
        assert v==direct and v>=0,(a,v,direct)
        if v:
            holders.append({"address":a,"balanceBaseUnits":str(v),"isContract":code(url,block)!="0x" if a==TOKEN else rpc(url,"eth_getCode",[a,hex(block)])!="0x"})
    assert sum(int(x["balanceBaseUnits"]) for x in holders)==supply
    return {"chainId":1,"contract":TOKEN,"snapshotBlock":block,"blockHash":head["hash"],"deploymentBlock":first,"decimals":decimals,"totalSupplyBaseUnits":str(supply),"transferLogCount":len(seen),"holders":holders}
def main():
    p=argparse.ArgumentParser()
    p.add_argument("--out",default="snapshot.json")
    args=p.parse_args()
    a,b=os.environ["ETH_RPC_A"],os.environ["ETH_RPC_B"]
    assert a!=b
    block=min(num(rpc(u,"eth_getBlockByNumber",["finalized",False])["number"]) for u in (a,b))
    creation=creation_transaction()
    one=snapshot(a,block,creation)
    two=snapshot(b,block,creation)
    assert one==two,"Independent sources disagree"
    raw=json.dumps(one,sort_keys=True,indent=2)+"\n"
    Path(args.out).write_text(raw)
    print(json.dumps({"snapshotBlock":block,"blockHash":one["blockHash"],"holders":len(one["holders"]),"totalSupplyBaseUnits":one["totalSupplyBaseUnits"],"contractHolders":sum(h["isContract"] for h in one["holders"]),"sha256":hashlib.sha256(raw.encode()).hexdigest()}))
if __name__=="__main__":main()
