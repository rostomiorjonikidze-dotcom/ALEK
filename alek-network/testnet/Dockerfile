FROM hyperledger/besu:26.11.3
USER root
RUN apt-get update && apt-get install -y --no-install-recommends python3 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY prepare.py qbft-template.json smoke.py host_runner.py host_status.py explorer.py explorer.html /app/
ENV ALK_DATA_DIR=/data PORT=8080 ALK_ENABLE_RPC_GATEWAY=0 ALK_ENABLE_RPC_WRITES=0
EXPOSE 8080
ENTRYPOINT ["python3","/app/host_runner.py"]
