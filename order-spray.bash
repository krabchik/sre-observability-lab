if [[ "$TOKEN" == "" ]]; then
    TOKEN=$(curl -s -X POST http://localhost:8080/api/session \
        -H 'Content-Type: application/json' \
        -d '{"name":"admin"}' | jq -r '.token')
fi

echo $TOKEN

for i in $(seq 1 1000000); do
  curl --silent --location 'http://localhost:8080/api/orders' \
    --header "X-Session-Token: $TOKEN" \
    --data '{"items":[{"product_id":2,"quantity":1}]}' >/dev/null
  sleep 2
done
