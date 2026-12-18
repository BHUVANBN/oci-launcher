#!/usr/bin/env bash
# One round: if no "niftybot" instance exists, try the Always Free shapes once each.
# On a launch, attach the reserved IP. Prints "LAUNCHED <id>" or "NO_CAPACITY".
# Every value comes from the environment (GitHub secrets); nothing here is account-specific.
set -uo pipefail
: "${TENANCY:?}" "${AD:?}" "${SUBNET:?}" "${IMAGE_ARM:?}" "${IMAGE_X86:?}" "${SSH_KEY_FILE:?}"
NAME=${NAME:-niftybot}
IP_NAME=${IP_NAME:-niftybot-ip}

existing() {
  oci compute instance list -c "$TENANCY" --all --query \
    "data[?\"display-name\"=='$NAME' && \"lifecycle-state\"!='TERMINATED' && \"lifecycle-state\"!='TERMINATING'].id | [0]" \
    --raw-output 2>/dev/null
}
is_id() { [[ "$1" == ocid1.instance* ]]; }

attach_ip() {
  local id=$1 vnic priv ipid
  oci compute instance get --instance-id "$id" --wait-for-state RUNNING --max-wait-seconds 900 >/dev/null 2>&1
  vnic=$(oci compute vnic-attachment list -c "$TENANCY" --instance-id "$id" --query 'data[0]."vnic-id"' --raw-output)
  priv=$(oci network private-ip list --vnic-id "$vnic" --query 'data[0].id' --raw-output)
  ipid=$(oci network public-ip list -c "$TENANCY" --scope REGION --lifetime RESERVED \
    --query "data[?\"display-name\"=='$IP_NAME'].id | [0]" --raw-output)
  if oci network public-ip update --public-ip-id "$ipid" --private-ip-id "$priv" \
       --wait-for-state ASSIGNED >/dev/null 2>&1; then
    echo "IP attached"
  else
    echo "IP attach FAILED: attach $IP_NAME by hand"
  fi
}

launch() {  # shape image [extra args]
  local shape=$1 img=$2; shift 2
  oci compute instance launch --no-retry -c "$TENANCY" --availability-domain "$AD" --display-name "$NAME" \
    --shape "$shape" "$@" --image-id "$img" --subnet-id "$SUBNET" --assign-public-ip false \
    --ssh-authorized-keys-file "$SSH_KEY_FILE" --boot-volume-size-in-gbs 50 \
    --query 'data.id' --raw-output 2>&1
}

id=$(existing)
if is_id "$id"; then
  echo "Instance already exists: $id"
  attach_ip "$id"
  echo "LAUNCHED $id"
  exit 0
fi

for spec in A1_2_12 A1_1_6 MICRO; do
  case $spec in
    A1_2_12) out=$(launch VM.Standard.A1.Flex "$IMAGE_ARM" --shape-config '{"ocpus":2,"memoryInGBs":12}') ;;
    A1_1_6)  out=$(launch VM.Standard.A1.Flex "$IMAGE_ARM" --shape-config '{"ocpus":1,"memoryInGBs":6}') ;;
    MICRO)   out=$(launch VM.Standard.E2.1.Micro "$IMAGE_X86") ;;
  esac
  if is_id "$out"; then
    echo "Launched $spec: $out"
    attach_ip "$out"
    echo "LAUNCHED $out"
    exit 0
  fi
  msg=$(grep -oE '"message": "[^"]*"' <<<"$out" | head -1)
  echo "$spec: ${msg:-$(tail -c 300 <<<"$out")}"
  sleep 60   # Oracle throttles launches that come close together
done
echo "NO_CAPACITY"
