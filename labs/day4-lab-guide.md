# DevOps Foundations: Day 4 Lab Guide

**Covers:** CI/CD Pipelines with Jenkins · Capstone: Git → Maven → Docker → Kubernetes

**Before you start**
- You have your own lab VM (Ubuntu 24.04) with Git, Java, Maven, Docker, minikube, kubectl and a web browser. Today you install Jenkins on it.
- You cloned the course repository on Day 1. Today's labs use `sample-apps/jenkins` (the Jenkins installer), `sample-apps/java-app` (the app and its Jenkinsfile) and `sample-apps/capstone` (the capstone pipeline).
- You need your GitHub account from Day 1. From Lab 8.3 on, Jenkins builds your own copy (fork) of the course repository, so you can change it and watch Jenkins react.
- You will not write any code. You paste one ready-made pipeline, point Jenkins at files that already exist, and change one line at a time on GitHub.
- Type each command exactly as shown. Replace anything in `<angle brackets>` with your own value, and leave out the brackets.
- Jenkins runs at `http://localhost:8080`. Open it in the VM's web browser. If port 8080 was already in use, the installer picks the next free port (8081, 8082 and so on) and prints it; use that address wherever this guide says `8080`.
- Your Jenkins password is generated on your VM. Do not paste it in chat or share screenshots of it.

## Get today's files

1. Open a terminal on the lab VM.
2. Go to the folder where you cloned the course repository on Day 1, for example:
   ```bash
   cd ~/devops
   ```
3. Download today's files:
   ```bash
   git pull
   ```
   The output lists new files under `sample-apps/jenkins/`, `sample-apps/capstone/`, `sample-apps/java-app/` and `labs/`.
4. Check the new folders are there:
   ```bash
   ls sample-apps
   ```
   You see `README.md  ansible  capstone  java-app  jenkins  kubernetes  node-app  python-app`.

> Every terminal step below starts from the repository folder (the one you used in step 2), unless it says otherwise.

## Module 8: CI/CD Pipelines with Jenkins

### Lab 8.1: Install Jenkins and take the tour

**Objective:**
Install Jenkins from a script, start it, sign in, and find the parts from the architecture slide: the configuration that came from code, the plugins, the built-in node with its executors, and the place where credentials live.

**Prerequisites for this exercise:**
- The "Get today's files" steps are done.

**Steps:**
1. Run the installer:
   ```bash
   bash sample-apps/jenkins/install-jenkins.sh
   ```
   It takes about 10 minutes: it builds a Jenkins image with Maven, Docker, kubectl and Ansible inside, downloads the plugins, starts Jenkins once to check it, and stops it again. The last lines start with `DONE. Jenkins is installed, configured and stopped.` and show your Jenkins address, usually `http://localhost:8080`. If the install stops, the last line says `INSTALL FAILED` or `ERROR` with the reason; fix it and run the same command again: the script is safe to re-run.
2. Start Jenkins:
   ```bash
   cd ~/jenkins
   docker compose start
   cd -
   ```
   You see `Container jenkins  Started`. `cd -` takes you back to the repository folder.
3. Wait about a minute, then check that Jenkins answers:
   ```bash
   curl -s -o /dev/null -w "%{http_code}\n" http://localhost:$(cat ~/jenkins/port)/login
   ```
   The output is `200`. If it is `000` or `503`, Jenkins is still starting: wait 20 seconds and run it again.
4. Show your admin password:
   ```bash
   cat ~/jenkins/secrets/admin_password; echo
   ```
   You see a line of 20 letters and digits. The installer generated it on your VM; it is not stored anywhere else.
