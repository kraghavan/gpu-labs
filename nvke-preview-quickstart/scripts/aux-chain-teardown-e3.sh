#!/bin/bash
until grep -q "^done" ~/runs/e2/etcd-rollout-observation.tsv 2>/dev/null; do sleep 10; done
bash ~/04-teardown-quickstart.sh > ~/teardown.console 2>&1
grep -q "teardown complete" ~/runs/teardown.log || { echo "TEARDOWN FAILED" > ~/chain.status; exit 1; }
echo "e3 running" > ~/chain.status
bash ~/05-e3-nvkr-build.sh > ~/e3.console 2>&1; echo "e3 rc=$?" > ~/chain.status
