#!/usr/bin/env python3
"""Staging explorer and bounded JSON-RPC gateway. No custody or admin methods."""
import os,json,time,re,threading
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from urllib.parse import urlsplit,parse_qs
from urllib.request import Request,urlopen
from explorer import get_data,PAGE
from smoke import rpc,CHAIN_ID

RPC_URL=os.environ.get("ALK_PUBLIC_RPC_URL","")
WRITES=os.environ.get("ALK_ENABLE_RPC_WRITES","0")=="1"
GATEWAY=os.environ.get("ALK_ENABLE_RPC_GATEWAY","0")=="1"
MAX_BODY=32768
READ_METHODS={
 "eth_chainId":0,"net_version":0,"net_peerCount":0,"web3_clientVersion":0,
 "eth_blockNumber":0,"eth_gasPrice":0,"eth_maxPriorityFeePerGas":0,
 "eth_getBalance":2,"eth_getTransactionCount":2,"eth_getCode":2,
 "eth_getBlockByNumber":2,"eth_getBlockByHash":2,
 "eth_getTransactionByHash":1,"eth_getTransactionReceipt":1,
 "eth_call":2,"eth_estimateGas":1,"eth_feeHistory":3,
}
LOCK=threading.Lock()
TOKENS=30.0
LAST=time.monotonic()
SLOTS=threading.BoundedSemaphore(12)

def permit():
    global TOKENS,LAST
    with LOCK:
        now=time.monotonic()
        TOKENS=min(30,TOKENS+(now-LAST)*10)
        LAST=now
        if TOKENS<1:return False
        TOKENS-=1
        return True

def err(i,code,message):
    return {"jsonrpc":"2.0","id":i,"error":{"code":code,"message":message}}

def validate(body):
    if not isinstance(body,dict) or body.get("jsonrpc")!="2.0" or "id" not in body:
        return None,err(None,-32600,"Invalid request; batches and notifications disabled")
    i=body["id"]
    if i is not None and (isinstance(i,bool) or not isinstance(i,(str,int)) or len(str(i))>128):
        return None,err(None,-32600,"Invalid request id")
    method=body.get("method")
    p=body.get("params",[])
    if not isinstance(method,str) or not isinstance(p,list):
        return None,err(i,-32602,"Invalid parameters")
    if method=="eth_sendRawTransaction":
        if not WRITES:return None,err(i,-32601,"Transaction relay disabled")
        if len(p)!=1 or not isinstance(p[0],str) or not re.fullmatch(r"0x(?:[a-fA-F0-9]{2}){1,8192}",p[0]):
            return None,err(i,-32602,"Invalid signed transaction")
    elif method not in READ_METHODS:
        return None,err(i,-32601,"Method not allowed")
    elif len(p)!=READ_METHODS[method] and not (method=="eth_estimateGas" and len(p)==2):
        return None,err(i,-32602,"Invalid parameter count")
    if method=="eth_feeHistory":
        try:
            if not 1<=int(p[0],16)<=32:raise ValueError()
        except (ValueError,TypeError):
            return None,err(i,-32602,"Fee history limited to 32 blocks")
        if not isinstance(p[2],list) or len(p[2])>10:
            return None,err(i,-32602,"Too many reward percentiles")
    if method in ("eth_call","eth_estimateGas"):
        if not isinstance(p[0],dict):return None,err(i,-32602,"Invalid call")
        try:
            if int(p[0].get("gas","0x2dc6c0"),16)>3000000:raise ValueError()
        except (ValueError,TypeError):
            return None,err(i,-32602,"Call gas limited to 3 million")
        p[0]={**p[0],"gas":p[0].get("gas","0x2dc6c0")}
    return {"jsonrpc":"2.0","id":i,"method":method,"params":p},None

def forward(body):
    req,error=validate(body)
    if error:return error
    if not GATEWAY:return err(req["id"],-32601,"RPC gateway disabled")
    if int(rpc("eth_chainId"),16)!=CHAIN_ID:return err(req["id"],-32000,"Wrong upstream chain")
    r=Request("http://127.0.0.1:8545",data=json.dumps(req).encode(),headers={"Content-Type":"application/json"})
    with urlopen(r,timeout=8) as response:
        payload=response.read(2*1024*1024+1)
    if len(payload)>2*1024*1024:return err(req["id"],-32000,"Response exceeds limit")
    return json.loads(payload)