5. In the VM's web browser, open `http://localhost:8080` (or the address the installer printed; `cat ~/jenkins/port` shows the port). You see the page **Sign in to Jenkins**.
6. Enter `admin` in **Username** and the password from step 4 in **Password**, then click **Sign in**. There was no setup wizard: users, security and settings came from a file, `~/jenkins/casc/jenkins.yaml`.
7. Find the system message at the top of the dashboard: `DevOps Lab Jenkins - configured as code (~/jenkins/casc/jenkins.yaml)`. That text is in the YAML file, which proves the configuration came from code.
8. Click **Manage Jenkins**, then **Plugins**, then **Installed plugins**. Type `pipeline` in the search box. You see several Pipeline plugins in the list. Clear the search and type `git`: you see **Git plugin** and **GitHub plugin**. Every feature you use today comes from a plugin.
9. Click **Manage Jenkins**, then **Nodes**. You see one node, **Built-In Node**. This is the controller itself. In this lab it runs builds on its own two executors; in production, builds run on separate agents.
10. Click **Manage Jenkins**, then **Credentials**. You see the store **System** and the domain **(global)**, with no credentials in it. This is where tokens, passwords and kubeconfig files would live, each with an ID that pipelines refer to.
11. Watch the trainer's demo (or do it yourself if you have time): click **New Item**, type `freestyle-demo` in **Enter an item name**, select **Freestyle project** and click **OK**. Under **Build Steps**, click **Add build step**, choose **Execute shell**, type `mvn -v` and click **Save**. Click **Build Now**. A build `#1` appears under **Builds**.
12. Click `#1`, then **Console Output**. You see `+ mvn -v`, then `Apache Maven 3.10.3`, and the last line `Finished: SUCCESS`. The job is configured only in the UI forms; nothing about it is in Git. The next labs use Pipeline jobs instead.

**Expected Result:**
Jenkins runs at `http://localhost:8080`, you are signed in as `admin`, the dashboard shows the "configured as code" system message, the Built-In Node is listed, the Credentials store is empty, and a Freestyle build printed the Maven version.

**Troubleshooting:**
- The installer stops with `Docker not reachable (docker group active? try: newgrp docker)` → Run `newgrp docker`, then run step 1 again.
- `Image build failed 3 times (network?)` → The VM could not download Jenkins, plugins or tools. Check the internet connection (`curl -sI https://updates.jenkins.io`), then run step 1 again; finished parts are reused.
- `Jenkins did not start` → Usually low memory. Run `free -h` and stop containers you do not need (`docker ps`, `docker stop <name>`), then run step 1 again.
- `docker compose start` says `no configuration file provided` → You are not in `~/jenkins`. Run `cd ~/jenkins` first.
- The browser shows "Unable to connect" → Jenkins is still starting or stopped. Run step 3 until it prints `200`. If it never does, run `docker logs jenkins | tail -20` and show the trainer.
- **Invalid username or password** → Copy the password again from step 4. There is no space at the end; the username is `admin` in lower case.

### Lab 8.2: Your first Pipeline

**Objective:**
Create a Pipeline job from a pasted script, run it, and read it the way a build page shows it: stages, console output, a `post` action and a parameter.

**Prerequisites for this exercise:**
- Lab 8.1 is done, and you are signed in to Jenkins.

**Steps:**
1. On the dashboard, click **New Item**. Type `my-first-pipeline`, select **Pipeline** and click **OK**.
2. Scroll down to the **Pipeline** section. Leave **Definition** set to **Pipeline script**. Paste this into the **Script** box:
   ```groovy
   pipeline {
     agent any
     stages {
       stage('Maven') {
         steps { sh 'mvn -v' }
       }
       stage('Docker') {
         steps { sh 'docker run --rm alpine echo "Hello from a container"' }
       }
       stage('Ansible') {
         steps { sh 'ansible localhost -m ping' }
       }
     }
   }
   ```
   Leave **Use Groovy Sandbox** ticked. Click **Save**.
