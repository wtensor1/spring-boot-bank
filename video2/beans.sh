#!/bin/bash
# The experiments for video 2.   bash beans.sh   Result: beans.txt. A = our app, B = without @Service, C = without @Service but with a @Bean method
set -u; export MSYS_NO_PATHCONV=1; cd "$(dirname "$0")"; N=bank-lab; S=$N-v2; K=$(cygpath -m "$(mktemp -d)"); mkdir "$K/pub"; PW=$(openssl rand -hex 12); IMG=eclipse-temurin:21-jre
end() { docker rm -f $(docker ps -aq --filter "name=^$S") >/dev/null 2>&1; for v in a c; do docker exec $N-db psql -U postgres -qc "drop database if exists beans_$v with (force)"; done >/dev/null 2>&1; docker exec $N-db psql -U postgres -qc "drop role if exists beans_app" >/dev/null 2>&1; docker stop $N-db >/dev/null; rm -rf "$K"; }; trap end EXIT
bash ../lab/lab.sh db; printf '%s\n' "create role beans_app login password '$PW';" "create database beans_a owner beans_app;" "create database beans_c owner beans_app;" | docker exec -i $N-db psql -U postgres -q
for v in a b c; do mkdir -p "$K/$v"; cp -r ../lab/pom.xml ../lab/src "$K/$v/"; rm -r "$K/$v/src/test"; J="$K/$v/src/main/java"; mkdir "$J/external"; cp extra/Inspect.java "$J/bank/"; cp extra/NextDoor.java "$J/external/"; [ $v = a ] || sed -i '/^@Service$/d' "$J/bank/TransferService.java"; done
cp extra/BankConfiguration.java "$K/c/src/main/java/bank/"; mkdir -p "$K/a/src/test/java/bank"; cp extra/BankerTest.java "$K/a/src/test/java/bank/"
# the build of A also runs the test with the stand-in: that container has no network to a database
for v in a b c; do docker run --rm --name $S-mvn-$v -m 1300m --cpus 3 -v "$K/$v:/app" -v $N-m2:/root/.m2 -w /app maven:3.9.16-eclipse-temurin-21 mvn -B -ntp package > "$K/$v.build" 2>&1 & done; wait
b64() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }; openssl genrsa -out "$K/k.pem" 2048 2>/dev/null; openssl rsa -in "$K/k.pem" -pubout -out "$K/pub/office.pub" 2>/dev/null
H=$(printf '{"alg":"RS256"}' | b64); C=$(printf '{"sub":"maya","aud":"bank","scope":"transfer","exp":%s}' $(($(date +%s) + 900)) | b64); PASS="$H.$C.$(printf '%s.%s' "$H" "$C" | openssl dgst -sha256 -sign "$K/k.pem" -binary | b64)"
run() { docker run -d --name $S-$1 --network $N -m 700m --cpus 2 -v "$K/$1/target:/app:ro" -v "$K/pub:/key:ro" -w /app -e DB_USER=beans_app -e DB_PASSWORD="$PW" -e SPRING_DATASOURCE_URL=jdbc:postgresql://$N-db:5432/beans_${1/b/a} -e PASS_OFFICE_KEY=file:/key/office.pub -e LOGGING_LEVEL_ORG_HIBERNATE_SQL=debug $IMG java -jar bank.jar $2 >/dev/null; }
run a --debug; run c ""; for i in $(seq 200); do [ "$(for v in a c; do docker logs $S-$v 2>&1 | grep -c 'next door'; done | tr -d '\n')" = 11 ] && break; sleep .25; done; run b ""; docker wait $S-b > "$K/b.exit"
for v in a b c; do docker logs $S-$v > "$K/$v.log" 2>&1; done; pay() { docker exec $S-$1 curl -s -w ' [%{http_code}]' -H "Authorization: Bearer $PASS" -H 'Content-Type: application/json' -d '{"from":"A1","to":"B2","amount":50}' localhost:8080/transfers; echo; }
look() { grep -oE '(inspect +: .*|Started BankApp|select .*from account.*)' "$K/$1.log" | sed 's/^inspect *: //'; }
{ echo "# $(date -u +%F), Spring Boot $(grep -A3 starter-parent ../lab/pom.xml | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1), Java 21, PostgreSQL 18.6"
  echo "## searches in our app"; for w in "implements AccountRepository" "new TransferService" "new TransferReceipt"; do echo "$w: $(grep -rF "$w" ../lab/src/main/java | wc -l)"; done
  echo "## compiled"; for v in a b c; do echo "$v: $(grep -oE 'BUILD [A-Z]+' "$K/$v.build")"; done; echo "## test with a stand-in clerk"; grep -oE 'Tests run: .*Time.*' "$K/a.build" | head -1
  echo "## A our app"; look a; pay a
  echo "## B without @Service: exit $(cat "$K/b.exit")"; sed -n '/APPLICATION FAILED/,$p' "$K/b.log" | grep -v '^\**$' | head -14
  echo "## C without @Service, with a @Bean method that calls new"; look c; pay c
  echo "## --debug, from A"; grep -m1 -A4 -E '^   [A-Za-z]*JpaRepositories[A-Za-z]*AutoConfiguration matched' "$K/a.log"; sed -n '/^Negative matches/,/^Exclusions/p' "$K/a.log" | grep -B4 -A2 'SecurityFilterChain' | head -14; } > beans.txt 2>&1
grep -qF "$PW" beans.txt && echo "PASSWORD LEAK"; grep -E "ERROR|FAIL" "$K"/*.build | head -5 | cut -c1-300; cut -c1-330 beans.txt
