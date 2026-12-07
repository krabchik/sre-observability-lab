TOKEN=${TOKEN:-dbaa7b35ebf171ade68e298321eecfa3dd8cba6ee168bfc8}

for i in $(seq 1 1000000); do
  curl --silent --location 'http://localhost:8081/api/orders' \
    --header "X-Session-Token: $TOKEN" \
    --data '{"items":[{"product_id":2,"quantity":1}]}' >/dev/null &
  sleep 0.01
done
wait