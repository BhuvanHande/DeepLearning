#!/usr/bin/env bash
# Clears one lab machine after a student, before the next batch. Run it as the student's
# login user (not with sudo), after closing every terminal and VS Code window:
#
#   bash reset-machine.sh
#
# It removes only exam leftovers: logins, the batch/project folders, Compose containers and
# volumes, and images whose name ends in -backend or -frontend. Base images stay.
# It does NOT reset the Kubernetes cluster or sign out the browser: do those by hand (README).

done_() { echo "DONE  $1"; }
have() { command -v "$1" >/dev/null 2>&1; }

echo "== 1. Logins"
docker logout >/dev/null 2>&1
done_ "docker logout"
if have gh; then
  gh auth logout --hostname github.com >/dev/null 2>&1 </dev/null
  done_ "gh auth logout"
fi
rm -f "$HOME/.git-credentials"
git config --global --unset-all credential.helper 2>/dev/null
git config --global --unset-all user.name 2>/dev/null
git config --global --unset-all user.email 2>/dev/null
done_ "removed saved Git password and the previous student's git name/email"

echo "== 2. Previous student's files"
# Only these exact names: the batch folders, the app zips and the unzipped projects.
for dir in "$HOME/Desktop" "$HOME/Downloads" "$HOME/Documents" "$HOME"; do
  for name in batch1 batch2 batch3 \
              campus-library hostel-complaints event-registrations \
              campus-library.zip hostel-complaints.zip event-registrations.zip; do
    if [ -e "$dir/$name" ]; then
      rm -rf "${dir:?}/$name"
      done_ "deleted $dir/$name"
    fi
  done
done
# Shell history can hold the passwords students typed (for example in kubectl create secret).
rm -f "$HOME/.bash_history"
done_ "cleared shell history"

echo "== 3. Docker Compose leftovers and exam images"
if ! docker info >/dev/null 2>&1; then
  echo "FAIL  Docker is not running. Start Docker Desktop and run this script again."
  exit 1
fi
IDS=$(docker ps -aq --filter label=com.docker.compose.project)
[ -n "$IDS" ] && docker rm -f $IDS >/dev/null
done_ "removed $(echo "$IDS" | grep -c .) Compose container(s)"
VOLS=$(docker volume ls -q --filter label=com.docker.compose.project)
[ -n "$VOLS" ] && docker volume rm -f $VOLS >/dev/null
done_ "removed $(echo "$VOLS" | grep -c .) Compose volume(s)"
IMGS=$(docker images --format '{{.Repository}}:{{.Tag}}' | grep -E -- '-(backend|frontend):')
[ -n "$IMGS" ] && echo "$IMGS" | xargs docker rmi -f >/dev/null 2>&1
done_ "removed $(echo "$IMGS" | grep -c .) exam image(s) (*-backend, *-frontend)"

echo
echo "Machine cleared. Now, by hand:"
echo "  1. Docker Desktop: sign out (account icon, top right) if it still shows a name."
echo "  2. Browser: sign out of github.com and hub.docker.com; clear their saved passwords and history."
echo "  3. Docker Desktop -> Settings -> Kubernetes -> Reset Kubernetes cluster; wait until it is running."
echo "  4. bash dry-run-check.sh   (must end with: All checks passed.)"