3. Click **Build Now**. Build `#1` appears under **Builds** and turns green after about 20 seconds.
4. Click **Stages**. You see three boxes, **Maven**, **Docker** and **Ansible**, all green, each with its duration. This is the stage view from the slides.
5. Click build `#1`, then **Console Output**. Find three lines: `Apache Maven 3.10.3` (stage Maven), `Hello from a container` (stage Docker) and `"ping": "pong"` (stage Ansible). The last line is `Finished: SUCCESS`. A warning starting with `CryptographyDeprecationWarning` near the Ansible output is harmless.
6. Add a parameter and a `post` action. Click **Configure**, scroll to the **Script** box, and replace the whole script with this one:
   ```groovy
   pipeline {
     agent any
     parameters {
       choice(name: 'APP_ENV', choices: ['dev', 'test', 'prod'], description: 'Where would this go?')
     }
     stages {
       stage('Maven') {
         steps { sh 'mvn -v' }
       }
       stage('Docker') {
         steps { sh 'docker run --rm alpine echo "Hello from a container"' }
       }
       stage('Ansible') {
         steps { sh 'ansible localhost -m ping' }
       }
     }
     post {
       always {
         echo "Pipeline finished for environment: ${params.APP_ENV}"
       }
     }
   }
   ```
   Click **Save**.
7. Click **Build Now** once more. Build `#2` runs with the default value. Jenkins reads the new `parameters` block during this build; that is why the button has not changed yet.
8. Open build `#2`, then **Console Output**. Near the end you see `Pipeline finished for environment: dev`. The `post` block ran after the stages.
9. Go back to the job page (click `my-first-pipeline` at the top). The button now reads **Build with Parameters**. Click it, choose `prod` for **APP_ENV**, and click **Build**.
10. Open build `#3`, then **Console Output**. You see `Pipeline finished for environment: prod`. Same pipeline, a different choice at run time.

**Expected Result:**
Three green builds. The stage view shows Maven, Docker and Ansible; build `#2` printed `environment: dev` and build `#3` printed `environment: prod`.

**Troubleshooting:**
- `WorkflowScript: ... expecting '}'` or another error right after you click **Build Now** → A bracket was lost while pasting. Click **Configure**, delete the script, and paste it again in one piece.
- Stage Docker fails with `permission denied ... docker.sock` → Jenkins cannot use the VM's Docker. Run `cd ~/jenkins && docker compose restart`, sign in again and rebuild. If it still fails, tell the trainer.
- No **Build with Parameters** button after build `#2` → Refresh the browser page. If it is still missing, check that the script you saved contains the `parameters` block.

### Lab 8.3: Pipeline from SCM: build and test inventory-app

**Objective:**
Let Jenkins read the pipeline from Git: create a job that runs `sample-apps/java-app/Jenkinsfile` from your own fork of the course repository, and find the test report and the archived JAR on the build page.

**Prerequisites for this exercise:**
- Lab 8.2 is done.
- You are signed in to GitHub in the VM's browser.

**Steps:**
1. In the browser, open the course repository on GitHub (the address you cloned on Day 1, without `.git` at the end).
2. Click **Fork** at the top right. On the **Create a new fork** page, leave the owner as your account and the name as it is, and click **Create fork**. After a few seconds you see the same files under `github.com/<your-user>/<repository-name>`.
3. Copy your fork's address from the browser's address bar. You need it in step 7.
4. In your fork on GitHub, open `sample-apps/java-app/Jenkinsfile` and read it. Find:

   | Part | What it does |
   |---|---|
   | `options { timestamps() ... timeout(...) }` | Time on every log line; stop the build after 15 minutes |
   | `triggers { pollSCM('H/2 * * * *') }` | Check Git about every 2 minutes and build when something changed |
   | `stage('Build and test')` | `mvn -B clean package`: compile, run the test, build the JAR |
   | `stage('Archive')` | Keep the JAR on the build page |
   | `post { always { junit ... } }` | Publish the test report, whatever happened |
   | `failure` / `fixed` | Print a message when the build fails, or is green again after a failure |

