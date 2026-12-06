# ALEK Network — native ALK (development only)
Status: initial prototype, not a running testnet or mainnet. No real assets have been migrated.

## Design
- Independent EVM network using Hyperledger Besu QBFT, four initial validators.
- Native currency ALK, 18 decimals, maximum initial issuance 1,000,000 ALK; block reward zero. This cap assumes unchanged consensus/genesis rules.
- Provisional local chain ID 73190601; check collision and select a separate public testnet/mainnet ID before launch.
- Two-second target blocks. Validator membership is permissioned, not decentralized proof of stake.
- Legacy Ethereum token reference: 0x6B6Ecc1B213aF556E240290E677A09D565D085c4. Contract supply and ownership must be independently verified before migration.
- Never commit wallet seeds, node keys, generated runtime data or real-holder allocations.

## Run locally
Install Python 3 and a supported Besu release, using a disposable test-only wallet. From this folder:
```sh
python3 prepare.py --self-test
python3 prepare.py --address YOUR_TEST_PUBLIC_EVM_ADDRESS
besu operator generate-blockchain-config --config-file=qbft-local.json --to=networkFiles --private-key-file-name=key
```
Replace the placeholder with your own disposable public address. Follow the official four-node QBFT tutorial to copy the generated node keys and start nodes on distinct P2P ports. Restrict HTTP RPC to localhost, enable ETH and NET only on the wallet RPC, and keep validator administration private.
Official tutorial: https://docs.besu-eth.org/private-networks/tutorials/qbft
Wallet settings for local testing: network name ALEK Local Devnet, chain ID 73190601, currency symbol ALK, RPC http://127.0.0.1:8545 (only after the RPC node is started). Do not use any mainnet wallet funds.
Smoke checks: eth_chainId, eth_blockNumber (must advance), eth_getBalance for funded address, signed transfer between disposable addresses and receipt, restart recovery, one validator outage.
The initial all-supply dev allocation is NOT the final distribution.

## Migration gates
1. Verify Ethereum contract bytecode, decimals, supply, transfer history, actual holders, liquidity/escrow and privileges at a finalized snapshot. Reconcile balances exactly.
2. Select audited 1:1 lock-and-release or burn-and-claim design; no double counting or simultaneous spendable duplication. Preserve custody and exchange balances with explicit arrangements.
3. Deploy a disposable testnet, test four separate validators, RPC, block explorer, wallet transfers, failure recovery and supply invariants.
4. Obtain independent security review, legal review for public offering/listing, user approval of genesis allocations and migration process; verify chain ID and hosting budget.
5. Launch public network only after all gates pass. No automatic transfer or burn of the old token.

## Automated Docker devnet
Requires Python 3.9+, Docker and Docker Compose v2 on Linux or macOS. Uses pinned Besu 26.11.3. All keys and blockchain data remain under ignored runtime/ with restricted permissions. The RPC is available only on the local host; this is not a public testnet. Choose an unused subnet/port if the defaults conflict.

```sh
python3 prepare.py --self-test
python3 devnet.py self-test
python3 devnet.py init --address YOUR_TEST_PUBLIC_EVM_ADDRESS
python3 devnet.py up
python3 smoke.py --address YOUR_TEST_PUBLIC_EVM_ADDRESS
python3 devnet.py logs
python3 devnet.py down
```
The GitHub Actions workflow attempts an isolated network launch and tests genesis allocation, chain identity, peer count, block progression and one validator outage. It does not publish an RPC or migrate any Ethereum tokens. Wallet transfer and explorer tests remain separate gates.

## Local Explorer and wallet setup
After starting the local devnet, run `python3 explorer.py` and open http://127.0.0.1:8080. The page shows actual block height, peers, recent blocks, address balances and transactions from the local node. It can request network addition in a compatible browser wallet; browser-specific localhost restrictions may require manual setup. Wallet private keys are never sent to the explorer. No public hosting is configured.
CI uses an explicitly public disposable private key (integer 1) to sign a native 1 ALK transaction and verify the receipt, sender/receiver balances, gas fee and explorer API results. Never fund that key on a real network. No production key or token migration is involved.

## Persistent staging host (not deployed)
This is a single-container, four-validator prototype, not a fault-independent network or a public RPC. It uses the same provisional private chain ID as local development. Do not mix it with another chain or reuse it for public testnet/mainnet.
- Build context: alek-network/testnet; Dockerfile: Dockerfile.
- Mount a persistent volume at /data. Set ALK_TEST_TREASURY_ADDRESS to a disposable public address whose key is controlled securely by the operator. Do not use CI keys or a real wallet. The variable is only used for first initialization; subsequent runs reuse the saved genesis and validator keys. Never delete or recreate the volume to restart the service.
- Health path: /health; HTTP port: PORT (8080 default). JSON-RPC is loopback-only; the HTTP status service cannot submit transactions or forward arbitrary requests.
- The current container runs as root to accommodate volume permissions. Before exposing any endpoint publicly, harden to a non-root runtime, introduce request limits, separate public RPC from validator nodes, select unique chain IDs, audit and protect keys, and move validators onto independent hosts. A single host failure stops all four validators.
- Railway setup (not applied): create a separate project, set the source branch to feature/aleK-native-testnet and build root to /alek-network/testnet, provision a persistent volume /data, set the public test treasury address, and use /health. Confirm resource budget first; always-on Java processes and storage may incur recurring charges. No existing trading service should be modified.
- CI workflow alk-persistent.yml checks health, genesis identity and block height after container recreation using a disposable volume. It does not publish the staging endpoint or reserve paid resources.

## Integrated staging Explorer and RPC gateway
The host now serves the explorer at /, health at /health, network configuration at /api/config, and an opt-in JSON-RPC endpoint at /rpc. This supersedes the earlier status-only HTTP description. Defaults: ALK_ENABLE_RPC_GATEWAY=0 and ALK_ENABLE_RPC_WRITES=0. Only after an explicit staging deployment approval and a controlled access/security review, enable the gateway with ALK_ENABLE_RPC_GATEWAY=1 and set ALK_PUBLIC_RPC_URL to the real HTTPS endpoint. Transaction relay remains disabled until ALK_ENABLE_RPC_WRITES=1 is explicitly enabled. The gateway supports a restricted list of methods, bounded request/response sizes, global rate limiting and concurrent connection limits. It accepts signed transactions only, never seeds or private keys. It is not a production-grade internet-facing RPC; independent audit, TLS/edge controls and abuse tests are still required.
The persistent CI test enables RPC and signed transfers in an isolated localhost container, uses publicly known disposable keys, checks explorer balances/receipts, rejects admin and unsigned transaction methods, and tests the receipt and balance after container recreation. CI funds are worthless and not a migration of the existing token.
Railway project ALEK Network has staged configuration only. Before applying: supply a dedicated test-wallet public address (ALK_TEST_TREASURY_ADDRESS), verify actual plan and spending cap, review memory and disk usage, then explicitly approve deploy. No public domain is configured and the four validators remain on one host. Never apply the staging genesis allocation to mainnet.
