# Lab exam: machine setup (for the sysadmin)

The lab exam runs in three batches of 10 students, one batch at a time, on Ubuntu machines with
Docker Desktop. Each student works alone on one machine.

| Folder | Who gets it |
|---|---|
| `batch1/`, `batch2/`, `batch3/` | Copy **only that batch's folder** to each machine just before the batch starts. |
| `sysadmin/` (this folder) | You only. Not for students. Keep it outside the Desktop so `reset-machine.sh` never touches it. |

Never copy the `examiner/` folder to a lab machine.

## Once, before exam day (every machine)

1. Install Docker Desktop for Linux. Also make sure `git`, `curl`, `unzip`, a web browser and a
   code editor (VS Code is fine) are installed.
2. In Docker Desktop, open **Settings → General** and turn on
   **Use containerd for pulling and storing images**. The kind cluster needs it.
3. Open **Settings → Kubernetes**, turn on Kubernetes, choose the **kind** cluster type with
   **3 nodes** (1 control plane + 2 workers), and apply. Wait until it shows as running.
4. Run the check script on **every** machine. It also downloads the base images the exam
   needs, so the first run takes a few minutes longer:
   ```
   bash dry-run-check.sh
   ```
   It must end with `All checks passed.` If any line says FAIL, see
   [When a check fails](#when-a-check-fails), and send the full output to the examiner before
   exam day.

## Before each batch (every machine)

Do these in order, about 7 minutes per machine.

1. **Clear the previous student's work.** Close every terminal and VS Code window, then run:
   ```
   bash reset-machine.sh
   ```
   It logs out Docker, Git and the `gh` CLI, deletes the batch folder and the unzipped project,
   clears shell history, and removes the student's Compose containers, volumes and images.
   Base images stay.
2. **Sign out by hand** (the script cannot do these):
   - Docker Desktop: sign out (account icon, top right) if it still shows a name.
   - Browser: sign out of github.com and hub.docker.com, and clear their saved passwords and
     history.
3. **Give the cluster a fresh start.** Docker Desktop → **Settings → Kubernetes** →
   **Reset Kubernetes cluster**. Wait until Kubernetes shows as running again.
4. **Run the check script** (about 4 minutes):
   ```
   bash dry-run-check.sh
   ```
   It must end with `All checks passed.` If any line says FAIL, send the full output to the
   examiner (see [When a check fails](#when-a-check-fails)). `WARN` lines do not stop the exam,
   but fix them if you can.
5. **Copy the batch folder** (for example `batch2/`) to the Desktop. It holds the question paper
   (`lab-question.pdf`) and the app zip. Students open the paper and unzip the app themselves.

## During the exam

Students need full internet access: GitHub, Docker Hub and the npm registry
(registry.npmjs.org).

## When a check fails

| `dry-run-check.sh` says | What to do |
|---|---|
| `kubectl cannot talk to the cluster` (for example `x509: certificate ... is not yet valid`) | Wait until Docker Desktop shows Kubernetes as running. If it still fails, Reset Kubernetes cluster. |
| `expected 3 Ready nodes` | Settings → Kubernetes: kind, 3 nodes. Reset the cluster and wait 2–3 minutes. |
| `default namespace has ... objects left` | Reset Kubernetes cluster (step 3 before each batch). |
| `... could not be pulled from Docker Hub`, `cannot reach ...`, `npm install fails inside docker build` | Internet or proxy problem: check the lab firewall allows GitHub, Docker Hub and registry.npmjs.org. |
| `something already listens on localhost:8080` | Close the program using port 8080 (often a leftover `kubectl port-forward` or `docker compose`), or restart the machine. |
| `WARN` about a login, old images or containers | Run `bash reset-machine.sh` again. |
