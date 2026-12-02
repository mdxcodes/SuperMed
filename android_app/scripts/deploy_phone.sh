#!/usr/bin/env bash
#
# Deploy Flutter APK to a connected physical Android phone.
# Also configures adb reverse and prints the laptop's LAN IP for wireless testing.
#
# Usage: scripts/deploy_phone.sh
#
# This script performs:
#   1. Checks that Docker PostgreSQL and the Node.js backend (:8080) are running.
#   2. Detects connected physical Android devices via `adb devices`.
#   3. Configures `adb reverse tcp:8080 tcp:8080` automatically for USB-connected phones.
#      Also prints the laptop's local Wi-Fi LAN IP for wireless testing.
#   4. Builds the Flutter APK and installs/launches it on the physical phone.
#
# Requirements:
#   - Flutter SDK must be on PATH
#   - adb must be available and connected to a phone
#   - Node.js backend running on port 8080
#   - Docker PostgreSQL running and healthy
#

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_ROOT="$SCRIPT_DIR"
ANDROID_APP_DIR="$PROJECT_ROOT/android_app"

# ─── Helper functions ───────────────────────────────────────────────────────

log() {
  echo "[$(date '+%H:%M:%S')] $1"
}

log_error() {
  echo "[$(date '+%H:%M:%S')] ERROR: $1" >&2
}

check_prerequisites() {
  log "Checking prerequisites..."

  # Check Flutter
  if ! command -v flutter &>/dev/null; then
    log_error "Flutter CLI not found on PATH. Please install Flutter SDK."
    exit 1
  fi

  # Check adb
  if ! command -v adb &>/dev/null; then
    log_error "adb not found on PATH. Please install Android SDK/platform-tools."
    exit 1
  fi

  # Check connected devices
  DEVICES=$(adb devices | tail -n +2 | grep -v '^$' | awk '{print $1}')
  if [ -z "$DEVICES" ]; then
    log_error "No Android devices found via adb. Please connect a phone via USB."
    exit 1
  fi

  log "Found device(s): $DEVICES"
}

check_backend_health() {
  log "Checking backend health (Docker PostgreSQL + Node.js :8080)..."

  # Check if Node.js backend is responding on port 8080
  if curl -s --connect-timeout 3 http://localhost:8080/health >/dev/null 2>&1; then
    log "✓ Node.js backend is healthy on :8080"
  else
    log_error "Node.js backend not responding on :8080. Please ensure the backend is running."
    exit 1
  fi

  # Check Docker PostgreSQL health (basic check)
  if docker ps --filter "name=postgres" --filter "status=running" | grep -q postgres; then
    log "✓ Docker PostgreSQL is running"
  else
    log_error "Docker PostgreSQL not running or not healthy."
    exit 1
  fi
}

configure_adb_reverse() {
  log "Configuring adb reverse..."

  # Kill any existing reverse connections
  adb reverse --remove 2>/dev/null || true

  # Check if device is USB-connected
  DEVICE="$1"
  adb -s "$DEVICE" tcp:8080 >/dev/null 2>&1 && USB_MODE=true || USB_MODE=false

  if $USB_MODE; then
    log "USB device detected - configuring adb reverse..."
    adb -s "$DEVICE" reverse tcp:8080 tcp:8080
    if [ $? -eq 0 ]; then
      log "✓ adb reverse tcp:8080 tcp:8080 configured successfully"
    else
      log_error "Failed to configure adb reverse. This may be due to AP isolation on college Wi-Fi."
      log "Using USB connection is recommended, or see wireless testing instructions below."
    fi
  else
    # USB device - configure reverse
    adb -s "$DEVICE" reverse tcp:8080 tcp:8080
    log "✓ adb reverse tcp:8080 tcp:8080 configured for USB device"
  fi

  # Print the laptop's local Wi-Fi LAN IP for wireless testing
  log ""
  log "=========================================="
  log "WIRELESS TESTING INSTRUCTIONS"
  log "=========================================="
  log ""
  log "To test over Wi-Fi (if college Wi-Fi allows device-to-device traffic):"
  log "1. Make sure your laptop and phone are on the same Wi-Fi network"
  log "2. Run this command on your laptop to expose port 8080:"
  log "   adb reverse tcp:8080 tcp:8080"
  log ""
  log "OR use the laptop's LAN IP directly:"
  # Get the laptop's local IP address (non-loopback)
  LOCAL_IP=$(ip addr show | grep 'inet ' | grep -v '127.0.0.1' | awk '{print $2}' | cut -d'/' -f1 | head -1)
  if [ -n "$LOCAL_IP" ]; then
    log "3. On your phone, set the API base URL to: http://$LOCAL_IP:8080"
    log "   (or use the Connection Test dialog in the app's Login screen)"
  else
    log "3. Determine your laptop's LAN IP manually and set it in the app"
    log   "   (Settings → Server Settings → Connection Test)"
  fi
  log "4. Alternatively, use '127.0.0.1' with 'adb reverse tcp:8080 tcp:8080' for USB testing"
  log ""
  log "If college Wi-Fi has AP isolation (device-to-device blocking):"
  log "- Use USB cable + 'adb reverse tcp:8080 tcp:8080' (recommended)"
  log "- Or enable tethering/hotspot from your laptop"
  log "=========================================="
  log ""
}