def health():
    chain=int(rpc("eth_chainId"),16)
    height=int(rpc("eth_blockNumber"),16)
    block=rpc("eth_getBlockByNumber",["latest",False])
    peers=int(rpc("net_peerCount"),16)
    age=time.time()-int(block["timestamp"],16)
    ok=chain==CHAIN_ID and height>=2 and peers>=2 and -10<=age<30
    return {"network":"ALEK staging devnet (no real value)","chainId":chain,
            "height":height,"peers":peers,"genesisHash":rpc("eth_getBlockByNumber",["0x0",False])["hash"],"healthy":ok}

class Server(ThreadingHTTPServer):
    daemon_threads=True
    request_queue_size=32
    def process_request(self,request,address):
        if not SLOTS.acquire(blocking=False):
            self.shutdown_request(request);return
        try:super().process_request(request,address)
        except BaseException:SLOTS.release();raise
    def process_request_thread(self,request,address):
        try:super().process_request_thread(request,address)
        finally:SLOTS.release()

class Handler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup();self.connection.settimeout(10)
    def log_message(self,*args):pass
    def respond(self,status,body,mime="application/json",cors=False):
        if not isinstance(body,bytes):body=json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type",mime)
        self.send_header("Content-Length",str(len(body)))
        self.send_header("Cache-Control","no-store")
        self.send_header("X-Content-Type-Options","nosniff")
        self.send_header("Content-Security-Policy","default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'")
        if cors:
            self.send_header("Access-Control-Allow-Origin","*")
            self.send_header("Access-Control-Allow-Methods","POST, OPTIONS")
            self.send_header("Access-Control-Allow-Headers","Content-Type")
        self.end_headers();self.wfile.write(body)
    def do_GET(self):
        u=urlsplit(self.path)
        if u.path=="/":return self.respond(200,PAGE.read_bytes(),"text/html; charset=utf-8")
        if u.path=="/api/config":
            return self.respond(200,{"chainId":CHAIN_ID,"network":"ALEK Staging Devnet","symbol":"ALK","rpcUrl":RPC_URL if GATEWAY else "","writes":GATEWAY and WRITES})
        if u.path=="/health":
            try:d=health();return self.respond(200 if d["healthy"] else 503,d)
            except Exception:return self.respond(503,{"healthy":False})
        if not permit():return self.respond(429,{"error":"Rate limit"})
        try:return self.respond(200,get_data(u.path,parse_qs(u.query)))
        except ValueError as e:return self.respond(400,{"error":str(e)})
        except FileNotFoundError:return self.respond(404,{"error":"Not found"})
        except Exception:return self.respond(503,{"error":"Network unavailable"})
    def do_OPTIONS(self):
        if self.path!="/rpc":return self.respond(404,{"error":"Not found"})
        self.respond(204,b"",cors=True)
    def do_POST(self):
        if self.path!="/rpc":return self.respond(404,{"error":"Not found"})
        if not GATEWAY:return self.respond(403,err(None,-32601,"RPC gateway disabled"),cors=True)
        if not permit():return self.respond(429,err(None,-32000,"Rate limit"),cors=True)
        try:
            n=int(self.headers.get("Content-Length","0"))
            if not 0<n<=MAX_BODY:return self.respond(413,err(None,-32600,"Invalid request size"),cors=True)
            data=json.loads(self.rfile.read(n))
        except (ValueError,UnicodeError,OSError):return self.respond(400,err(None,-32700,"Invalid JSON"),cors=True)
        try:return self.respond(200,forward(data),cors=True)
        except Exception:return self.respond(503,err(data.get("id") if isinstance(data,dict) else None,-32000,"Upstream unavailable"),cors=True)
if __name__=="__main__":
    Server(("0.0.0.0",int(os.environ.get("PORT","8080"))),Handler).serve_forever()
