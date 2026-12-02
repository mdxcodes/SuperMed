#!/usr/bin/env bash
set -e
fuser -k 3000/tcp 8080/tcp 2>/dev/null || true
cd /secondary/Ambulance_Emergency_Responder/clean-project/android_app/backend
nohup env PORT=8080 npm run dev > /tmp/supermed-backend.log 2>&1 &
for i in $(seq 1 15); do
curl -s http://127.0.0.1:8080/health >/dev/null 2>&1 && break
sleep 1
done
adb reverse tcp:8080 tcp:8080 || true
adb shell am start -n com.supermed.app/.MainActivity || true
echo "SuperMed backend running on :8080 and phone tunnel active."
