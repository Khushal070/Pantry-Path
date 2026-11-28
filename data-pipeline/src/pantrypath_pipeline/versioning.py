"""Version the pipeline's outputs with DVC: `dvc add` each tracked path, then `dvc push`.

This is the batch DAG's last data step. It never commits: `dvc add` writes a small .dvc
pointer file next to each output, and a person reviews and commits those with git, so
every data version is tied to a code version. Without a DVC remote the data is still
versioned in the local DVC cache; the step warns (and alerts) instead of failing.

The push goes to PANTRYPATH_DVC_REMOTE when it's set (the Airflow VM sets "production"),
else to dvc.remote in config/pipeline.yaml. Pulls use the repo's default remote.
"""

import logging
import os
import subprocess
import sys
import urllib.request
from pathlib import Path
from typing import Any

from pantrypath_pipeline.alerts import send_alert
from pantrypath_pipeline.config import Config
from pantrypath_pipeline.errors import PipelineError

log = logging.getLogger(__name__)

# This interpreter's DVC, so it works even when the venv isn't on PATH (as under Airflow)
DVC = [sys.executable, "-m", "dvc"]

# GCE's metadata server (by IP: it works inside containers whatever their DNS)
GCE_METADATA = "http://169.254.169.254/computeMetadata/v1/instance/service-accounts/default/email"


def dvc(*args: str, cwd: Path, timeout: int = 3600,
        check: bool = True) -> subprocess.CompletedProcess:
    """Run one dvc command. With check, a non-zero exit raises PipelineError with DVC's output."""
    command = " ".join(["dvc", *args])
    try:
        proc = subprocess.run([*DVC, *args], cwd=cwd, capture_output=True, text=True,
                              timeout=timeout)
    except subprocess.TimeoutExpired as exc:
        raise PipelineError(f"`{command}` timed out after {timeout}s") from exc
    if check and proc.returncode != 0:
        output = (proc.stderr.strip() or proc.stdout.strip())[-2000:]
        raise PipelineError(f"`{command}` failed (exit {proc.returncode}) in {cwd}: {output}")
    return proc


def dvc_settings(cwd: Path) -> dict[str, str]:
    """`dvc config --list` as a dict: the repo's config merged with the git-ignored
    config.local (where credentials and personal remotes live)."""
    return dict(
        line.split("=", 1) for line in dvc("config", "--list", cwd=cwd).stdout.splitlines()
        if "=" in line
    )


def on_gce(timeout: float = 1.0) -> bool:
    """Whether this runs on a GCE VM (also inside its containers). Its metadata server then
    hands out the VM service account's credentials, which DVC's GCS remote uses."""
    request = urllib.request.Request(GCE_METADATA, headers={"Metadata-Flavor": "Google"})
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            # Only Google's server echoes the header (other clouds' metadata IPs don't)
            return response.status == 200 and response.headers.get("Metadata-Flavor") == "Google"
    except (OSError, ValueError):
        return False


def has_write_credentials(settings: dict[str, str], remote: str) -> bool:
    """Whether a push to a GCS remote can authenticate: a key, a gcloud login, or the
    service account of the GCE VM this runs on. Anyone can pull from our public bucket,
    but read-only clones can't push."""
    if not settings.get(f"remote.{remote}.url", "").startswith("gs://"):
        return True  # local folders and other remotes: let dvc decide
    adc = Path.home() / ".config" / "gcloud" / "application_default_credentials.json"
    return bool(settings.get(f"remote.{remote}.credentialpath")
                or os.environ.get("GOOGLE_APPLICATION_CREDENTIALS") or adc.is_file()
                or on_gce())


def find_remote(cwd: Path, preferred: str | None) -> str | None:
    """The remote to push to: `preferred` if it is configured, else the default, else None.

    PANTRYPATH_DVC_REMOTE, when set, replaces `preferred` and must be configured: a typo
    there raises instead of quietly pushing to the default remote."""
    settings = dvc_settings(cwd)
    remotes = {key[len("remote."):-len(".url")] for key in settings
               if key.startswith("remote.") and key.endswith(".url")}
    forced = os.environ.get("PANTRYPATH_DVC_REMOTE", "").strip()
    if forced:
        if forced not in remotes:
            raise PipelineError(f"PANTRYPATH_DVC_REMOTE={forced!r} is not a DVC remote "
                                f"(configured: {', '.join(sorted(remotes)) or 'none'})")
        return forced
    if preferred in remotes:
        return preferred
    default = settings.get("core.remote")
    return default if default in remotes else None


