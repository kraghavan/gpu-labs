#!/bin/bash
export PATH=$HOME/work/nvke/cli/bin:$PATH
O=~/runs/e2/etcd-rollout-observation.tsv; printf "utc\tstatus\tetcdEncrypted\tupdateInProgress\tcp_nodes\n" > $O
for i in $(seq 1 20); do
  T=$(rm -f ~/.cache/nvkectl/tokens.json; nvkectl get clusters >/dev/null 2>&1; jq -r ".\"http://localhost:8080\".token" ~/.cache/nvkectl/tokens.json)
  j=$(curl -s localhost:8080/api/clusters/55403c03-6e7d-4d58-8314-561f01900dc5 -H "Authorization: Bearer $T")
  st=$(nvkectl get clusters | awk "\$1==\"my-cluster\"{print \$4}")
  cp=$(kubectl --kubeconfig ~/work/nvke/my-cluster.kubeconfig get nodes --no-headers 2>/dev/null | awk "\$3~/control-plane/{print \$1\":\"\$2}" | tr "\n" " ")
  printf "%s\t%s\t%s\t%s\t%s\n" "$(date -u +%T)" "$st" "$(jq -r .etcdEncrypted <<<"$j")" "$(jq -c ".conditions.updateInProgress // null" <<<"$j")" "$cp" >> $O
  sleep 30
done; echo done >> $O