build_and_deploy() {
  log "Building Flutter APK..."

  cd "$ANDROID_APP_DIR" || exit 1

  # Build the APK --profile for a good balance of speed and debuggability
  log "Running: flutter build apk --profile"
  flutter build apk --profile 2>&1
  BUILD_STATUS=$?

  if [ $BUILD_STATUS -ne 0 ]; then
    log_error "Flutter build failed with status $BUILD_STATUS"
    exit 1
  fi

  log "✓ Flutter build successful"

  # Find the generated APK
  APK_PATH="$ANDROID_APP_DIR/build/app/profile/release/app-profile.apk"
  if [ ! -f "$APK_PATH" ]; then
    # Try debug build path
    APK_PATH="$ANDROID_APP_DIR/build/app/debug/app-debug.apk"
    if [ ! -f "$APK_PATH" ]; then
      log_error "Could not find generated APK. Build output path unexpected."
      exit 1
    fi
    log "Using debug APK: $APK_PATH"
  else
    log "Using profile APK: $APK_PATH"
  fi

  # Install the APK
  DEVICE="$1"
  log "Installing APK on device $DEVICE..."
  adb -s "$DEVICE" install -r "$APK_PATH"
  INSTALL_STATUS=$?

  if [ $INSTALL_STATUS -ne 0 ]; then
    log_error "APK install failed with status $INSTALL_STATUS"
    exit 1
  fi

  log "✓ APK installed successfully"

  # Launch the app
  log "Launching app on device $DEVICE..."
  adb -s "$DEVICE" shell am start -n "com.example.ambulanceemergencyresponder/.MainActivity"
  log "✓ App launched successfully"

  log ""
  log "=========================================="
  log "DEPLOYMENT COMPLETE"
  log "=========================================="
  log ""
  log "The app is now running on your phone."
  log "Use the Connection Test dialog (gear icon on Login screen) to"
  log "enter your laptop's LAN IP and test backend/WebSocket connectivity."
  log ""
  log "To test over USB with localhost:8080:"
  log "  adb reverse tcp:8080 tcp:8080  (already configured above)"
  log ""
  log "Happy testing!"
}

# ─── Main execution ────────────────────────────────────────────────────────

main() {
  log "=== Flutter APK Deploy to Physical Phone ==="
  log ""

  # Step 1: Check prerequisites
  check_prerequisites

  # Step 2: Check backend health
  check_backend_health

  # Step 3: Get the primary device
  DEVICES=$(adb devices | tail -n +2 | grep -v '^$' | awk '{print $1}')
  PRIMARY_DEVICE=$(echo "$DEVICES" | head -1)

  log "Using primary device: $PRIMARY_DEVICE"
  log ""

  # Step 4: Configure adb reverse and print wireless instructions
  configure_adb_reverse "$PRIMARY_DEVICE"

  # Step 5: Build and deploy
  build_and_deploy "$PRIMARY_DEVICE"
}

main "$@"