5. In Jenkins, click **New Item**. Type `inventory-ci`, select **Pipeline** and click **OK**.
6. In the **Pipeline** section, change **Definition** to **Pipeline script from SCM**. A new field **SCM** appears; choose **Git**.
7. In **Repository URL**, paste your fork's address from step 3 and add `.git` at the end, for example `https://github.com/<your-user>/<repository-name>.git`. Leave **Credentials** as `- none -`: your fork is public, so Jenkins can read it without a password.
8. Under **Branches to build**, change **Branch Specifier (blank for 'any')** from `*/master` to `*/main`.
9. In **Script Path**, replace `Jenkinsfile` with:
   ```
   sample-apps/java-app/Jenkinsfile
   ```
   Click **Save**.
10. Click **Build Now**. The first build takes about a minute, because Maven downloads its plugins.
11. Click **Stages**. You see **Declarative: Checkout SCM**, **Build and test**, **Archive** and **Declarative: Post Actions**, all green. Jenkins checked out your fork first, then ran the Jenkinsfile it found there.
12. Click build `#1`, then **Console Output**. Find `Tests run: 1, Failures: 0, Errors: 0, Skipped: 0`, `Building jar: ... inventory-app-1.0.0.jar` and `BUILD SUCCESS`. Every line starts with a time stamp.
13. Go back to build `#1` and click **Tests**. You see 1 test, 0 failures. The `junit` step in `post` published it.
14. On the build `#1` page, find **Build Artifacts**: it lists `inventory-app-1.0.0.jar`. Anyone can download the exact JAR this build produced.
15. Click **Configure** and scroll to **Triggers**. **Poll SCM** is ticked, with the schedule `H/2 * * * *`. You did not tick it: the `triggers` block in the Jenkinsfile set it during build `#1`. Leave the page without saving.

**Expected Result:**
Job `inventory-ci` builds from your fork: a green build with 1 passing test under **Tests**, `inventory-app-1.0.0.jar` under **Build Artifacts**, and Poll SCM active, set by the Jenkinsfile.

**Troubleshooting:**
- `Couldn't find any revision to build` → The branch is still `*/master`. Change it to `*/main` (step 8) and build again.
- `Unable to find sample-apps/java-app/Jenkinsfile from git` → The Script Path has a typo, or the Repository URL points at another repository. Compare both with steps 7 and 9.
- `Failed to connect to repository` or `Authentication failed` → The URL is wrong or your fork is private. Open the URL in the browser; it must show your fork's files without signing in.
- The build is slow or fails with `Could not transfer artifact` → Maven could not reach Maven Central on the first run. Build again; if it keeps failing, tell the trainer.

### Lab 8.4: Break it, then fix it

**Objective:**
Make a change on GitHub that breaks the test, watch Jenkins pick it up by itself and stop at the test, read the failure from the first error, fix it, and see the build go green again. Then try Replay.

**Prerequisites for this exercise:**
- Lab 8.3 is done: `inventory-ci` has had at least one green build.

**Steps:**
1. In your fork on GitHub, open `sample-apps/java-app/src/test/java/com/example/AppTest.java`.
2. Click the pencil icon (**Edit this file**). In the line `assertTrue(App.status().contains("running"));`, change `"running"` to `"stopped"`.
3. Click **Commit changes...**. In the dialog, leave **Commit directly to the main branch** selected, type the message `Break the test on purpose`, and click **Commit changes**.
4. Go back to Jenkins and open `inventory-ci`. Do not click anything. Within about 2 minutes, a new build appears under **Builds** by itself and turns red.
5. Open the new build. Near the top it says **Started by an SCM change**: polling found your commit. Click **Changes** to see your commit message.
6. Click **Stages**. **Build and test** is red and **Archive** was skipped. The line stopped at the failing station.
7. Click **Console Output** and find the first line that starts with `[ERROR]`:
   ```
   [ERROR] Tests run: 1, Failures: 1, Errors: 0, Skipped: 0 ... <<< FAILURE! -- in com.example.AppTest
   ```
   A few lines below it: `AppTest.reportsRunning:10 expected: <true> but was: <false>`. That names the test and the line. The `BUILD FAILURE` and the lines after it are consequences. The last lines show the `failure` message from `post`: `Build failed: open the console output and read from the first error.`
