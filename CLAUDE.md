# Repository conventions

## Language

- **Write all new code, comments and documentation in English.** This applies to new files and also to new code added to an existing file.
- **Do not translate existing code, comments or documentation.** The history of these repositories is largely German. Rewriting it produces large, noisy diffs that bury the actual change and make `git blame` useless. Leave existing German text untouched, even while editing the code around it.
- **Write commit messages in English.** Keep the subject prefix in square brackets that the history already uses, for example: `[SerRob] Fix plot for vector-valued mode setting`.

This convention was introduced on 2026-08-15. Everything committed before that date is German by default; that is expected and must not be "fixed".

## How a job start actually works

`jobStart(settings, startsettings)` zips the folder named in `locUploadFolder`, copies the zip to `~/tmp` on the cluster, unpacks it into `<extUploadFolder>/upload<timestamp>/` on the cluster, writes `batchJob.sh` from `templateFiles/batchJob_SLURM.sh.template` and submits it with `sbatch`. The job ID is parsed out of the `sbatch` output; a second job is submitted after it to zip the log. A job ID in the dependencies that Slurm has already forgotten (it keeps a finished job for 300 s) is dropped before the submission. The settings given to the function overwrite the fields of `userSettings.m`.

**The retry loop repeats only the submission, not the upload.** When the upload is incomplete, every retry fails with `sbatch: error: Unable to open file .../batchJob.sh` -- for `waittime_max` (three hours by default, two days in `structgeomsynth`) -- and no retry can ever fix it. Abort the Matlab session and start over.

**The interface needs the password in clear text.** `matlab-ssh-via-system` builds `sshpass -p <password> ssh ...` on Linux and `plink -pw ...` on Windows; key files are not supported. Keep the password outside the repository and read it in `userSettings.m` at the moment of use. The password then appears in the process list of every call, which is avoidable on Linux by letting OpenSSH read it through `SSH_ASKPASS` instead of passing it as an argument.

**A wrapper around ssh/scp must not return early.** `setsid <cmd>` forks when its caller is already a process group leader and then returns 0 immediately. `uploadUserData` deletes the zip file as soon as `scp_put` returns, so a forking wrapper loses the transfer's source file and the upload directory stays empty (`scp: stat local ".../upload1234.zip": No such file or directory`). Use `setsid --wait`.

**Matlab's `system()` reports only stdout.** Errors of the external `ssh`/`scp` call are invisible in the Matlab log, which makes a failing upload look like an unexplained missing job ID. When debugging, log the stderr of the call somewhere; also unset a stale `SSH_AUTH_SOCK`, whose `sign_and_send_pubkey: signing failed ... communication with agent failed` lines end up in the output that the job ID is parsed from.

**The log of a running job** is `<jobid>.log` inside the upload folder on the cluster, so it can be followed with `tail` without downloading anything.