def pointer(cfg: Config, rel: str) -> Path:
    """The .dvc file `dvc add` writes for an output (works for files and folders)."""
    path = cfg.path(rel)
    return path.with_name(path.name + ".dvc")


def _read(path: Path) -> str | None:
    return path.read_text() if path.exists() else None


def run(cfg: Config, **_: Any) -> dict:
    settings = cfg["dvc"]
    tracked = list(settings["tracked"])
    targets = [rel for rel in tracked if cfg.path(rel).exists()]
    missing = [rel for rel in tracked if rel not in targets]
    for rel in missing:
        log.warning("Not versioned: %s doesn't exist yet (did its step run?)", rel)
    if not targets:
        send_alert("DVC: nothing to version",
                   f"None of {tracked} exist under {cfg.home}", level="warning", cfg=cfg)
        return {"versioned": [], "missing": missing, "changed_pointers": [],
                "remote": None, "pushed": False}

    before = {rel: _read(pointer(cfg, rel)) for rel in targets}
    dvc("add", *targets, cwd=cfg.home)
    changed = [rel + ".dvc" for rel in targets if _read(pointer(cfg, rel)) != before[rel]]
    if changed:
        log.info("New data version. Review, then commit from data-pipeline/: git add %s %s",
                 " ".join(changed), " ".join(sorted({str(Path(c).parent / ".gitignore")
                                                    for c in changed})))
    else:
        log.info("Data unchanged since the last version; no pointer files changed")

    remote, pushed = None, False
    if settings.get("push", True):
        remote = find_remote(cfg.home, settings.get("remote"))
        if remote and not has_write_credentials(dvc_settings(cfg.home), remote):
            message = (
                f"No write credentials for DVC remote {remote!r} (a read-only clone), so the "
                "data is versioned in the local DVC cache only. Owners push with: "
                f"dvc remote modify --local {remote} credentialpath <service-account-key.json>"
            )
            log.warning(message)
            send_alert("DVC push skipped: read-only", message, level="warning", cfg=cfg)
        elif remote:
            # Push by .dvc file, not by output path: DVC only resolves an output path if
            # its scan of the repo finds the .dvc file, and the scan skips git-ignored
            # folders ("does not exist as an output or a stage name in 'dvc.yaml'").
            pointers = [str(pointer(cfg, rel).relative_to(cfg.home)) for rel in targets]
            dvc("push", "-r", remote, *pointers, cwd=cfg.home)
            pushed = True
            log.info("Pushed %d outputs to DVC remote %r", len(targets), remote)
        else:
            message = (
                "No DVC remote is configured, so the data is versioned in the local DVC cache "
                "only. Add one from the repo root: "
                f"dvc remote add -d {settings.get('remote') or 'storage'} gs://<bucket>/dvcstore"
            )
            log.warning(message)
            send_alert("DVC push skipped: no remote", message, level="warning", cfg=cfg)
    return {"versioned": targets, "missing": missing, "changed_pointers": changed,
            "remote": remote, "pushed": pushed}


def run_pull_llm_cache(cfg: Config, **_: Any) -> dict:
    """Fetch the saved LLM replies (llm.cache_dir) from the DVC remote before refining.

    The catalog's LLM step ran once (Claude Opus 5.5, 2026-10-24); every later run, the
    weekly one or a teammate's, replays these replies, so it needs no LLM key and costs
    nothing. The default remote is the public bucket over HTTPS, so no login is needed.
    A failed pull only warns: refine then uses whatever replies are local, or the key.
    DVC never overwrites a local folder that has changed (e.g. new replies), so this is
    safe to run every time.
    """
    rel = cfg["llm"]["cache_dir"]
    ptr = pointer(cfg, rel)
    if not ptr.exists():
        log.warning("No %s yet, so there are no saved LLM replies to pull", ptr.name)
        return {"pulled": False, "reason": "no pointer file"}
    try:
        dvc("pull", str(ptr.relative_to(cfg.home)), cwd=cfg.home, timeout=600)
    except PipelineError as exc:
        message = (f"Could not pull the saved LLM replies; refine_dish will use the local "
                   f"replies or the LLM key. {exc}")
        log.warning(message)
        send_alert("Saved LLM replies not pulled", message, level="warning", cfg=cfg)
        return {"pulled": False, "reason": str(exc)[:300]}
    replies = sum(1 for _ in cfg.path(rel).glob("*.json"))
    log.info("Saved LLM replies ready: %d in %s", replies, rel)
    return {"pulled": True, "saved_replies": replies}
