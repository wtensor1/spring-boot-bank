#!/bin/bash
# The experiments for video 4.   bash traps.sh   Result: traps.txt
set -u; export MSYS_NO_PATHCONV=1; cd "$(dirname "$0")"; N=bank-lab; S=$N-v4; K=$(cygpath -m "$(mktemp -d)"); mkdir "$K/pub"; PW=$(openssl rand -hex 12)
q() { docker exec -i $N-db psql -U postgres -q "$@"; }; end() { docker rm -f $(docker ps -aq --filter "name=^$S") >/dev/null 2>&1; for d in a b; do q -c "drop database if exists traps_$d with (force)"; done >/dev/null 2>&1; q -c "drop role if exists traps_app" >/dev/null 2>&1; docker stop $N-db >/dev/null; rm -rf "$K"; }; trap end EXIT
bash ../lab/lab.sh db; printf '%s\n' "create role traps_app login password '$PW';" "create database traps_a owner traps_app;" "create database traps_b owner traps_app;" | q
cp -r ../lab/pom.xml ../lab/src "$K/"; rm -r "$K/src/test"; cp extra/Traps.java "$K/src/main/java/bank/"; openssl genrsa 2048 2>/dev/null | openssl rsa -pubout -out "$K/pub/office.pub" 2>/dev/null
docker run --rm --name $S-mvn -m 1500m --cpus 4 -v "$K:/app" -v $N-m2:/root/.m2 -w /app maven:3.9.16-eclipse-temurin-21 mvn -q -B -ntp package > "$K/build" 2>&1 || { grep ERROR "$K/build" | head -8; exit 1; }
run() { docker run -d --name $S-$1 --network $N -m 700m --cpus 2 -v "$K/target:/app:ro" -v "$K/pub:/key:ro" -w /app -e DB_USER=traps_app -e DB_PASSWORD="$PW" -e SPRING_DATASOURCE_URL=jdbc:postgresql://$N-db:5432/traps_$1 -e PASS_OFFICE_KEY=file:/key/office.pub -e SPRING_PROFILES_ACTIVE=$2 -e LOGGING_LEVEL_ORG_HIBERNATE_SQL=debug eclipse-temurin:21-jre java -jar bank.jar >/dev/null; }
run a plain; run b all; for i in $(seq 200); do docker logs $S-a 2>&1 | grep -q 'at the end' && docker logs $S-b 2>&1 | grep -q 'checked exception:' && break; docker ps -q --filter name=$S-a | grep -q . || break; sleep .25; done
look() { docker logs $S-$1 2>&1 | grep -E ' traps +: |APPLICATION FAILED|update account' | sed -E 's/^.* traps +: //; s/^.*(update account)/\1/' | awk '!/^update/ || !s[$0]++'; }
{ echo "# $(date -u +%F), Spring Boot 4.2.1, Java 21, PostgreSQL 18.6"; echo "## normal rules"; look a; echo "## one rule for the whole app: rollbackOn = ALL_EXCEPTIONS"; look b; } > traps.txt; cat traps.txt