8. On the build page, check **Build Artifacts**: it is not there. A failing test means no JAR, so nothing broken can be shipped.
9. Fix it on GitHub: edit `AppTest.java` again, change `"stopped"` back to `"running"`, and commit with the message `Fix the test`.
10. Wait for the next build (about 2 minutes). It is green. In its **Console Output**, near the end, you see `Back to green: the previous build failed, this one passed.` That is the `fixed` condition in `post`.
11. Try Replay: on the page of the green build, click **Replay**. You see the Jenkinsfile in an editor. Inside `post { always { ... } }`, add a new line `echo 'Replayed without a commit'` under the `junit` line, then click **Run**.
12. Open the new build's **Console Output**. You see `Replayed without a commit`. Replay is for trying a fix quickly; it does not change Git, so the next normal build uses the Jenkinsfile in your fork again.

**Expected Result:**
A build started by an SCM change failed at **Build and test** with `Failures: 1` and no artifact; after the fix the next build was green and printed the `fixed` message; a replayed build printed your extra line.

**Troubleshooting:**
- No new build after 3 minutes → Polling starts only after one build has run with the Jenkinsfile (Lab 8.3). Check **Configure** → **Triggers** → **Poll SCM** is ticked. You can also click **Build Now**.
- The build is green although you broke the test → You changed a different line or did not commit. Open `AppTest.java` on GitHub and check that it reads `contains("stopped")`.
- No **Replay** link → You are on the job page. Open a build first (click its number), then **Replay** is in the menu.

> The capstone job you create next also watches your fork. From now on, each commit starts both `inventory-ci` and `capstone`.

## Capstone: Git → Maven → Docker → Kubernetes

### Capstone lab: Commit to cluster

**Objective:**
Run one pipeline that takes a commit from your fork, builds and tests it with Maven, packages it as a Docker image tagged with the build number, and rolls it out on Kubernetes. Then change one line on GitHub and watch the new version reach the cluster, roll it back, push a failing test, and trace the running version back to its commit.

**Prerequisites for this exercise:**
- Labs 8.3 and 8.4 are done: `inventory-ci` builds your fork, and the test is fixed.
- Jenkins is running (Lab 8.1, step 2).
- Your fork has the latest course files. You forked earlier today, and the course repository may have been updated since. Bring your fork up to date:
  1. Open your fork on GitHub (`github.com/<your-user>/<repository-name>`).
  2. Under the green **Code** button, the bar says either "This branch is up to date with ..." (nothing to do) or "This branch is ... commits behind ...".
  3. If it is behind, click **Sync fork**, then **Update branch**. The bar changes to "This branch is up to date" (or "... commits ahead", which counts your own commits from Lab 8.4; that is fine).
  4. Jenkins builds from your fork, so its next build uses the updated files. Your `inventory-ci` job also starts a build for the update; that is expected.

**Steps:**
1. Connect Jenkins to the Kubernetes cluster:
   ```bash
   ~/jenkins/k8s-connect.sh
   ```
   It starts minikube if needed (about a minute), gives the Jenkins container access to it, and prints the cluster's node from inside Jenkins: `minikube   Ready`. The last line is `Jenkins connected to minikube.`
2. In your fork on GitHub, open `sample-apps/capstone/Jenkinsfile` and read the stage names: **Checkout**, **Build and test**, **Image**, **Load**, **Deploy**, **Verify**. Then open `sample-apps/capstone/inventory-java.yaml`: a Deployment with `replicas: 2` and the image `inventory-java:IMAGE_TAG`, and a Service on node port `30080`. The pipeline replaces `IMAGE_TAG` with the Jenkins build number.
3. In Jenkins, click **New Item**. Type `capstone`, select **Pipeline** and click **OK**.
4. In the **Pipeline** section, set **Definition** to **Pipeline script from SCM**, **SCM** to **Git**, **Repository URL** to your fork's address ending in `.git` (the same as in Lab 8.3), and **Branch Specifier (blank for 'any')** to `*/main`.
5. In **Script Path**, enter:
   ```
   sample-apps/capstone/Jenkinsfile
   ```
   Click **Save**.
