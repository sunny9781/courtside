# Source this (". scripts/build-lock.sh") before an Apple xcodebuild. It makes builds wait their turn:
# only ONE local Apple build runs at a time, across all scripts and threads. Also stops under 10 GB free.
LOCK_DIR="${TMPDIR:-/tmp}/courtside-apple-build.lock"
_waited=0
while ! mkdir "$LOCK_DIR" 2>/dev/null; do
  _pid=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
  if [ -n "$_pid" ] && ! kill -0 "$_pid" 2>/dev/null; then rm -rf "$LOCK_DIR"; continue; fi  # owner died: free it
  [ "$_waited" -eq 0 ] && echo "Another Apple build is running (pid ${_pid:-?}). Waiting for it to finish…"
  _waited=1; sleep 10
done
echo $$ > "$LOCK_DIR/pid"
trap 'rm -rf "$LOCK_DIR"' EXIT
_free=$(df -g . | awk 'NR==2{print $4}')
if [ "$_free" -lt 10 ]; then echo "Only ${_free} GB free (need 10). Run scripts/build-guard.sh after, then try again."; exit 1; fi
