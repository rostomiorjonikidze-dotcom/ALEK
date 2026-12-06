#!/usr/bin/env python3
"""Read-only local ALK explorer. No wallet custody, no arbitrary RPC forwarding."""
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit, parse_qs
import re
from smoke import rpc, CHAIN_ID

PAGE = Path(__file__).with_name("explorer.html")

def get_data(path, q):
    if int(rpc("eth_chainId"),16) != CHAIN_ID:
        raise RuntimeError("Unexpected RPC network")
    if path == "/api/status":
        height = int(rpc("eth_blockNumber"),16)
        blocks = [rpc("eth_getBlockByNumber",[hex(n),False]) for n in range(height,max(-1,height-10),-1)]
        return {"chainId":CHAIN_ID,"height":height,"peers":int(rpc("net_peerCount"),16),"blocks":blocks}
    if path == "/api/address":
        address = q.get("address",[""])[0]
        if not re.fullmatch(r"0x[0-9a-fA-F]{40}",address):
            raise ValueError("Invalid address")
        return {"address":address,"balanceWei":str(int(rpc("eth_getBalance",[address,"latest"]),16)),
                "nonce":int(rpc("eth_getTransactionCount",[address,"latest"]),16)}
    if path == "/api/transaction":
        h = q.get("hash",[""])[0]
        if not re.fullmatch(r"0x[0-9a-fA-F]{64}",h):
            raise ValueError("Invalid transaction hash")
        return {"transaction":rpc("eth_getTransactionByHash",[h]),"receipt":rpc("eth_getTransactionReceipt",[h])}
    raise FileNotFoundError()

class Handler(BaseHTTPRequestHandler):
    def respond(self,status,body,mime):
        self.send_response(status)
        self.send_header("Content-Type",mime)
        self.send_header("Cache-Control","no-store")
        self.send_header("X-Content-Type-Options","nosniff")
        self.send_header("Content-Security-Policy","default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'")
        self.end_headers()
        self.wfile.write(body)
    def do_GET(self):
        u = urlsplit(self.path)
        if u.path == "/":
            return self.respond(200,PAGE.read_bytes(),"text/html; charset=utf-8")
        try:
            result = get_data(u.path,parse_qs(u.query))
            status = 200
        except ValueError as e:
            result,status = {"error":str(e)},400
        except FileNotFoundError:
            result,status = {"error":"Not found"},404
        except Exception:
            result,status = {"error":"Local ALK RPC unavailable or wrong network"},503
        self.respond(status,json.dumps(result).encode(),"application/json")

if __name__=="__main__":
    print("Local explorer: http://127.0.0.1:8080")
    ThreadingHTTPServer(("127.0.0.1",8080),Handler).serve_forever()