6. Click **Build Now**, then **Stages**. Watch the six stages turn green one after another; the whole run takes 1–2 minutes.
7. Open the build, then **Console Output**, and find what each stage did:

   | Stage | Line to find |
   |---|---|
   | Checkout | the short commit ID and message, from `git log -1 --oneline` |
   | Build and test | `Tests run: 1, Failures: 0` and `BUILD SUCCESS` |
   | Image | `naming to docker.io/library/inventory-java:<build number>` |
   | Load | `Loaded image: inventory-java:<build number>`, or `docker.io/library/inventory-java:<build number>` and `saved` if your minikube uses containerd |
   | Deploy | `deployment.apps/inventory-java created` and `service/inventory-java created` |
   | Verify | `successfully rolled out`, then `inventory-app 1.0.0 is running` |

8. Call the app from the VM terminal:
   ```bash
   curl $(minikube ip):30080
   ```
   The output is `inventory-app 1.0.0 is running`.
9. See which image is running:
   ```bash
   kubectl get deployment inventory-java -o wide
   ```
   `READY` is `2/2` and the `IMAGES` column shows `inventory-java:<build number>`, the number of the build you just ran.
10. Change the app on GitHub. In your fork, open `sample-apps/java-app/src/main/java/com/example/App.java`, click **Edit this file**, change `"inventory-app 1.0.0 is running"` to `"inventory-app 1.1.0 is running"`, and commit with the message `Release 1.1.0`.
11. Wait about 2 minutes. `capstone` starts a new build by itself (and so does `inventory-ci`). When it is green, run:
    ```bash
    curl $(minikube ip):30080
    kubectl get deployment inventory-java -o wide
    ```
    The app now answers `inventory-app 1.1.0 is running`, and the image tag is the new build number. You changed one line on GitHub; Jenkins built, tested, packaged and deployed it, and Kubernetes replaced the Pods one at a time.
12. Roll back on the cluster:
    ```bash
    kubectl rollout undo deployment/inventory-java
    kubectl rollout status deployment/inventory-java
    curl $(minikube ip):30080
    ```
    The app answers `inventory-app 1.0.0 is running` again. A rollback is one command. Git still says 1.1.0, so the next pipeline run would deploy 1.1.0 again: the lasting fix for a bad release is always a commit.
13. Push a change that breaks the test: in your fork, edit `sample-apps/java-app/src/test/java/com/example/AppTest.java`, change `"running"` to `"stopped"`, and commit with the message `Break the test again`.
14. Wait for the next `capstone` build. It is red at **Build and test**, and **Image**, **Load**, **Deploy** and **Verify** were skipped. The console ends with `Pipeline stopped. Nothing after the failed stage ran, so the running version is unchanged.`
15. Check what is running:
    ```bash
    curl $(minikube ip):30080
    ```
    Still `inventory-app 1.0.0 is running`, exactly what ran before the bad commit. The broken change never reached the cluster.
16. Fix the test on GitHub (`"stopped"` back to `"running"`, message `Fix the test again`). The next `capstone` build is green and deploys 1.1.0 again; `curl $(minikube ip):30080` shows `inventory-app 1.1.0 is running`.
17. Trace the running version back to its commit. Write down:
    - From `kubectl get deployment inventory-java -o wide`: the image tag, for example `inventory-java:6`.
    - The build with that number in `capstone`: open it and click **Changes** for the commit message, **Tests** for the test result, and **Console Output** for the commit ID printed by the Checkout stage.

