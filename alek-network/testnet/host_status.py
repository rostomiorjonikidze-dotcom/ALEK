#!/usr/bin/env python3
"""Minimal status server; no public RPC, wallet custody or arbitrary forwarding."""
import os,json,time
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from smoke import rpc,CHAIN_ID
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path not in ("/","/health"):
            self.send_error(404);return
        try:
            chain=int(rpc("eth_chainId"),16)
            height=int(rpc("eth_blockNumber"),16)
            block=rpc("eth_getBlockByNumber",["latest",False])
            peers=int(rpc("net_peerCount"),16)
            age=time.time()-int(block["timestamp"],16)
            ok=chain==CHAIN_ID and height>=2 and peers>=2 and -10<=age<30
            body={"network":"ALEK staging devnet (no real value)","chainId":chain,
                  "height":height,"peers":peers,"genesisHash":rpc("eth_getBlockByNumber",["0x0",False])["hash"],"healthy":ok}
        except Exception:
            ok=False;body={"healthy":False,"network":"ALEK staging devnet"}
        self.send_response(200 if ok else 503)
        self.send_header("Content-Type","application/json")
        self.send_header("Cache-Control","no-store")
        self.end_headers();self.wfile.write(json.dumps(body).encode())
if __name__=="__main__":
    ThreadingHTTPServer(("0.0.0.0",int(os.environ.get("PORT","8080"))),Handler).serve_forever()
