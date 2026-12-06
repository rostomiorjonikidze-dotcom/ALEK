#!/usr/bin/env python3
"""Signed native ALK transfer using a publicly known, disposable CI key."""
import time
from eth_account import Account
from smoke import rpc, CHAIN_ID

# Private key 1 is PUBLIC and unsafe for real funds. Never reuse outside this devnet.
SENDER = Account.from_key(bytes.fromhex("00"*31+"01"))
RECIPIENT = "0x" + "cd"*20
VALUE = 10**18

def balance(address):
    return int(rpc("eth_getBalance",[address,"latest"]),16)

def main():
    assert int(rpc("eth_chainId"),16) == CHAIN_ID, "Wrong chain"
    a, b = balance(SENDER.address), balance(RECIPIENT)
    assert a >= 2*VALUE, "Test account not funded"
    tx = {"chainId":CHAIN_ID,"nonce":int(rpc("eth_getTransactionCount",[SENDER.address,"pending"]),16),
          "to":Account.from_key(bytes.fromhex("00"*31+"02")).address,
          "value":VALUE,"gas":21000,"gasPrice":max(10**9,int(rpc("eth_gasPrice"),16))}
    recipient = tx["to"]
    b = balance(recipient)
    signed = SENDER.sign_transaction(tx)
    tx_hash = rpc("eth_sendRawTransaction",["0x"+signed.raw_transaction.hex().removeprefix("0x")])
    for _ in range(60):
        receipt = rpc("eth_getTransactionReceipt",[tx_hash])
        if receipt is not None:
            break
        time.sleep(2)
    else:
        raise RuntimeError("Transaction not mined")
    assert int(receipt["status"],16)==1
    fee = int(receipt["gasUsed"],16)*int(receipt.get("effectiveGasPrice",hex(tx["gasPrice"])),16)
    assert balance(recipient)==b+VALUE
    assert balance(SENDER.address)==a-VALUE-fee
    from explorer import get_data
    status = get_data("/api/status", {})
    assert status["chainId"] == CHAIN_ID and status["height"] >= int(receipt["blockNumber"],16)
    assert get_data("/api/address", {"address":[recipient]})["balanceWei"] == str(b+VALUE)
    assert get_data("/api/transaction", {"hash":[tx_hash]})["receipt"]["status"] == "0x1"
    print("Signed native 1 ALK transfer and explorer lookups verified:",tx_hash,"fee_wei:",fee)

if __name__=="__main__":
    main()