**Expected Result:**
A green six-stage pipeline deployed `inventory-java:<build>` as two Pods answering on port 30080. A one-line commit on GitHub reached the cluster as `inventory-app 1.1.0 is running` without any command from you. `kubectl rollout undo` brought back 1.0.0 in one step. A commit with a failing test stopped at **Build and test**, and the running version did not change. You can name the commit, build, test result and image tag of what is running.

**Troubleshooting:**
- **Load** fails with `No such container: minikube` → minikube is not running. Run `~/jenkins/k8s-connect.sh` again, then **Build Now**.
- **Load** fails with `Cannot connect to the Docker daemon at unix:///var/run/docker.sock` → Your fork has an older capstone Jenkinsfile that only works when minikube runs Docker inside. Update your fork (see the prerequisites of this lab: **Sync fork**, then **Update branch**) and build again.
- **Deploy** fails with `Jenkins cannot reach Kubernetes`, `failed to download openapi ... Authentication required`, or `couldn't get current server API group list` → Jenkins is not connected to the cluster (kubectl is talking to Jenkins itself on `localhost:8080`). Run `~/jenkins/k8s-connect.sh` and read its output: it must end with the node list (`minikube   Ready`) and `Jenkins connected to minikube.` If it prints `k8s-connect FAILED`, fix the error it shows and run it again. Then click **Build Now**.
- `k8s-connect.sh` stops without printing `Jenkins connected to minikube.` → You have an older copy of the helper. Get the current one by running the installer again from the repository folder (`git pull`, then `bash sample-apps/jenkins/install-jenkins.sh`; it reuses your password, port and jobs and stops Jenkins at the end), then `cd ~/jenkins && docker compose start` and `~/jenkins/k8s-connect.sh`.
- **Image** fails with `pull access denied` or a timeout on `eclipse-temurin:25-jre` → The base image could not be downloaded. Run `docker pull eclipse-temurin:25-jre` on the VM, then rebuild; if that fails too, tell the trainer.
- **Verify** waits and fails with `exceeded its progress deadline` → The new Pods do not start. Run `kubectl get pods -l app=inventory-java` and `kubectl describe pod <pod-name>`, and look at the **Events** at the end. `ErrImageNeverPull` means the Load stage did not run.
- `curl` prints `Connection refused` → The Service or Pods are not ready yet. Run `kubectl get pods -l app=inventory-java` and wait until both are `Running` and `1/1`.
- The VM is very slow → Jenkins and minikube together need most of its memory. Stop other containers with `docker ps` and `docker stop <name>`.

## Wrap-up exercise: The release report (everyone, especially leads and managers)

**Objective:**
Use the capstone's evidence to write the report a business owner wants after a release, and turn the Lead's lens questions into questions for a real vendor team.

**Prerequisites for this exercise:**
- The capstone lab is done. Work in pairs; a developer and a manager or architect together is ideal.

**Steps:**
1. Fill in this line from step 17 of the capstone: "Version ______ is running as image ______, built by build # ______ from commit ______; ______ tests passed."
2. Write down how long the change took from your commit (capstone step 10) to the new version answering (step 11). Compare it with how long a release takes in a project you know.
3. Write down what stopped the bad change in step 14, and what would have happened without that stage.
4. Write a one-line status update for a business owner. Example: "inventory-app 1.1.0 (build 6, commit a1b2c3d) is live; all tests passed; a bad change was stopped by the pipeline before deployment; rollback takes one command."
5. Write three questions you would ask a vendor team about their pipeline, using the Lead's lens slide.

**Expected Result:**
A filled-in release line, a commit-to-production time, a one-line status update, and three questions for a vendor team.

**Troubleshooting:**
- No common pitfalls noted for this exercise.

## Clean up at the end of the course (optional)

```bash
kubectl delete deployment,service inventory-java
~/jenkins/k8s-disconnect.sh
minikube stop
cd ~/jenkins && docker compose stop
```

Jenkins keeps its jobs and build history; `docker compose start` in `~/jenkins` brings it back. Your fork stays on GitHub; you can delete it there (**Settings**, then **Delete this repository**) when you no longer need it.
