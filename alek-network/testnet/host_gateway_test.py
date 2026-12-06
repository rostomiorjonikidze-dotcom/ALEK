#!/usr/bin/env python3
"""CI only: exercise staging HTTP gateway, signed transfer and restart."""
import json,sys,time
from urllib.request import Request,urlopen
from eth_account import Account
BASE="http://127.0.0.1:18080"
CHAIN=73190602
# Known disposable keys. NEVER use on mainnet.
sender=Account.from_key(bytes.fromhex("00"*31+"01"))
receiver=Account.from_key(bytes.fromhex("00"*31+"02"))
VALUE=10**18
def get(path):
    with urlopen(BASE+path,timeout=10) as r:return json.load(r)
def call(method,params=None):
    req=Request(BASE+"/rpc",data=json.dumps({"jsonrpc":"2.0","id":1,"method":method,"params":params or []}).encode(),headers={"Content-Type":"application/json"})
    with urlopen(req,timeout=12) as r:return json.load(r)
def rpc(method,params=None):
    d=call(method,params)
    assert "error" not in d,d
    return d["result"]
def main():
    if len(sys.argv)>1 and sys.argv[1]=="after":
        h=open("/tmp/alk-ci-tx").read().strip()
        assert rpc("eth_getTransactionReceipt",[h])["status"]=="0x1"
        assert int(rpc("eth_getBalance",[receiver.address,"latest"]),16)==VALUE
        print("Signed transfer persisted across restart")
        return
    assert get("/api/config")["writes"] is True
    assert int(rpc("eth_chainId"),16)==CHAIN
    assert call("admin_peers")["error"]["code"]==-32601
    assert call("eth_sendTransaction",[{}])["error"]["code"]==-32601
    assert call("eth_sendRawTransaction",["invalid"])["error"]["code"]==-32602
    assert call("eth_feeHistory",["0x100","latest",[]])["error"]["code"]==-32602
    a=int(rpc("eth_getBalance",[sender.address,"latest"]),16)
    assert a==1_000_000*VALUE
    tx={"chainId":CHAIN,"nonce":0,"to":receiver.address,"value":VALUE,
        "gas":21000,"gasPrice":max(10**9,int(rpc("eth_gasPrice"),16))}
    signed=sender.sign_transaction(tx)
    h=rpc("eth_sendRawTransaction",["0x"+signed.raw_transaction.hex().removeprefix("0x")])
    for _ in range(60):
        receipt=rpc("eth_getTransactionReceipt",[h])
        if receipt:break
        time.sleep(2)
    else:raise RuntimeError("Not mined")
    assert receipt["status"]=="0x1"
    assert int(rpc("eth_getBalance",[receiver.address,"latest"]),16)==VALUE
    assert get("/api/address?address="+receiver.address)["balanceWei"]==str(VALUE)
    assert get("/api/transaction?hash="+h)["receipt"]["status"]=="0x1"
    assert get("/api/status")["height"]>=int(receipt["blockNumber"],16)
    with urlopen(BASE+"/",timeout=10) as r:assert b"ALEK" in r.read()
    with open("/tmp/alk-ci-tx","w") as f:f.write(h)
    print("Signed native transfer, explorer, allowlist verified",h)
if __name__=="__main__":main()
