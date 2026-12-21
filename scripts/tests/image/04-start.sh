#!/usr/bin/env bash
# Test Docker Image.
# Called by .github/workflows/build-and-push.yml on the freshly built image polarion:test.
set -e

echo "🚀 Starting container for testing..."
docker run -d \
  --name polarion-test \
  -p 80:80 \
  -p 5433:5433 \
  -p 5005:5005 \
  -e JAVA_OPTS="-Xmx4g -Xms4g" \
  -e JDWP_ENABLED=true \
  polarion:test

echo "⏳ Monitoring JVM startup..."
# Give it a moment to crash if VM options are wrong
sleep 10
if docker logs polarion-test 2>&1 | grep -E -q "Unrecognized VM option|Could not create the Java Virtual Machine|Program will exit"; then
   echo "❌ FATAL: JVM failed to start! Check your JAVA_OPTS or polarion.ini."
   docker logs polarion-test
   exit 1
fi

echo "⏳ Waiting for PostgreSQL to be ready..."
timeout 120s bash -c 'until nc -z localhost 5433; do sleep 2; done'

echo "🔍 Verifying Database Connection..."
sudo apt-get update && sudo apt-get install -y postgresql-client
export PGPASSWORD=polarion
if psql -h localhost -p 5433 -U polarion -d polarion -c '\l'; then
  echo "✅ Database connection successful! (Port 5433)"
else
  echo "❌ Database connection failed!"
  docker logs polarion-test
  exit 1
fi

echo "🔍 Verifying JDWP Debug Port (5005)..."
if timeout 15s bash -c 'until nc -z localhost 5005; do sleep 1; done'; then
   echo "✅ JDWP Port 5005 is open"
else
   echo "❌ JDWP Port 5005 is closed"
   exit 1
fi

 echo "🔍 Verifying Apache Web Server (Port 80)..."
 if timeout 30s bash -c 'until nc -z localhost 80; do sleep 2; done'; then
   echo "✅ Apache Port 80 is open"
 else
   echo "❌ Apache Port 80 is NOT open"
   exit 1
 fi

echo "⏳ Waiting for log file /var/log/polarion/polarion.log..."
timeout 120s bash -c 'until docker exec polarion-test ls /var/log/polarion/polarion.log >/dev/null 2>&1; do sleep 5; done'

echo "📜 Streaming Polarion logs live..."
docker exec polarion-test tail -f /var/log/polarion/polarion.log &
TAIL_PID=$!

MAX_RETRIES=60 # 10 Minutes (60 * 10s)
RETRY_COUNT=0
SUCCESS=false

while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
  # 1. Check for the variable Success Block
  if docker exec polarion-test grep -q "Polarion started:  \[ TIME .* \]" /var/log/polarion/polarion.log 2>/dev/null; then
     echo -e "\n✅ SUCCESS: Polarion startup sequence completed!"
     SUCCESS=true
     break
  fi

  # 2. Check for Critical Errors (ignoring License and JDWP handshake warnings)
  if docker exec polarion-test sh -c '
    grep -E "ERROR|Exception|Caused by|Unrecognized VM option" /var/log/polarion/polarion.log |
    grep -v "ActivationException" |
    grep -v "No valid license found" |
    grep -v "handshake failed"
  ' | grep -q "."; then
     echo -e "\n❌ FATAL ERROR detected in logs! Aborting..."
     docker exec polarion-test sh -c "grep -E -C 3 'ERROR|Exception|Caused by' /var/log/polarion/polarion.log | grep -v 'ActivationException' | tail -n 20"
     kill $TAIL_PID 2>/dev/null || true
     exit 1
  fi

  # 3. Check if container is still running
  if [ $(docker inspect -f '{{.State.Running}}' polarion-test) != "true" ]; then
     echo -e "\n❌ Container crashed unexpectedly!"
     docker logs polarion-test
     exit 1
  fi

  echo -n "."
  sleep 10
  RETRY_COUNT=$((RETRY_COUNT+1))
done

kill $TAIL_PID 2>/dev/null || true

if [ "$SUCCESS" = "false" ]; then
   echo -e "\n❌ Timed out waiting for Polarion Phase 9 / Start Block."
   exit 1
fi
