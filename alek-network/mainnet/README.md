# ALEK Mainnet — production configuration, not launched

This directory is distinct from `testnet`. The template has no validator extraData and no funded accounts. Do not start a node from it. Chain ID 73190603 is provisional until registry and replay-domain checks. Native ALK uses 18 decimals; no block rewards are configured. The final supply is deliberately unspecified pending legacy reconciliation and audited migration. Do not copy the disposable testnet treasury or validator keys.

Production requires independent operators controlling at least four QBFT validators, separately secured node keys, persistent volumes, backups, an authenticated administrative interface and a separate bounded public RPC gateway. Public RPC nodes must not expose validator administration. A single Railway Trial instance is not a redundant production network and cannot guarantee continued operation. No new paid hosting or deployment has been authorized by this manifest.

The legacy snapshot tool is under `../migration`. A failed creation receipt check or any supply mismatch blocks the issuance of native ALK. A review ledger is not a mint authorization. Complete the audited settlement process and approve the final genesis and validator list before launch. The existing public testnet remains separate.
