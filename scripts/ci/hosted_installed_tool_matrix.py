#!/usr/bin/env python3
"""Build, verify, and retain evidence for the hosted installed-tool matrix."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import platform
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Sequence


SCHEMA_VERSION = 1
FULL_REVISION = re.compile(r"^[0-9a-f]{40}$")


class MatrixFailure(Exception):
    """A typed failure that must block publication readiness."""

    def __init__(self, code: str, reason: str, suggested_action: str) -> None:
        super().__init__(reason)
        self.code = code
        self.reason = reason
        self.suggested_action = suggested_action

    def diagnostic(self) -> dict[str, str]:
        return {
            "severity": "error",
            "code": self.code,
            "reason": self.reason,
            "suggestedAction": self.suggested_action,
        }


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


def load_json(path: Path) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise MatrixFailure(
            "lock_unreadable",
            f"Unable to read JSON at {path}: {error}",
            "Restore a valid checked-in matrix lock file and retry.",
        ) from error
    if not isinstance(value, dict):
        raise MatrixFailure(
            "invalid_json_root",
            f"Expected an object at {path}.",
            "Replace the JSON root with an object that follows the checked-in schema.",
        )
    return value


def write_json(path: Path, value: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(
        json.dumps(value, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    os.replace(temporary, path)


def file_digest(path: Path) -> dict[str, Any]:
    digest = hashlib.sha256()
    byte_count = 0
    try:
        with path.open("rb") as handle:
            for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                byte_count += len(chunk)
                digest.update(chunk)
    except OSError as error:
        raise MatrixFailure(
            "artifact_unreadable",
            f"Unable to hash {path}: {error}",
            "Restore the artifact and rerun acquisition.",
        ) from error
    return {"sha256": digest.hexdigest(), "byteCount": byte_count}


def canonical_json_digest(value: Any) -> str:
    encoded = json.dumps(
        value,
        separators=(",", ":"),
        sort_keys=True,
    ).encode("utf-8")
    return hashlib.sha256(encoded).hexdigest()


def profile_identity_sha256(lock: dict[str, Any]) -> str:
    resolved = json.loads(json.dumps(lock))
    github_sha = os.environ.get("GITHUB_SHA", "")
    for lane in resolved["lanes"].values():
        if lane["revision"] == "$GITHUB_SHA":
            if FULL_REVISION.fullmatch(github_sha) is None:
                raise MatrixFailure(
                    "github_sha_missing",
                    "The profile contains $GITHUB_SHA but no full triggering revision is available.",
                    "Set GITHUB_SHA to the exact host repository revision.",
                )
            lane["revision"] = github_sha
    return canonical_json_digest(resolved)


def realization_identity_sha256(manifest: dict[str, Any]) -> str:
    tools = {
        name: {
            key: (
                [
                    {
                        companion_key: companion_value
                        for companion_key, companion_value in companion.items()
                        if companion_key != "versionInvocation"
                    }
                    for companion in value
                ]
                if key == "companions"
                else value
            )
            for key, value in tool.items()
            if key != "versionInvocation"
        }
        for name, tool in manifest["tools"].items()
    }
    process = {
        key: value
        for key, value in manifest["process"].items()
        if key != "root"
    }
    projection = {
        "schemaVersion": manifest["schemaVersion"],
        "kind": manifest["kind"],
        "profileIdentitySHA256": manifest["profileIdentitySHA256"],
        "runner": manifest["runner"],
        "process": process,
        "buildDependencies": manifest["buildDependencies"],
        "tools": tools,
    }
    return canonical_json_digest(projection)


def contained_path(root: Path, relative_path: str, context: str) -> Path:
    relative = Path(relative_path)
    resolved_root = root.resolve()
    resolved = (resolved_root / relative).resolve()
    if relative.is_absolute() or (resolved != resolved_root and resolved_root not in resolved.parents):
        raise MatrixFailure(
            "path_containment_failure",
            f"{context} escapes the declared root: {relative_path}.",
            "Use a normalized relative path contained by the artifact root.",
        )
    return resolved


def require_string(mapping: dict[str, Any], key: str, context: str) -> str:
    value = mapping.get(key)
    if not isinstance(value, str) or not value:
        raise MatrixFailure(
            "invalid_lock_field",
            f"{context}.{key} must be a non-empty string.",
            "Correct the checked-in lock file.",
        )
    return value


def require_integer(mapping: dict[str, Any], key: str, context: str) -> int:
    value = mapping.get(key)
    if not isinstance(value, int) or isinstance(value, bool) or value <= 0:
        raise MatrixFailure(
            "invalid_lock_field",
            f"{context}.{key} must be a positive integer.",
            "Correct the checked-in lock file.",
        )
    return value


def require_finite_number(
    mapping: dict[str, Any],
    key: str,
    context: str,
) -> float:
    value = mapping.get(key)
    if (
        not isinstance(value, (int, float))
        or isinstance(value, bool)
        or not math.isfinite(value)
    ):
        raise MatrixFailure(
            "invalid_lock_field",
            f"{context}.{key} must be a finite number.",
            "Correct the checked-in lock file.",
        )
    return float(value)


def validate_corpus_lock(
    corpus: Any,
    key: str,
) -> None:
    if not isinstance(corpus, dict):
        raise MatrixFailure(
            "invalid_lock",
            f"{key} must be an object.",
            "Declare an immutable checked-in corpus.",
        )
    require_string(corpus, "profileID", key)
    corpus_path = require_string(corpus, "repositoryPath", key)
    contained_path(Path("/repository"), corpus_path, f"{key}.repositoryPath")
    corpus_digest = require_string(corpus, "sha256", key)
    if re.fullmatch(r"[0-9a-f]{64}", corpus_digest) is None:
        raise MatrixFailure(
            "invalid_lock_field",
            f"{key}.sha256 must be a SHA-256 digest.",
            "Hash the exact checked-in corpus manifest.",
        )
    require_integer(corpus, "byteCount", key)


def validate_lock(lock: dict[str, Any]) -> None:
    if lock.get("schemaVersion") != SCHEMA_VERSION:
        raise MatrixFailure(
            "unsupported_lock_schema",
            f"Expected lock schema {SCHEMA_VERSION}.",
            "Migrate the lock and this runner together.",
        )
    tools = lock.get("tools")
    build_dependencies = lock.get("buildDependencies")
    lanes = lock.get("lanes")
    process = lock.get("process")
    corpus = lock.get("corpus")
    dft_corpus = lock.get("dftCorpus")
    timeouts = lock.get("timeouts")
    runner_environment = lock.get("runnerEnvironment")
    if not isinstance(tools, dict) or not tools:
        raise MatrixFailure("invalid_lock", "tools must be non-empty.", "Declare pinned tools.")
    if not isinstance(build_dependencies, dict) or not build_dependencies:
        raise MatrixFailure(
            "invalid_lock",
            "buildDependencies must be non-empty.",
            "Declare every source-built tool dependency.",
        )
    if not isinstance(lanes, dict) or not lanes:
        raise MatrixFailure("invalid_lock", "lanes must be non-empty.", "Declare package lanes.")
    if not isinstance(process, dict):
        raise MatrixFailure("invalid_lock", "process must be an object.", "Declare a pinned process.")
    validate_corpus_lock(corpus, "corpus")
    validate_corpus_lock(dft_corpus, "dftCorpus")
    if not isinstance(timeouts, dict):
        raise MatrixFailure("invalid_lock", "timeouts must be an object.", "Declare bounded timeouts.")
    if not isinstance(runner_environment, dict):
        raise MatrixFailure(
            "invalid_lock",
            "runnerEnvironment must be an object.",
            "Lock the hosted architecture and developer directory.",
        )
    require_string(lock, "runner", "lock")
    require_string(runner_environment, "architecture", "runnerEnvironment")
    require_string(
        runner_environment,
        "developerDirectory",
        "runnerEnvironment",
    )
    acquisition_client = process.get("acquisitionClient")
    if not isinstance(acquisition_client, dict):
        raise MatrixFailure("invalid_lock", "process.acquisitionClient must be an object.", "Pin the PDK client.")
    require_string(acquisition_client, "name", "process.acquisitionClient")
    require_string(acquisition_client, "version", "process.acquisitionClient")
    verilog_defines = process.get("verilogDefines")
    if not isinstance(verilog_defines, list) or not verilog_defines:
        raise MatrixFailure(
            "invalid_lock_field",
            "process.verilogDefines must be a non-empty object array.",
            "Declare the process-owned Verilog model preprocessor contract.",
        )
    define_names: set[str] = set()
    for index, definition in enumerate(verilog_defines):
        context = f"process.verilogDefines[{index}]"
        if not isinstance(definition, dict):
            raise MatrixFailure(
                "invalid_lock_field",
                f"{context} must be an object.",
                "Correct the process-owned Verilog model preprocessor contract.",
            )
        name = require_string(definition, "name", context)
        value = definition.get("value")
        if (
            re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name) is None
            or not isinstance(value, str)
            or re.fullmatch(r"[A-Za-z0-9_]*", value) is None
            or name in define_names
        ):
            raise MatrixFailure(
                "invalid_lock_field",
                f"{context} is not a unique safe Verilog definition.",
                "Use unique identifier names and token-safe values.",
            )
        define_names.add(name)
    for tool_name, tool in tools.items():
        if not isinstance(tool, dict):
            raise MatrixFailure("invalid_lock", f"Tool {tool_name} must be an object.", "Correct the lock.")
        revision = require_string(tool, "revision", f"tools.{tool_name}")
        if FULL_REVISION.fullmatch(revision) is None:
            raise MatrixFailure(
                "unpinned_tool_revision",
                f"Tool {tool_name} does not use a full Git revision.",
                "Pin the tool to a full 40-character commit revision.",
            )
        require_string(tool, "repository", f"tools.{tool_name}")
        executable_path = require_string(tool, "executable", f"tools.{tool_name}")
        contained_path(Path("/hosted-toolchain"), executable_path, f"tools.{tool_name}.executable")
        arguments = tool.get("versionArguments")
        if not isinstance(arguments, list) or not all(isinstance(item, str) for item in arguments):
            raise MatrixFailure(
                "invalid_lock_field",
                f"tools.{tool_name}.versionArguments must be a string array.",
                "Correct the checked-in lock file.",
            )
        companions = tool.get("companions", [])
        if (
            not isinstance(companions, list)
            or not all(isinstance(item, dict) for item in companions)
        ):
            raise MatrixFailure(
                "invalid_lock_field",
                f"tools.{tool_name}.companions must be an object array.",
                "Declare every runtime executable emitted by the source build.",
            )
        companion_names: set[str] = set()
        companion_paths: set[str] = set()
        for companion_index, companion in enumerate(companions):
            context = f"tools.{tool_name}.companions[{companion_index}]"
            companion_name = require_string(companion, "name", context)
            companion_path = require_string(companion, "executable", context)
            contained_path(
                Path("/hosted-toolchain"),
                companion_path,
                f"{context}.executable",
            )
            companion_arguments = companion.get("versionArguments")
            if (
                not isinstance(companion_arguments, list)
                or not all(isinstance(item, str) for item in companion_arguments)
            ):
                raise MatrixFailure(
                    "invalid_lock_field",
                    f"{context}.versionArguments must be a string array.",
                    "Correct the checked-in lock file.",
                )
            if companion_name in companion_names:
                raise MatrixFailure(
                    "duplicate_tool_companion",
                    f"Tool {tool_name} declares duplicate companion {companion_name}.",
                    "Use unique companion names within one source-built tool.",
                )
            if companion_path == executable_path or companion_path in companion_paths:
                raise MatrixFailure(
                    "duplicate_tool_executable",
                    f"Tool {tool_name} reuses executable path {companion_path}.",
                    "Record each emitted executable exactly once.",
                )
            companion_names.add(companion_name)
            companion_paths.add(companion_path)
        alias = tool.get("aliasOf")
        if alias is not None and (not isinstance(alias, str) or alias not in tools or alias == tool_name):
            raise MatrixFailure(
                "invalid_tool_alias",
                f"tools.{tool_name}.aliasOf does not name another locked tool.",
                "Correct the checked-in lock file.",
            )
        if isinstance(alias, str):
            aliased_tool = tools[alias]
            if not isinstance(aliased_tool, dict) or any(
                tool.get(field) != aliased_tool.get(field)
                for field in ("repository", "revision", "executable")
            ):
                raise MatrixFailure(
                    "tool_alias_identity_mismatch",
                    f"tools.{tool_name} does not share source and executable identity with {alias}.",
                    "Keep capability aliases bound to one installed executable identity.",
                )
    for dependency_name, dependency in build_dependencies.items():
        if not isinstance(dependency, dict):
            raise MatrixFailure(
                "invalid_lock",
                f"Build dependency {dependency_name} must be an object.",
                "Correct the lock.",
            )
        revision = require_string(
            dependency,
            "revision",
            f"buildDependencies.{dependency_name}",
        )
        if FULL_REVISION.fullmatch(revision) is None:
            raise MatrixFailure(
                "unpinned_build_dependency_revision",
                f"Build dependency {dependency_name} does not use a full Git revision.",
                "Pin the dependency to a full 40-character commit revision.",
            )
        require_string(
            dependency,
            "repository",
            f"buildDependencies.{dependency_name}",
        )
        artifacts = dependency.get("artifacts")
        if (
            not isinstance(artifacts, list)
            or not artifacts
            or not all(isinstance(item, str) and item for item in artifacts)
        ):
            raise MatrixFailure(
                "invalid_lock_field",
                f"buildDependencies.{dependency_name}.artifacts must be a non-empty string array.",
                "Declare the installed artifacts that establish dependency identity.",
            )
        for artifact in artifacts:
            contained_path(
                Path("/hosted-toolchain"),
                artifact,
                f"buildDependencies.{dependency_name}.artifacts",
            )
    process_revision = require_string(process, "revision", "process")
    if FULL_REVISION.fullmatch(process_revision) is None:
        raise MatrixFailure(
            "unpinned_process_revision",
            "The process revision is not a full Git revision.",
            "Pin the PDK to a full open_pdks revision.",
        )
    assets = process.get("assets")
    if not isinstance(assets, list) or not assets:
        raise MatrixFailure("invalid_lock", "process.assets must be non-empty.", "Declare required PDK assets.")
    process_asset_roles: set[str] = set()
    for index, asset in enumerate(assets):
        if not isinstance(asset, dict):
            raise MatrixFailure(
                "invalid_lock_field",
                f"process.assets[{index}] must be an object.",
                "Correct the checked-in lock file.",
            )
        role = require_string(asset, "role", f"process.assets[{index}]")
        if role in process_asset_roles:
            raise MatrixFailure(
                "duplicate_process_asset_role",
                f"Process asset role {role} is duplicated.",
                "Declare each canonical process asset role exactly once.",
            )
        process_asset_roles.add(role)
        asset_path = require_string(asset, "path", f"process.assets[{index}]")
        contained_path(Path("/hosted-pdk"), asset_path, f"process.assets[{index}].path")
    corners = process.get("corners")
    if not isinstance(corners, list) or len(corners) < 3:
        raise MatrixFailure(
            "insufficient_process_corners",
            "process.corners must contain at least typical, slow, and fast corners.",
            "Lock real TT, SS, and FF process assets.",
        )
    corner_ids: set[str] = set()
    classifications: set[str] = set()
    for corner_index, corner in enumerate(corners):
        if not isinstance(corner, dict):
            raise MatrixFailure("invalid_lock_field", f"process.corners[{corner_index}] must be an object.", "Correct the lock.")
        corner_id = require_string(corner, "id", f"process.corners[{corner_index}]")
        classification = require_string(corner, "classification", f"process.corners[{corner_index}]")
        require_string(corner, "ngspiceSection", f"process.corners[{corner_index}]")
        supply_voltage = require_finite_number(
            corner,
            "supplyVoltage",
            f"process.corners[{corner_index}]",
        )
        if supply_voltage <= 0:
            raise MatrixFailure("invalid_lock_field", f"Corner {corner_id} needs a positive supplyVoltage.", "Correct the lock.")
        require_finite_number(
            corner,
            "temperatureCelsius",
            f"process.corners[{corner_index}]",
        )
        if corner_id in corner_ids:
            raise MatrixFailure("duplicate_process_corner", f"Duplicate corner {corner_id}.", "Use unique corner IDs.")
        corner_ids.add(corner_id)
        classifications.add(classification)
        corner_assets = corner.get("assets")
        if not isinstance(corner_assets, list):
            raise MatrixFailure("invalid_lock_field", f"Corner {corner_id} needs assets.", "Lock timing and extraction assets.")
        roles: set[str] = set()
        for asset_index, asset in enumerate(corner_assets):
            if not isinstance(asset, dict):
                raise MatrixFailure("invalid_lock_field", f"Corner {corner_id} asset {asset_index} is invalid.", "Correct the lock.")
            role = require_string(asset, "role", f"process.corners.{corner_id}.assets[{asset_index}]")
            asset_path = require_string(asset, "path", f"process.corners.{corner_id}.assets[{asset_index}]")
            contained_path(Path("/hosted-pdk"), asset_path, f"process.corners.{corner_id}.{role}")
            roles.add(role)
        if roles != {"timingLibrary", "openRCXRules", "ngspiceModelLibrary"}:
            raise MatrixFailure(
                "incomplete_corner_assets",
                f"Corner {corner_id} must lock timingLibrary, openRCXRules, and ngspiceModelLibrary.",
                "Declare all real corner assets.",
            )
    if not {"typical", "slow", "fast"}.issubset(classifications):
        raise MatrixFailure(
            "incomplete_corner_classification",
            "The lock does not cover typical, slow, and fast classifications.",
            "Lock TT, SS, and FF corners.",
        )
    for lane_name, lane in lanes.items():
        if not isinstance(lane, dict):
            raise MatrixFailure("invalid_lock", f"Lane {lane_name} must be an object.", "Correct the lock.")
        revision = require_string(lane, "revision", f"lanes.{lane_name}")
        if revision != "$GITHUB_SHA" and FULL_REVISION.fullmatch(revision) is None:
            raise MatrixFailure(
                "unpinned_package_revision",
                f"Lane {lane_name} does not use a full Git revision.",
                "Pin the package or use $GITHUB_SHA only for the host repository.",
            )
        require_string(lane, "repository", f"lanes.{lane_name}")
        require_string(lane, "scheme", f"lanes.{lane_name}")
        tests = lane.get("tests")
        oracles = lane.get("oracles")
        if not isinstance(tests, list) or not tests or not all(isinstance(item, str) and item for item in tests):
            raise MatrixFailure("invalid_lock", f"Lane {lane_name} needs tests.", "Declare test filters.")
        if not isinstance(oracles, list) or not oracles or not all(isinstance(item, str) and item for item in oracles):
            raise MatrixFailure("invalid_lock", f"Lane {lane_name} needs real oracles.", "Declare real tools.")
    required_corner_oracles = {
        "pex": "openrcx",
        "timing": "opensta",
        "electrical-signoff": "ngspice-dc",
    }
    for lane_name, oracle in required_corner_oracles.items():
        if lane_name not in lanes:
            raise MatrixFailure(
                "required_lane_missing",
                f"The lock is missing required lane {lane_name}.",
                "Restore the production lane inventory.",
            )
        if oracle not in lanes[lane_name]["oracles"]:
            raise MatrixFailure(
                "corner_oracle_missing",
                f"Lane {lane_name} must execute {oracle} at every corner.",
                "Restore the required real corner oracle.",
            )
    required_dft_oracles = {
        "openroad-dft",
        "yosys-dft-equivalence",
        "iverilog-dft-replay",
    }
    if "dft" not in lanes or set(lanes["dft"]["oracles"]) != required_dft_oracles:
        raise MatrixFailure(
            "dft_oracle_inventory_mismatch",
            "The DFT lane must execute scan insertion, functional equivalence, and pattern replay.",
            "Restore the complete real-tool DFT oracle inventory.",
        )
    if "xcircuite" not in lanes:
        raise MatrixFailure(
            "required_lane_missing",
            "The lock is missing the Xcircuite integration lane.",
            "Restore the production integration lane.",
        )
    xcircuite_tests = lanes["xcircuite"]["tests"]
    for suite in ("EndToEndDesignFlowTests", "ReleaseFlowStageExecutorTests", "ReleaseSignoffRawEvidenceValidatorTests"):
        if not any(suite in test_filter for test_filter in xcircuite_tests):
            raise MatrixFailure(
                "release_handoff_filter_missing",
                f"The Xcircuite lane is missing {suite}.",
                "Restore same-design flow and release-handoff coverage.",
            )
    for timeout_name in (
        "acquisitionSeconds",
        "oracleSeconds",
        "dependencyResolutionSeconds",
        "buildForTestingSeconds",
        "testWithoutBuildingSeconds",
    ):
        require_integer(timeouts, timeout_name, "timeouts")


def run_command(
    command: Sequence[str],
    *,
    cwd: Path,
    timeout: int,
    log_path: Path,
    environment: dict[str, str] | None = None,
) -> dict[str, Any]:
    log_path.parent.mkdir(parents=True, exist_ok=True)
    started_at = utc_now()
    merged_environment = os.environ.copy()
    if environment is not None:
        merged_environment.update(environment)
    try:
        completed = subprocess.run(
            list(command),
            cwd=cwd,
            env=merged_environment,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
            check=False,
        )
        output = completed.stdout
        exit_code: int | None = completed.returncode
        timed_out = False
    except subprocess.TimeoutExpired as error:
        output_value = error.stdout or ""
        output = output_value.decode("utf-8", errors="replace") if isinstance(output_value, bytes) else output_value
        exit_code = None
        timed_out = True
    log_path.write_text(output, encoding="utf-8")
    record = {
        "command": list(command),
        "workingDirectory": str(cwd),
        "startedAt": started_at,
        "finishedAt": utc_now(),
        "timeoutSeconds": timeout,
        "timedOut": timed_out,
        "exitCode": exit_code,
        "log": str(log_path),
    }
    if timed_out:
        raise MatrixFailure(
            "process_timed_out",
            f"Command timed out after {timeout} seconds; see {log_path}.",
            "Inspect the retained log and remove the hang before retrying.",
        )
    if exit_code != 0:
        raise MatrixFailure(
            "process_failed",
            f"Command exited with {exit_code}; see {log_path}.",
            "Inspect the retained log and correct the tool or package failure.",
        )
    return record


def validate_runner_environment(lock: dict[str, Any]) -> None:
    expected = lock["runnerEnvironment"]
    actual_architecture = platform.machine()
    if actual_architecture != expected["architecture"]:
        raise MatrixFailure(
            "runner_architecture_mismatch",
            f"Expected runner architecture {expected['architecture']}, got {actual_architecture}.",
            "Use the locked hosted runner architecture.",
        )
    actual_developer_directory = os.environ.get("DEVELOPER_DIR", "")
    if actual_developer_directory != expected["developerDirectory"]:
        raise MatrixFailure(
            "developer_directory_mismatch",
            "DEVELOPER_DIR does not match the checked-in runner contract.",
            "Select the exact locked Xcode developer directory.",
        )
    if not Path(actual_developer_directory).is_dir():
        raise MatrixFailure(
            "developer_directory_missing",
            f"The locked developer directory is unavailable at {actual_developer_directory}.",
            "Use a runner image that retains the locked Xcode installation.",
        )


def collect_runner_identity(
    lock: dict[str, Any],
    root: Path,
    log_root: Path,
) -> dict[str, Any]:
    xcode_log = log_root / "xcode-version.log"
    swift_log = log_root / "swift-version.log"
    run_command(
        ["xcodebuild", "-version"],
        cwd=root,
        timeout=120,
        log_path=xcode_log,
    )
    run_command(
        ["swift", "--version"],
        cwd=root,
        timeout=120,
        log_path=swift_log,
    )
    return {
        "lockImage": lock["runner"],
        "imageOS": os.environ.get("ImageOS"),
        "imageVersion": os.environ.get("ImageVersion"),
        "platform": platform.platform(),
        "architecture": platform.machine(),
        "developerDirectory": os.environ["DEVELOPER_DIR"],
        "xcodeVersion": xcode_log.read_text(encoding="utf-8").strip(),
        "swiftVersion": swift_log.read_text(encoding="utf-8").strip(),
    }


def clone_revision(repository: str, revision: str, destination: Path, timeout: int, log: Path) -> None:
    if destination.exists():
        shutil.rmtree(destination)
    destination.mkdir(parents=True)
    commands = [
        ["git", "init", "--quiet"],
        ["git", "remote", "add", "origin", repository],
        ["git", "fetch", "--depth", "1", "origin", revision],
        ["git", "checkout", "--quiet", "--detach", "FETCH_HEAD"],
        ["git", "submodule", "update", "--init", "--recursive", "--depth", "1"],
    ]
    for index, command in enumerate(commands):
        run_command(command, cwd=destination, timeout=timeout, log_path=log.with_name(f"{log.stem}-{index}.log"))
    resolved = subprocess.run(
        ["git", "rev-parse", "HEAD"],
        cwd=destination,
        capture_output=True,
        text=True,
        check=False,
    )
    if resolved.returncode != 0 or resolved.stdout.strip() != revision:
        raise MatrixFailure(
            "revision_mismatch",
            f"Expected {revision} from {repository}, got {resolved.stdout.strip() or 'unresolved'}.",
            "Verify the locked revision and repository identity.",
        )


def acquire_tool_sources(lock: dict[str, Any], root: Path, log_root: Path, timeout: int) -> dict[str, Path]:
    sources: dict[str, Path] = {}
    tools = lock["tools"]
    for tool_name, tool in tools.items():
        if tool.get("aliasOf") is not None:
            continue
        source = root / "sources" / tool_name
        clone_revision(tool["repository"], tool["revision"], source, timeout, log_root / f"clone-{tool_name}.log")
        sources[tool_name] = source
    for tool_name, tool in tools.items():
        alias = tool.get("aliasOf")
        if alias is not None:
            sources[tool_name] = sources[alias]
    for dependency_name, dependency in lock["buildDependencies"].items():
        source = root / "sources" / "build-dependencies" / dependency_name
        clone_revision(
            dependency["repository"],
            dependency["revision"],
            source,
            timeout,
            log_root / f"clone-build-dependency-{dependency_name}.log",
        )
        sources[dependency_name] = source
    return sources


def install_build_dependencies(log_root: Path, timeout: int) -> None:
    formulas = [
        "autoconf",
        "automake",
        "bison",
        "boost",
        "cairo",
        "cmake",
        "eigen",
        "flex",
        "gawk",
        "gnu-sed",
        "gperf",
        "help2man",
        "icu4c",
        "libomp",
        "libtool",
        "libx11",
        "pkg-config",
        "readline",
        "swig",
        "tcl-tk",
        "zstd",
        "zlib",
    ]
    run_command(
        ["brew", "install", *formulas],
        cwd=Path.cwd(),
        timeout=timeout,
        log_path=log_root / "brew-install.log",
    )


def build_tools(sources: dict[str, Path], install_root: Path, log_root: Path, timeout: int) -> None:
    install_root.mkdir(parents=True, exist_ok=True)
    openroad_dependency_script = sources["openroad"] / "etc" / "DependencyInstaller.sh"
    if not openroad_dependency_script.is_file():
        raise MatrixFailure(
            "openroad_dependency_installer_missing",
            f"Missing {openroad_dependency_script} at the pinned revision.",
            "Update the acquisition implementation and lock together.",
        )
    run_command(
        [str(openroad_dependency_script), "-base"],
        cwd=sources["openroad"],
        timeout=timeout,
        log_path=log_root / "openroad-dependencies.log",
    )
    build_environment = {
        "PATH": ":".join(
            [
                "/opt/homebrew/opt/bison/bin",
                "/opt/homebrew/opt/flex/bin",
                "/usr/local/opt/bison/bin",
                "/usr/local/opt/flex/bin",
                os.environ.get("PATH", ""),
            ]
        ),
        "PKG_CONFIG_PATH": ":".join(
            [
                "/opt/homebrew/opt/tcl-tk/lib/pkgconfig",
                "/usr/local/opt/tcl-tk/lib/pkgconfig",
                os.environ.get("PKG_CONFIG_PATH", ""),
            ]
        ),
        "CMAKE_PREFIX_PATH": ":".join(
            [
                str(install_root),
                "/opt/homebrew/opt/or-tools",
                "/usr/local/opt/or-tools",
                "/opt/homebrew/opt/tcl-tk@8",
                "/usr/local/opt/tcl-tk@8",
                "/opt/homebrew/opt/icu4c",
                "/usr/local/opt/icu4c",
                "/opt/homebrew/opt/zstd",
                "/usr/local/opt/zstd",
                os.environ.get("CMAKE_PREFIX_PATH", ""),
            ]
        ),
        "LDFLAGS": " ".join(
            [
                "-L/opt/homebrew/opt/icu4c/lib",
                "-L/usr/local/opt/icu4c/lib",
                "-L/opt/homebrew/opt/zstd/lib",
                "-L/usr/local/opt/zstd/lib",
                os.environ.get("LDFLAGS", ""),
            ]
        ).strip(),
    }
    build_cmake_tool(
        "fmt",
        sources["fmt"],
        install_root,
        [
            "-DBUILD_SHARED_LIBS=OFF",
            "-DFMT_DOC=OFF",
            "-DFMT_TEST=OFF",
        ],
        build_environment,
        log_root,
        timeout,
    )
    build_autotools_tool(
        "cudd",
        sources["cudd"],
        install_root,
        ["--enable-shared", "--enable-static"],
        build_environment,
        log_root,
        timeout,
        run_autogen=False,
        regenerate_build_system=True,
    )
    build_autotools_tool(
        "magic",
        sources["magic"],
        install_root,
        [
            "--without-x",
            "--disable-readline",
        ],
        build_environment,
        log_root,
        timeout,
    )
    build_autotools_tool(
        "netgen",
        sources["netgen"],
        install_root,
        [
            "--without-x",
            f"CFLAGS=-include {sources['netgen'] / 'base' / 'tech.h'}",
        ],
        build_environment,
        log_root,
        timeout,
    )
    build_cmake_tool(
        "opensta",
        sources["opensta"],
        install_root,
        [
            "-DBUILD_SHARED_LIBS=OFF",
            f"-DCUDD_LIB={install_root / 'lib' / 'libcudd.a'}",
            f"-DCUDD_HEADER={install_root / 'include' / 'cudd.h'}",
            "-DFLEX_INCLUDE_DIR=/opt/homebrew/opt/flex/include",
            f"-Dfmt_DIR={install_root / 'lib' / 'cmake' / 'fmt'}",
        ],
        build_environment,
        log_root,
        timeout,
    )
    build_cmake_tool(
        "openroad",
        sources["openroad"],
        install_root,
        [
            "-DENABLE_TESTS=OFF",
            "-DBUILD_GUI=OFF",
            "-DBUILD_PYTHON=OFF",
            "-DCMAKE_DISABLE_FIND_PACKAGE_Qt5=TRUE",
            "-DTCL_LIBRARY=/opt/homebrew/opt/tcl-tk@8/lib/libtcl8.6.dylib",
            "-DTCL_HEADER=/opt/homebrew/opt/tcl-tk@8/include/tcl-tk/tcl.h",
            f"-DCUDD_LIB={install_root / 'lib' / 'libcudd.a'}",
            f"-DCUDD_HEADER={install_root / 'include' / 'cudd.h'}",
            "-DFLEX_INCLUDE_DIR=/opt/homebrew/opt/flex/include",
            f"-Dfmt_DIR={install_root / 'lib' / 'cmake' / 'fmt'}",
            "-DCMAKE_CXX_FLAGS=-DBOOST_STACKTRACE_GNU_SOURCE_NOT_REQUIRED -DFMT_DEPRECATED_HEAVY_CORE",
        ],
        build_environment,
        log_root,
        timeout,
    )
    ngspice = sources["ngspice"]
    run_command(
        ["./autogen.sh"],
        cwd=ngspice,
        timeout=timeout,
        log_path=log_root / "ngspice-autogen.log",
        environment=build_environment,
    )
    build_autotools_tool(
        "ngspice",
        ngspice,
        install_root,
        ["--without-x", "--enable-xspice", "--disable-debug"],
        build_environment,
        log_root,
        timeout,
        run_autogen=False,
    )
    if "yosys" in sources:
        build_yosys(
            sources["yosys"],
            install_root,
            build_environment,
            log_root,
            timeout,
        )
    if "iverilog" in sources:
        build_iverilog(
            sources["iverilog"],
            install_root,
            build_environment,
            log_root,
            timeout,
        )
    if "verilator" in sources:
        build_verilator(
            sources["verilator"],
            install_root,
            build_environment,
            log_root,
            timeout,
        )


def build_yosys(
    source: Path,
    install_root: Path,
    environment: dict[str, str],
    log_root: Path,
    timeout: int,
) -> None:
    run_command(
        ["make", "config-clang"],
        cwd=source,
        timeout=timeout,
        log_path=log_root / "yosys-config.log",
        environment=environment,
    )
    build_arguments = [
        "make",
        "-j2",
        f"PREFIX={install_root}",
    ]
    run_command(
        build_arguments,
        cwd=source,
        timeout=timeout,
        log_path=log_root / "yosys-build.log",
        environment=environment,
    )
    run_command(
        ["make", "install", f"PREFIX={install_root}"],
        cwd=source,
        timeout=timeout,
        log_path=log_root / "yosys-install.log",
        environment=environment,
    )


def build_iverilog(
    source: Path,
    install_root: Path,
    environment: dict[str, str],
    log_root: Path,
    timeout: int,
) -> None:
    run_command(
        ["sh", "autoconf.sh"],
        cwd=source,
        timeout=timeout,
        log_path=log_root / "iverilog-autoconf.log",
        environment=environment,
    )
    build_autotools_tool(
        "iverilog",
        source,
        install_root,
        [],
        environment,
        log_root,
        timeout,
        run_autogen=False,
    )


def build_verilator(
    source: Path,
    install_root: Path,
    environment: dict[str, str],
    log_root: Path,
    timeout: int,
) -> None:
    run_command(
        ["autoconf"],
        cwd=source,
        timeout=timeout,
        log_path=log_root / "verilator-autoconf.log",
        environment=environment,
    )
    build_autotools_tool(
        "verilator",
        source,
        install_root,
        [],
        environment,
        log_root,
        timeout,
        run_autogen=False,
    )


def build_autotools_tool(
    name: str,
    source: Path,
    install_root: Path,
    options: list[str],
    environment: dict[str, str],
    log_root: Path,
    timeout: int,
    *,
    run_autogen: bool = True,
    regenerate_build_system: bool = False,
) -> None:
    if regenerate_build_system:
        run_command(
            ["autoreconf", "-fi"],
            cwd=source,
            timeout=timeout,
            log_path=log_root / f"{name}-autoreconf.log",
            environment=environment,
        )
    elif run_autogen and not (source / "configure").is_file():
        bootstrap = "./autogen.sh" if (source / "autogen.sh").is_file() else "autoreconf"
        command = [bootstrap] if bootstrap.startswith("./") else [bootstrap, "-fi"]
        run_command(
            command,
            cwd=source,
            timeout=timeout,
            log_path=log_root / f"{name}-autogen.log",
            environment=environment,
        )
    run_command(
        ["./configure", f"--prefix={install_root}", *options],
        cwd=source,
        timeout=timeout,
        log_path=log_root / f"{name}-configure.log",
        environment=environment,
    )
    run_command(
        ["make", "-j2"],
        cwd=source,
        timeout=timeout,
        log_path=log_root / f"{name}-build.log",
        environment=environment,
    )
    run_command(
        ["make", "install"],
        cwd=source,
        timeout=timeout,
        log_path=log_root / f"{name}-install.log",
        environment=environment,
    )


def build_cmake_tool(
    name: str,
    source: Path,
    install_root: Path,
    options: list[str],
    environment: dict[str, str],
    log_root: Path,
    timeout: int,
) -> None:
    build = source / "build-hosted"
    run_command(
        [
            "cmake",
            "-S",
            str(source),
            "-B",
            str(build),
            "-DCMAKE_BUILD_TYPE=Release",
            f"-DCMAKE_INSTALL_PREFIX={install_root}",
            *options,
        ],
        cwd=source,
        timeout=timeout,
        log_path=log_root / f"{name}-configure.log",
        environment=environment,
    )
    run_command(
        ["cmake", "--build", str(build), "--parallel", "2"],
        cwd=source,
        timeout=timeout,
        log_path=log_root / f"{name}-build.log",
        environment=environment,
    )
    run_command(
        ["cmake", "--install", str(build)],
        cwd=source,
        timeout=timeout,
        log_path=log_root / f"{name}-install.log",
        environment=environment,
    )


def acquire_pdk(lock: dict[str, Any], root: Path, log_root: Path, timeout: int) -> Path:
    process = lock["process"]
    client = process["acquisitionClient"]
    virtual_environment = root / "volare-venv"
    run_command(
        [sys.executable, "-m", "venv", str(virtual_environment)],
        cwd=root,
        timeout=timeout,
        log_path=log_root / "volare-venv.log",
    )
    python = virtual_environment / "bin" / "python3"
    run_command(
        [str(python), "-m", "pip", "install", f"volare=={client['version']}"],
        cwd=root,
        timeout=timeout,
        log_path=log_root / "volare-install.log",
    )
    volare = virtual_environment / "bin" / "volare"
    if not volare.is_file() or not os.access(volare, os.X_OK):
        raise MatrixFailure(
            "volare_executable_missing",
            f"Pinned Volare did not install an executable at {volare}.",
            "Inspect the retained pip installation log.",
        )
    volare_home = root / "pdk" / "volare"
    run_command(
        [
            str(volare),
            "enable",
            "--pdk",
            "sky130",
            process["revision"],
        ],
        cwd=root,
        timeout=timeout,
        log_path=log_root / "volare-enable.log",
        environment={"VOLARE_HOME": str(volare_home)},
    )
    candidates = sorted(volare_home.glob(f"sky130/versions/{process['revision']}/sky130A"))
    if len(candidates) != 1:
        raise MatrixFailure(
            "pdk_root_unresolved",
            f"Expected exactly one sky130A root for {process['revision']}, found {len(candidates)}.",
            "Inspect the Volare log and pinned PDK layout.",
        )
    return candidates[0]


def collect_toolchain_manifest(lock: dict[str, Any], root: Path, pdk_root: Path, log_root: Path) -> dict[str, Any]:
    runner = collect_runner_identity(lock, root, log_root)
    tools: dict[str, Any] = {}
    version_timeout = min(120, lock["timeouts"]["oracleSeconds"])
    for tool_name, specification in lock["tools"].items():
        executable = root / specification["executable"]
        if not executable.is_file() or not os.access(executable, os.X_OK):
            raise MatrixFailure(
                "tool_executable_missing",
                f"The installed {tool_name} executable is missing or not executable at {executable}.",
                "Inspect the retained build and install logs.",
            )
        version_log = log_root / f"{tool_name}-version.log"
        invocation = run_command(
            [str(executable), *specification["versionArguments"]],
            cwd=root,
            timeout=version_timeout,
            log_path=version_log,
        )
        identity = file_digest(executable)
        version_output = version_log.read_text(encoding="utf-8").strip()
        if not version_output:
            raise MatrixFailure(
                "tool_version_unverified",
                f"Tool {tool_name} returned no version identity.",
                "Correct the version invocation before qualifying this tool.",
            )
        tools[tool_name] = {
            "repository": specification["repository"],
            "sourceRevision": specification["revision"],
            "executable": specification["executable"],
            "executableSHA256": identity["sha256"],
            "executableByteCount": identity["byteCount"],
            "versionInvocation": invocation,
            "versionOutput": version_output,
        }
        companion_records: list[dict[str, Any]] = []
        for companion in specification.get("companions", []):
            companion_executable = root / companion["executable"]
            if (
                not companion_executable.is_file()
                or not os.access(companion_executable, os.X_OK)
            ):
                raise MatrixFailure(
                    "tool_companion_missing",
                    f"The installed {tool_name} companion {companion['name']} is missing at {companion_executable}.",
                    "Inspect the retained build and install logs.",
                )
            companion_log = (
                log_root
                / f"{tool_name}-{companion['name']}-version.log"
            )
            companion_invocation = run_command(
                [
                    str(companion_executable),
                    *companion["versionArguments"],
                ],
                cwd=root,
                timeout=version_timeout,
                log_path=companion_log,
            )
            companion_identity = file_digest(companion_executable)
            companion_version_output = companion_log.read_text(
                encoding="utf-8"
            ).strip()
            if not companion_version_output:
                raise MatrixFailure(
                    "tool_companion_version_unverified",
                    f"Tool {tool_name} companion {companion['name']} returned no version identity.",
                    "Correct the version invocation before qualifying this tool.",
                )
            companion_records.append(
                {
                    "name": companion["name"],
                    "executable": companion["executable"],
                    "executableSHA256": companion_identity["sha256"],
                    "executableByteCount": companion_identity["byteCount"],
                    "versionInvocation": companion_invocation,
                    "versionOutput": companion_version_output,
                }
            )
        tools[tool_name]["companions"] = companion_records
        if specification.get("aliasOf") is not None:
            tools[tool_name]["aliasOf"] = specification["aliasOf"]
    build_dependencies: dict[str, Any] = {}
    for dependency_name, specification in lock["buildDependencies"].items():
        artifacts: list[dict[str, Any]] = []
        for relative_path in specification["artifacts"]:
            path = contained_path(
                root,
                relative_path,
                f"buildDependencies.{dependency_name}.artifacts",
            )
            if not path.is_file():
                raise MatrixFailure(
                    "build_dependency_artifact_missing",
                    f"Build dependency {dependency_name} is missing {relative_path}.",
                    "Inspect the retained dependency build and install logs.",
                )
            artifacts.append({"path": relative_path, **file_digest(path)})
        build_dependencies[dependency_name] = {
            "repository": specification["repository"],
            "sourceRevision": specification["revision"],
            "artifacts": artifacts,
        }
    assets: list[dict[str, Any]] = []
    pdk_container = pdk_root.parent
    for specification in lock["process"]["assets"]:
        path = pdk_container / specification["path"]
        if not path.is_file():
            raise MatrixFailure(
                "pdk_asset_missing",
                f"Required PDK asset {specification['role']} is missing at {path}.",
                "Correct the pinned asset path or the PDK acquisition.",
            )
        identity = file_digest(path)
        assets.append(
            {
                "role": specification["role"],
                "path": str(path.relative_to(root)),
                "sha256": identity["sha256"],
                "byteCount": identity["byteCount"],
            }
        )
    corners: list[dict[str, Any]] = []
    for corner in lock["process"]["corners"]:
        corner_assets: list[dict[str, Any]] = []
        for specification in corner["assets"]:
            path = pdk_container / specification["path"]
            if not path.is_file():
                raise MatrixFailure(
                    "corner_asset_missing",
                    f"Required {corner['id']} asset {specification['role']} is missing at {path}.",
                    "Correct the pinned corner asset path or PDK acquisition.",
                )
            identity = file_digest(path)
            corner_assets.append(
                {
                    "role": specification["role"],
                    "path": str(path.relative_to(root)),
                    "sha256": identity["sha256"],
                    "byteCount": identity["byteCount"],
                }
            )
        corners.append(
            {
                "id": corner["id"],
                "classification": corner["classification"],
                "ngspiceSection": corner["ngspiceSection"],
                "supplyVoltage": corner["supplyVoltage"],
                "temperatureCelsius": corner["temperatureCelsius"],
                "assets": corner_assets,
            }
        )
    manifest = {
        "schemaVersion": SCHEMA_VERSION,
        "kind": "hosted-installed-toolchain",
        "status": "passed",
        "generatedAt": utc_now(),
        "profileIdentitySHA256": profile_identity_sha256(lock),
        "realizationIdentitySHA256": None,
        "runner": runner,
        "process": {
            "name": lock["process"]["name"],
            "revision": lock["process"]["revision"],
            "verilogDefines": lock["process"]["verilogDefines"],
            "root": str(pdk_root.relative_to(root)),
            "assets": assets,
            "corners": corners,
        },
        "buildDependencies": build_dependencies,
        "tools": tools,
        "diagnostics": [],
    }
    manifest["realizationIdentitySHA256"] = realization_identity_sha256(manifest)
    return manifest


def create_toolchain_archive(root: Path, archive: Path) -> None:
    archive.parent.mkdir(parents=True, exist_ok=True)
    with tarfile.open(archive, "w:gz", dereference=False) as handle:
        for name in ("installed", "pdk", "toolchain-manifest.json"):
            path = root / name
            if path.exists():
                handle.add(path, arcname=name, recursive=True)


def acquire(args: argparse.Namespace) -> int:
    lock_path = Path(args.lock).resolve()
    root = Path(args.toolchain_root).resolve()
    evidence = Path(args.evidence).resolve()
    archive = Path(args.archive).resolve()
    log_root = evidence.parent / "acquisition-logs"
    lock: dict[str, Any] | None = None
    root.mkdir(parents=True, exist_ok=True)
    try:
        lock = load_json(lock_path)
        validate_lock(lock)
        validate_runner_environment(lock)
        timeout = lock["timeouts"]["acquisitionSeconds"]
        install_build_dependencies(log_root, timeout)
        sources = acquire_tool_sources(lock, root, log_root, timeout)
        build_tools(sources, root / "installed", log_root, timeout)
        pdk_root = acquire_pdk(lock, root, log_root, timeout)
        manifest = collect_toolchain_manifest(lock, root, pdk_root, log_root)
        write_json(root / "toolchain-manifest.json", manifest)
        write_json(evidence, manifest)
        shutil.rmtree(root / "sources")
        shutil.rmtree(root / "volare-venv")
        create_toolchain_archive(root, archive)
        return 0
    except (MatrixFailure, OSError, tarfile.TarError) as error:
        failure = error if isinstance(error, MatrixFailure) else MatrixFailure(
            "acquisition_io_failure",
            str(error),
            "Inspect the retained acquisition workspace and retry after correcting the I/O failure.",
        )
        blocked = {
            "schemaVersion": SCHEMA_VERSION,
            "kind": "hosted-installed-toolchain",
            "status": "blocked",
            "generatedAt": utc_now(),
            "profileIdentitySHA256": None,
            "realizationIdentitySHA256": None,
            "runner": {"lockImage": lock.get("runner") if lock is not None else None},
            "process": lock.get("process") if lock is not None else None,
            "buildDependencies": {},
            "tools": {},
            "diagnostics": [failure.diagnostic()],
        }
        write_json(evidence, blocked)
        return 1


def extract_archive(archive: Path, destination: Path) -> None:
    destination.mkdir(parents=True, exist_ok=True)
    with tarfile.open(archive, "r:gz") as handle:
        root = destination.resolve()
        for member in handle.getmembers():
            resolved = (destination / member.name).resolve()
            if resolved != root and root not in resolved.parents:
                raise MatrixFailure(
                    "archive_path_escape",
                    f"Toolchain archive member escapes the destination: {member.name}.",
                    "Regenerate the toolchain artifact from the checked-in acquisition script.",
                )
        handle.extractall(destination, filter="data")


def verify_toolchain(lock: dict[str, Any], root: Path) -> tuple[dict[str, Any], str]:
    validate_runner_environment(lock)
    manifest_path = root / "toolchain-manifest.json"
    manifest = load_json(manifest_path)
    if manifest.get("status") != "passed":
        raise MatrixFailure(
            "toolchain_not_qualified",
            "The downloaded toolchain manifest is not passed.",
            "Repair acquisition before running package lanes.",
        )
    expected_profile_identity = profile_identity_sha256(lock)
    if manifest.get("profileIdentitySHA256") != expected_profile_identity:
        raise MatrixFailure(
            "profile_identity_mismatch",
            "The toolchain profile identity does not match the resolved lock.",
            "Discard the artifact and reacquire it from the exact host revision.",
        )
    expected_realization_identity = realization_identity_sha256(manifest)
    if manifest.get("realizationIdentitySHA256") != expected_realization_identity:
        raise MatrixFailure(
            "realization_identity_mismatch",
            "The installed toolchain realization identity is invalid.",
            "Discard the artifact and reacquire every executable and process asset.",
        )
    runner = manifest.get("runner")
    expected_runner = lock["runnerEnvironment"]
    if (
        not isinstance(runner, dict)
        or runner.get("lockImage") != lock["runner"]
        or runner.get("architecture") != expected_runner["architecture"]
        or runner.get("developerDirectory") != expected_runner["developerDirectory"]
        or not isinstance(runner.get("xcodeVersion"), str)
        or not runner["xcodeVersion"]
        or not isinstance(runner.get("swiftVersion"), str)
        or not runner["swiftVersion"]
    ):
        raise MatrixFailure(
            "runner_identity_mismatch",
            "The toolchain runner identity does not match the lock.",
            "Discard the artifact and reacquire it on the exact locked host.",
        )
    process = manifest.get("process")
    if not isinstance(process, dict):
        raise MatrixFailure("toolchain_manifest_invalid", "Missing process identity.", "Regenerate the artifact.")
    for key in ("name", "revision"):
        if process.get(key) != lock["process"].get(key):
            raise MatrixFailure(
                "process_identity_mismatch",
                f"Toolchain process {key} does not match the lock.",
                "Discard the artifact and rerun acquisition from this revision.",
            )
    if process.get("verilogDefines") != lock["process"].get("verilogDefines"):
        raise MatrixFailure(
            "process_verilog_defines_mismatch",
            "The process Verilog definitions do not match the lock.",
            "Discard the artifact and rerun acquisition from this profile.",
        )
    tools = manifest.get("tools")
    if not isinstance(tools, dict) or set(tools) != set(lock["tools"]):
        raise MatrixFailure("tool_identity_mismatch", "Tool set does not match the lock.", "Regenerate the artifact.")
    for tool_name, locked in lock["tools"].items():
        recorded = tools.get(tool_name)
        if not isinstance(recorded, dict) or recorded.get("sourceRevision") != locked["revision"]:
            raise MatrixFailure(
                "tool_revision_mismatch",
                f"Tool {tool_name} does not match its locked revision.",
                "Discard the artifact and rerun acquisition.",
            )
        executable = contained_path(root, locked["executable"], f"tools.{tool_name}.executable")
        identity = file_digest(executable)
        if identity["sha256"] != recorded.get("executableSHA256") or identity["byteCount"] != recorded.get("executableByteCount"):
            raise MatrixFailure(
                "tool_digest_mismatch",
                f"Tool {tool_name} failed executable integrity verification.",
                "Discard the artifact and rerun acquisition.",
            )
        locked_companions = {
            companion["name"]: companion
            for companion in locked.get("companions", [])
        }
        recorded_companions = recorded.get("companions", [])
        if (
            not isinstance(recorded_companions, list)
            or {
                companion.get("name")
                for companion in recorded_companions
                if isinstance(companion, dict)
            }
            != set(locked_companions)
            or len(recorded_companions) != len(locked_companions)
        ):
            raise MatrixFailure(
                "tool_companion_identity_mismatch",
                f"Tool {tool_name} companion set does not match the lock.",
                "Discard the artifact and rerun acquisition.",
            )
        for companion in recorded_companions:
            locked_companion = locked_companions[companion["name"]]
            if companion.get("executable") != locked_companion["executable"]:
                raise MatrixFailure(
                    "tool_companion_path_mismatch",
                    f"Tool {tool_name} companion {companion['name']} changed path.",
                    "Discard the artifact and rerun acquisition.",
                )
            companion_path = contained_path(
                root,
                locked_companion["executable"],
                f"tools.{tool_name}.companions.{companion['name']}",
            )
            companion_identity = file_digest(companion_path)
            if (
                companion_identity["sha256"] != companion.get("executableSHA256")
                or companion_identity["byteCount"] != companion.get("executableByteCount")
            ):
                raise MatrixFailure(
                    "tool_companion_digest_mismatch",
                    f"Tool {tool_name} companion {companion['name']} failed integrity verification.",
                    "Discard the artifact and rerun acquisition.",
                )
    build_dependencies = manifest.get("buildDependencies")
    if (
        not isinstance(build_dependencies, dict)
        or set(build_dependencies) != set(lock["buildDependencies"])
    ):
        raise MatrixFailure(
            "build_dependency_identity_mismatch",
            "Build dependency set does not match the lock.",
            "Discard the artifact and rerun acquisition.",
        )
    for dependency_name, locked in lock["buildDependencies"].items():
        recorded = build_dependencies.get(dependency_name)
        if (
            not isinstance(recorded, dict)
            or recorded.get("repository") != locked["repository"]
            or recorded.get("sourceRevision") != locked["revision"]
        ):
            raise MatrixFailure(
                "build_dependency_revision_mismatch",
                f"Build dependency {dependency_name} does not match its locked source.",
                "Discard the artifact and rerun acquisition.",
            )
        artifacts = recorded.get("artifacts")
        if (
            not isinstance(artifacts, list)
            or {item.get("path") for item in artifacts if isinstance(item, dict)}
            != set(locked["artifacts"])
        ):
            raise MatrixFailure(
                "build_dependency_artifact_set_mismatch",
                f"Build dependency {dependency_name} artifacts do not match the lock.",
                "Discard the artifact and rerun acquisition.",
            )
        for artifact in artifacts:
            path = contained_path(
                root,
                artifact["path"],
                f"buildDependencies.{dependency_name}.artifacts",
            )
            identity = file_digest(path)
            if (
                identity["sha256"] != artifact.get("sha256")
                or identity["byteCount"] != artifact.get("byteCount")
            ):
                raise MatrixFailure(
                    "build_dependency_digest_mismatch",
                    f"Build dependency {dependency_name} failed artifact integrity verification.",
                    "Discard the artifact and rerun acquisition.",
                )
    recorded_assets = process.get("assets")
    if not isinstance(recorded_assets, list):
        raise MatrixFailure("toolchain_manifest_invalid", "Missing process assets.", "Regenerate the artifact.")
    process_root_relative = require_string(process, "root", "toolchain.process")
    expected_asset_prefix = Path(process_root_relative).parent
    expected_common_paths = {
        item["role"]: contained_path(root, str(expected_asset_prefix / item["path"]), f"locked process asset {item['role']}")
        for item in lock["process"]["assets"]
    }
    if {asset.get("role") for asset in recorded_assets if isinstance(asset, dict)} != set(expected_common_paths):
        raise MatrixFailure("pdk_asset_set_mismatch", "Process asset roles do not match the lock.", "Regenerate the artifact.")
    for asset in recorded_assets:
        if not isinstance(asset, dict) or not isinstance(asset.get("path"), str):
            raise MatrixFailure("toolchain_manifest_invalid", "Invalid process asset.", "Regenerate the artifact.")
        asset_path = contained_path(root, asset["path"], f"process.assets.{asset.get('role', 'unknown')}")
        if expected_common_paths.get(asset.get("role")) != asset_path:
            raise MatrixFailure(
                "pdk_asset_path_mismatch",
                f"PDK asset {asset.get('role', 'unknown')} does not match the locked path.",
                "Discard the artifact and rerun acquisition.",
            )
        identity = file_digest(asset_path)
        if identity["sha256"] != asset.get("sha256") or identity["byteCount"] != asset.get("byteCount"):
            raise MatrixFailure(
                "pdk_asset_digest_mismatch",
                f"PDK asset {asset.get('role', 'unknown')} failed integrity verification.",
                "Discard the artifact and rerun acquisition.",
            )
    recorded_corners = process.get("corners")
    if not isinstance(recorded_corners, list):
        raise MatrixFailure("toolchain_manifest_invalid", "Missing process corners.", "Regenerate the artifact.")
    if [item.get("id") for item in recorded_corners if isinstance(item, dict)] != [item["id"] for item in lock["process"]["corners"]]:
        raise MatrixFailure("corner_identity_mismatch", "Process corners do not match the lock.", "Regenerate the artifact.")
    for corner, locked_corner in zip(recorded_corners, lock["process"]["corners"], strict=True):
        if any(
            corner.get(field) != locked_corner.get(field)
            for field in (
                "id",
                "classification",
                "ngspiceSection",
                "supplyVoltage",
                "temperatureCelsius",
            )
        ):
            raise MatrixFailure(
                "corner_metadata_mismatch",
                f"Corner metadata for {locked_corner['id']} does not match the lock.",
                "Discard the artifact and rerun acquisition.",
            )
        if {asset.get("role") for asset in corner.get("assets", []) if isinstance(asset, dict)} != {
            "timingLibrary",
            "openRCXRules",
            "ngspiceModelLibrary",
        }:
            raise MatrixFailure(
                "corner_asset_set_mismatch",
                f"Corner asset roles for {locked_corner['id']} are incomplete.",
                "Discard the artifact and rerun acquisition.",
            )
        expected_corner_paths = {
            item["role"]: contained_path(root, str(expected_asset_prefix / item["path"]), f"locked corner asset {locked_corner['id']}/{item['role']}")
            for item in locked_corner["assets"]
        }
        for asset in corner.get("assets", []):
            asset_path = contained_path(root, asset["path"], f"process.corners.{corner.get('id')}.{asset.get('role')}")
            if expected_corner_paths.get(asset.get("role")) != asset_path:
                raise MatrixFailure(
                    "corner_asset_path_mismatch",
                    f"Corner asset {corner.get('id')}/{asset.get('role')} does not match the locked path.",
                    "Discard the artifact and rerun acquisition.",
                )
            identity = file_digest(asset_path)
            if identity["sha256"] != asset.get("sha256") or identity["byteCount"] != asset.get("byteCount"):
                raise MatrixFailure(
                    "corner_asset_digest_mismatch",
                    f"Corner asset {corner.get('id')}/{asset.get('role')} failed integrity verification.",
                    "Discard the artifact and rerun acquisition.",
                )
    return manifest, expected_realization_identity


def manifest_asset(manifest: dict[str, Any], root: Path, role: str) -> Path:
    process = manifest["process"]
    for asset in process["assets"]:
        if asset.get("role") == role:
            return contained_path(root, asset["path"], f"process.assets.{role}")
    raise MatrixFailure(
        "pdk_asset_role_missing",
        f"Toolchain manifest has no {role} asset.",
        "Regenerate the artifact from the complete lock.",
    )


def manifest_corner(manifest: dict[str, Any], corner_id: str) -> dict[str, Any]:
    for corner in manifest["process"]["corners"]:
        if corner.get("id") == corner_id:
            return corner
    raise MatrixFailure(
        "process_corner_missing",
        f"Toolchain manifest has no {corner_id} corner.",
        "Regenerate the artifact from the complete corner lock.",
    )


def manifest_corner_asset(manifest: dict[str, Any], root: Path, corner_id: str, role: str) -> Path:
    corner = manifest_corner(manifest, corner_id)
    for asset in corner["assets"]:
        if asset.get("role") == role:
            return contained_path(root, asset["path"], f"process.corners.{corner_id}.{role}")
    raise MatrixFailure(
        "corner_asset_role_missing",
        f"Corner {corner_id} has no {role} asset.",
        "Regenerate the artifact from the complete corner lock.",
    )


def process_verilog_definitions(manifest: dict[str, Any]) -> list[str]:
    return [
        f"{definition['name']}={definition['value']}"
        for definition in manifest["process"]["verilogDefines"]
    ]


def tool_path(lock: dict[str, Any], root: Path, name: str) -> Path:
    return contained_path(root, lock["tools"][name]["executable"], f"tools.{name}.executable")


def tool_companion_path(
    lock: dict[str, Any],
    root: Path,
    tool_name: str,
    companion_name: str,
) -> Path:
    for companion in lock["tools"][tool_name].get("companions", []):
        if companion.get("name") == companion_name:
            return contained_path(
                root,
                companion["executable"],
                f"tools.{tool_name}.companions.{companion_name}",
            )
    raise MatrixFailure(
        "tool_companion_missing",
        f"Tool {tool_name} has no locked companion {companion_name}.",
        "Declare and acquire the runtime executable before using it.",
    )


def package_environment(lock: dict[str, Any], manifest: dict[str, Any], root: Path) -> dict[str, str]:
    pdk_root = contained_path(root, manifest["process"]["root"], "process.root")
    environment = {
        "PATH": f"{root / 'installed' / 'bin'}:{os.environ.get('PATH', '')}",
        "PDK": "sky130A",
        "PDK_ROOT": str(pdk_root.parent),
        "SKY130A": str(pdk_root),
        "MAGIC_BIN": str(tool_path(lock, root, "magic")),
        "MAGIC_RCFILE": str(manifest_asset(manifest, root, "magicStartup")),
        "NETGEN_BIN": str(tool_path(lock, root, "netgen")),
        "NETGEN_SETUP": str(manifest_asset(manifest, root, "netgenSetup")),
        "OPENROAD_BIN": str(tool_path(lock, root, "openroad")),
        "OPENRCX_BIN": str(tool_path(lock, root, "openroad")),
        "OPENSTA_BIN": str(tool_path(lock, root, "opensta")),
        "NGSPICE_BIN": str(tool_path(lock, root, "ngspice")),
    }
    optional_tools = {
        "yosys": "YOSYS_BIN",
        "iverilog": "IVERILOG_BIN",
        "verilator": "VERILATOR_BIN",
    }
    for tool_name, variable_name in optional_tools.items():
        if tool_name in lock["tools"]:
            environment[variable_name] = str(tool_path(lock, root, tool_name))
    if "iverilog" in lock["tools"]:
        environment["VVP_BIN"] = str(
            tool_companion_path(lock, root, "iverilog", "vvp")
        )
    return environment


def prepare_package(
    lane_name: str,
    lane: dict[str, Any],
    host_checkout: Path,
    work_root: Path,
    timeout: int,
    log_root: Path,
) -> tuple[Path, str]:
    revision = lane["revision"]
    if revision == "$GITHUB_SHA":
        github_sha = os.environ.get("GITHUB_SHA", "")
        if FULL_REVISION.fullmatch(github_sha) is None:
            raise MatrixFailure(
                "github_sha_missing",
                "The host lane requires a full GITHUB_SHA.",
                "Run the lane from a GitHub checkout with a non-shallow commit identity.",
            )
        resolved = subprocess.run(
            ["git", "rev-parse", "HEAD"],
            cwd=host_checkout,
            capture_output=True,
            text=True,
            check=False,
        )
        if resolved.returncode != 0 or resolved.stdout.strip() != github_sha:
            raise MatrixFailure(
                "host_checkout_mismatch",
                "The host checkout does not match GITHUB_SHA.",
                "Use actions/checkout for the triggering commit before running the lane.",
            )
        return host_checkout, github_sha
    destination = work_root / lane_name
    clone_revision(lane["repository"], revision, destination, timeout, log_root / "package-clone.log")
    return destination, revision


def materialize_corpus(
    lock_path: Path,
    lock: dict[str, Any],
    probe_root: Path,
    corpus_key: str = "corpus",
) -> None:
    probe_root.mkdir(parents=True, exist_ok=True)
    repository_root = lock_path.parents[2]
    corpus_lock = lock[corpus_key]
    manifest_path = contained_path(
        repository_root,
        corpus_lock["repositoryPath"],
        f"{corpus_key}.repositoryPath",
    )
    manifest_identity = file_digest(manifest_path)
    if (
        manifest_identity["sha256"] != corpus_lock["sha256"]
        or manifest_identity["byteCount"] != corpus_lock["byteCount"]
    ):
        raise MatrixFailure(
            "corpus_manifest_digest_mismatch",
            "The checked-in corpus manifest does not match the lock.",
            "Review and update the corpus manifest and lock in one change.",
        )
    manifest = load_json(manifest_path)
    if (
        manifest.get("schemaVersion") != 1
        or manifest.get("profileID") != corpus_lock["profileID"]
    ):
        raise MatrixFailure(
            "corpus_manifest_identity_mismatch",
            "The checked-in corpus manifest has an unexpected schema, profile, or design.",
            "Restore the locked production profile identity.",
        )
    artifacts = manifest.get("artifacts")
    if not isinstance(artifacts, list):
        raise MatrixFailure(
            "corpus_manifest_invalid",
            "The checked-in corpus manifest has no artifact inventory.",
            "Declare every immutable corpus input.",
        )
    corpus_contracts = {
        "corpus": {
            "designID": "sky130-hd-buffer-1",
            "artifacts": {
                "designContract": "design-contract.json",
                "logicalNetlist": "design.v",
                "logicTestbench": "logic-testbench.sv",
                "electricalTemplate": "electrical-template.cir",
            },
        },
        "dftCorpus": {
            "designID": "sky130-hd-scan-1",
            "artifacts": {
                "designContract": "design-contract.json",
                "sourceNetlist": "source.v",
                "scanConstraints": "constraints.sdc",
                "pdkIdentity": "pdk-identity.json",
                "scanCellLibrary": "cell-library.json",
            },
        },
    }
    contract = corpus_contracts.get(corpus_key)
    if contract is None:
        raise MatrixFailure(
            "unknown_corpus",
            f"No materialization contract exists for {corpus_key}.",
            "Add an explicit immutable corpus contract.",
        )
    if manifest.get("designID") != contract["designID"]:
        raise MatrixFailure(
            "corpus_manifest_identity_mismatch",
            f"The {corpus_key} manifest does not identify {contract['designID']}.",
            "Restore the locked production corpus identity.",
        )
    expected_paths = contract["artifacts"]
    artifacts_by_role = {
        item.get("role"): item
        for item in artifacts
        if isinstance(item, dict)
    }
    if set(artifacts_by_role) != set(expected_paths) or len(artifacts_by_role) != len(artifacts):
        raise MatrixFailure(
            "corpus_artifact_inventory_mismatch",
            "The checked-in corpus artifact roles are incomplete or duplicated.",
            "Restore the exact design contract, logical netlist, and electrical template.",
        )
    for role, expected_path in expected_paths.items():
        artifact = artifacts_by_role[role]
        if artifact.get("path") != expected_path:
            raise MatrixFailure(
                "corpus_artifact_path_mismatch",
                f"Corpus role {role} does not use {expected_path}.",
                "Use the canonical checked-in corpus path.",
            )
        source = contained_path(manifest_path.parent, expected_path, f"corpus.{role}")
        identity = file_digest(source)
        if (
            identity["sha256"] != artifact.get("sha256")
            or identity["byteCount"] != artifact.get("byteCount")
        ):
            raise MatrixFailure(
                "corpus_artifact_digest_mismatch",
                f"Corpus artifact {role} does not match its manifest.",
                "Review the corpus change and regenerate the manifest identity.",
            )
        shutil.copyfile(source, probe_root / expected_path)
    shutil.copyfile(manifest_path, probe_root / "corpus-manifest.json")


def artifact_input(role: str, path: Path) -> dict[str, Any]:
    return {"role": role, "path": str(path), **file_digest(path)}


def corpus_identity(
    design_definition: dict[str, Any],
    inputs: list[dict[str, Any]],
) -> dict[str, Any]:
    canonical_bytes = json.dumps(
        [
            {
                "role": item["role"],
                "sha256": item["sha256"],
                "byteCount": item["byteCount"],
            }
            for item in inputs
        ],
        separators=(",", ":"),
        sort_keys=True,
    ).encode("utf-8")
    return {
        "sha256": hashlib.sha256(canonical_bytes).hexdigest(),
        "designDefinition": design_definition,
        "artifacts": inputs,
    }


def probe_input_identity(probe_root: Path, manifest: dict[str, Any], root: Path) -> dict[str, Any]:
    inputs = [
        artifact_input("corpusManifest", probe_root / "corpus-manifest.json"),
        artifact_input("designContract", probe_root / "design-contract.json"),
        artifact_input("logicalNetlist", probe_root / "design.v"),
        artifact_input("logicTestbench", probe_root / "logic-testbench.sv"),
        artifact_input("electricalTemplate", probe_root / "electrical-template.cir"),
        artifact_input("physicalLayout", manifest_asset(manifest, root, "standardCellGDS")),
        artifact_input("schematicNetlist", manifest_asset(manifest, root, "standardCellSPICE")),
    ]
    return corpus_identity(
        load_json(probe_root / "design-contract.json"),
        inputs,
    )


def dft_probe_input_identity(probe_root: Path) -> dict[str, Any]:
    inputs = [
        artifact_input("corpusManifest", probe_root / "corpus-manifest.json"),
        artifact_input("designContract", probe_root / "design-contract.json"),
        artifact_input("sourceNetlist", probe_root / "source.v"),
        artifact_input("scanConstraints", probe_root / "constraints.sdc"),
        artifact_input("pdkIdentity", probe_root / "pdk-identity.json"),
        artifact_input("scanCellLibrary", probe_root / "cell-library.json"),
    ]
    return corpus_identity(
        load_json(probe_root / "design-contract.json"),
        inputs,
    )


def dft_artifact_reference(
    workspace: Path,
    path: Path,
    *,
    artifact_id: str,
    kind: str,
    artifact_format: str,
) -> dict[str, Any]:
    resolved_workspace = workspace.resolve()
    resolved_path = path.resolve()
    if resolved_workspace != resolved_path and resolved_workspace not in resolved_path.parents:
        raise MatrixFailure(
            "dft_artifact_outside_workspace",
            f"DFT artifact {path} is outside {workspace}.",
            "Materialize every DFT CLI input below the immutable workspace root.",
        )
    identity = file_digest(resolved_path)
    return {
        "id": artifact_id,
        "locator": {
            "location": {
                "storage": "workspaceRelative",
                "value": str(resolved_path.relative_to(resolved_workspace)),
            },
            "role": "input",
            "kind": kind,
            "format": artifact_format,
        },
        "digest": {
            "algorithm": "sha256",
            "hexadecimalValue": identity["sha256"],
        },
        "byteCount": identity["byteCount"],
    }


def dft_artifact_path(
    workspace: Path,
    reference: dict[str, Any],
    context: str,
) -> Path:
    locator = reference.get("locator")
    location = locator.get("location") if isinstance(locator, dict) else None
    if (
        not isinstance(location, dict)
        or location.get("storage") != "workspaceRelative"
        or not isinstance(location.get("value"), str)
    ):
        raise MatrixFailure(
            "dft_artifact_locator_invalid",
            f"{context} does not use a workspace-relative artifact locator.",
            "Retain DFTEngine artifacts below the lane workspace.",
        )
    return contained_path(workspace, location["value"], context)


def dft_tool_descriptor(
    manifest: dict[str, Any],
    tool_name: str,
    *,
    engine_id: str,
    implementation_id: str,
    companion_name: str | None = None,
) -> dict[str, str]:
    tool = manifest["tools"][tool_name]
    realization = tool
    if companion_name is not None:
        companions = [
            item
            for item in tool.get("companions", [])
            if isinstance(item, dict) and item.get("name") == companion_name
        ]
        if len(companions) != 1:
            raise MatrixFailure(
                "dft_tool_companion_missing",
                f"DFT replay requires exactly one {companion_name} realization.",
                "Restore the locked compiler companion identity.",
            )
        realization = companions[0]
    return {
        "engineID": engine_id,
        "implementationID": implementation_id,
        "implementationVersion": tool["sourceRevision"],
        "binaryDigest": realization["executableSHA256"],
    }


def run_oracle(
    name: str,
    lock: dict[str, Any],
    manifest: dict[str, Any],
    root: Path,
    probe_root: Path,
    log_root: Path,
    design_identity: str,
    corner_id: str | None = None,
) -> dict[str, Any]:
    timeout = lock["timeouts"]["oracleSeconds"]
    consumed_inputs: list[dict[str, Any]] = []
    invocation_id = name if corner_id is None else f"{name}-{corner_id}"
    if name in {"openrcx", "opensta", "ngspice-dc"} and corner_id is None:
        raise MatrixFailure(
            "oracle_corner_missing",
            f"Oracle {name} requires an explicit locked corner.",
            "Execute the oracle once for every locked process corner.",
        )
    selected_corner_id = corner_id or manifest["process"]["corners"][0]["id"]
    if name == "magic-drc":
        script = probe_root / "magic-drc.tcl"
        physical_layout = manifest_asset(manifest, root, "standardCellGDS")
        extracted_netlist = probe_root / "magic-extracted.spice"
        script.write_text(
            f"tech load {manifest_asset(manifest, root, 'magicTechnology')}\n"
            f"gds read {physical_layout}\n"
            "load sky130_fd_sc_hd__buf_1\n"
            "select top cell\n"
            "drc check\n"
            "drc catchup\n"
            "extract do local\n"
            "extract all\n"
            "ext2spice lvs\n"
            f"ext2spice -o {extracted_netlist}\n"
            "puts HOSTED_MAGIC_DRC_COMPLETE\n"
            "quit -noprompt\n",
            encoding="utf-8",
        )
        command = [
            str(tool_path(lock, root, "magic")),
            "-dnull",
            "-noconsole",
            "-rcfile",
            str(manifest_asset(manifest, root, "magicStartup")),
            str(script),
        ]
        consumed_inputs = [
            artifact_input("driver", script),
            artifact_input("physicalLayout", physical_layout),
            artifact_input("magicStartup", manifest_asset(manifest, root, "magicStartup")),
            artifact_input("magicTechnology", manifest_asset(manifest, root, "magicTechnology")),
        ]
    elif name == "netgen-lvs":
        extracted_netlist = probe_root / "magic-extracted.spice"
        if not extracted_netlist.is_file():
            raise MatrixFailure(
                "physical_netlist_missing",
                "Netgen cannot run because Magic did not produce the physical netlist.",
                "Run the Magic physical projection before LVS.",
            )
        schematic_netlist = manifest_asset(manifest, root, "standardCellSPICE")
        command = [
            str(tool_path(lock, root, "netgen")),
            "-batch",
            "lvs",
            f"{extracted_netlist} sky130_fd_sc_hd__buf_1",
            f"{schematic_netlist} sky130_fd_sc_hd__buf_1",
            str(manifest_asset(manifest, root, "netgenSetup")),
            str(probe_root / "netgen-report.json"),
        ]
        consumed_inputs = [
            artifact_input("physicalExtractedNetlist", extracted_netlist),
            artifact_input("schematicNetlist", schematic_netlist),
            artifact_input("netgenSetup", manifest_asset(manifest, root, "netgenSetup")),
        ]
    elif name in ("openroad", "openrcx"):
        script = probe_root / f"{invocation_id}.tcl"
        commands = [
            f"read_lef {manifest_asset(manifest, root, 'technologyLEF')}",
            f"read_lef {manifest_asset(manifest, root, 'libraryLEF')}",
            f"read_liberty {manifest_corner_asset(manifest, root, selected_corner_id, 'timingLibrary')}",
            f"read_verilog {probe_root / 'design.v'}",
            "link_design hosted_probe",
            "initialize_floorplan -die_area {0 0 100 100} -core_area {10 10 90 90} -site unithd",
        ]
        if name == "openrcx":
            spef = probe_root / f"openrcx-{selected_corner_id}.spef"
            commands.extend(
                [
                    f"define_process_corner -ext_model_index 0 {selected_corner_id}",
                    f"extract_parasitics -ext_model_file {manifest_corner_asset(manifest, root, selected_corner_id, 'openRCXRules')} -corner_cnt 1",
                    f"write_spef -corner {selected_corner_id} {spef}",
                ]
            )
        commands.extend([f"puts HOSTED_{name.upper()}_COMPLETE", "exit"])
        script.write_text("\n".join(commands) + "\n", encoding="utf-8")
        executable_name = "openrcx" if name == "openrcx" else "openroad"
        command = [str(tool_path(lock, root, executable_name)), "-no_init", "-exit", str(script)]
        consumed_inputs = [
            artifact_input("driver", script),
            artifact_input("logicalNetlist", probe_root / "design.v"),
            artifact_input("technologyLEF", manifest_asset(manifest, root, "technologyLEF")),
            artifact_input("libraryLEF", manifest_asset(manifest, root, "libraryLEF")),
            artifact_input("timingLibrary", manifest_corner_asset(manifest, root, selected_corner_id, "timingLibrary")),
        ]
        if name == "openrcx":
            consumed_inputs.append(
                artifact_input("openRCXRules", manifest_corner_asset(manifest, root, selected_corner_id, "openRCXRules"))
            )
    elif name == "opensta":
        script = probe_root / f"opensta-{selected_corner_id}.tcl"
        script.write_text(
            f"read_liberty {manifest_corner_asset(manifest, root, selected_corner_id, 'timingLibrary')}\n"
            f"read_verilog {probe_root / 'design.v'}\n"
            "link_design hosted_probe\n"
            "create_clock -name hosted_clock -period 10 [get_ports a]\n"
            "set_input_delay 0.2 -clock hosted_clock [get_ports a]\n"
            "set_output_delay 0.2 -clock hosted_clock [get_ports y]\n"
            "report_checks -path_delay max -fields {slew cap input_pin}\n"
            "puts HOSTED_OPENSTA_COMPLETE\n"
            "exit\n",
            encoding="utf-8",
        )
        command = [str(tool_path(lock, root, "opensta")), "-no_init", "-exit", str(script)]
        consumed_inputs = [
            artifact_input("driver", script),
            artifact_input("logicalNetlist", probe_root / "design.v"),
            artifact_input("timingLibrary", manifest_corner_asset(manifest, root, selected_corner_id, "timingLibrary")),
        ]
    elif name == "ngspice-dc":
        corner = manifest_corner(manifest, selected_corner_id)
        model_library = manifest_corner_asset(manifest, root, selected_corner_id, "ngspiceModelLibrary")
        netlist = probe_root / f"electrical-{selected_corner_id}.cir"
        template = (probe_root / "electrical-template.cir").read_text(encoding="utf-8")
        netlist.write_text(
            template.replace("{{MODEL_LIBRARY}}", str(model_library))
            .replace("{{MODEL_SECTION}}", corner["ngspiceSection"])
            .replace("{{STANDARD_CELL_SPICE}}", str(manifest_asset(manifest, root, "standardCellSPICE")))
            .replace("{{SUPPLY_VOLTAGE}}", str(corner["supplyVoltage"])),
            encoding="utf-8",
        )
        command = [
            str(tool_path(lock, root, "ngspice")),
            "-b",
            "-o",
            str(log_root / f"ngspice-native-{selected_corner_id}.log"),
            str(netlist),
        ]
        consumed_inputs = [
            artifact_input("electricalDeck", netlist),
            artifact_input("schematicNetlist", manifest_asset(manifest, root, "standardCellSPICE")),
            artifact_input("ngspiceModelLibrary", model_library),
        ]
    elif name == "yosys-synthesis-equivalence":
        script = probe_root / "yosys-synthesis-equivalence.ys"
        synthesized_netlist = probe_root / "yosys-synthesized.v"
        mapped_netlist = probe_root / "yosys-mapped.v"
        standard_cell_verilog = manifest_asset(
            manifest,
            root,
            "standardCellVerilog",
        )
        standard_cell_primitives = manifest_asset(
            manifest,
            root,
            "standardCellVerilogPrimitives",
        )
        timing_library = manifest_corner_asset(
            manifest,
            root,
            selected_corner_id,
            "timingLibrary",
        )
        synthesis_definitions = process_verilog_definitions(manifest) + [
            "NO_PRIMITIVES=1",
        ]
        yosys_definitions = " ".join(
            f"-D {definition}"
            for definition in synthesis_definitions
        )
        script.write_text(
            f"read_verilog {yosys_definitions} {standard_cell_primitives}\n"
            f"read_verilog {yosys_definitions} {standard_cell_verilog}\n"
            f"read_verilog {probe_root / 'design.v'}\n"
            "hierarchy -check -top hosted_probe\n"
            "proc\n"
            "flatten\n"
            "opt\n"
            "design -save gold\n"
            "synth -top hosted_probe\n"
            f"write_verilog -noattr {synthesized_netlist}\n"
            "design -load gold\n"
            "rename hosted_probe gold\n"
            f"read_verilog {synthesized_netlist}\n"
            "rename hosted_probe gate\n"
            "equiv_make gold gate equivalence\n"
            "hierarchy -check -top equivalence\n"
            "equiv_simple\n"
            "equiv_status -assert\n"
            "design -reset\n"
            f"read_verilog {synthesized_netlist}\n"
            "hierarchy -check -top hosted_probe\n"
            f"dfflibmap -liberty {timing_library}\n"
            f"abc -liberty {timing_library}\n"
            "clean\n"
            f"write_verilog -noattr {mapped_netlist}\n"
            "tee -o yosys-statistics.txt stat\n",
            encoding="utf-8",
        )
        command = [
            str(tool_path(lock, root, "yosys")),
            "-q",
            "-s",
            str(script),
        ]
        consumed_inputs = [
            artifact_input("driver", script),
            artifact_input("logicalNetlist", probe_root / "design.v"),
            artifact_input("standardCellVerilog", standard_cell_verilog),
            artifact_input(
                "standardCellVerilogPrimitives",
                standard_cell_primitives,
            ),
            artifact_input("timingLibrary", timing_library),
        ]
    elif name == "iverilog-simulation":
        simulation_image = probe_root / "hosted-probe.vvp"
        standard_cell_verilog = manifest_asset(
            manifest,
            root,
            "standardCellVerilog",
        )
        standard_cell_primitives = manifest_asset(
            manifest,
            root,
            "standardCellVerilogPrimitives",
        )
        compiler_arguments = [
            str(tool_path(lock, root, "iverilog")),
            "-g2012",
        ]
        for definition in process_verilog_definitions(manifest):
            compiler_arguments += ["-D", definition]
        compiler_arguments += [
            "-s",
            "hosted_probe_tb",
            "-o",
            str(simulation_image),
            str(standard_cell_primitives),
            str(standard_cell_verilog),
            str(probe_root / "design.v"),
            str(probe_root / "logic-testbench.sv"),
        ]
        compile_record = run_command(
            compiler_arguments,
            cwd=probe_root,
            timeout=timeout,
            log_path=log_root / "iverilog-compile.log",
        )
        command = [
            str(tool_companion_path(lock, root, "iverilog", "vvp")),
            str(simulation_image),
        ]
        consumed_inputs = [
            artifact_input("logicalNetlist", probe_root / "design.v"),
            artifact_input("logicTestbench", probe_root / "logic-testbench.sv"),
            artifact_input("standardCellVerilog", standard_cell_verilog),
            artifact_input(
                "standardCellVerilogPrimitives",
                standard_cell_primitives,
            ),
        ]
    elif name == "verilator-lint":
        standard_cell_verilog = manifest_asset(
            manifest,
            root,
            "standardCellVerilog",
        )
        standard_cell_primitives = manifest_asset(
            manifest,
            root,
            "standardCellVerilogPrimitives",
        )
        command = [
            str(tool_path(lock, root, "verilator")),
            "--lint-only",
            "--Wall",
            "--Wno-fatal",
        ] + [
            f"-D{definition}"
            for definition in (
                process_verilog_definitions(manifest)
                + ["NO_PRIMITIVES=1"]
            )
        ] + [
            "--top-module",
            "hosted_probe",
            str(standard_cell_primitives),
            str(standard_cell_verilog),
            str(probe_root / "design.v"),
        ]
        consumed_inputs = [
            artifact_input("logicalNetlist", probe_root / "design.v"),
            artifact_input("standardCellVerilog", standard_cell_verilog),
            artifact_input(
                "standardCellVerilogPrimitives",
                standard_cell_primitives,
            ),
        ]
    else:
        raise MatrixFailure(
            "unknown_oracle",
            f"Unknown real-tool oracle {name}.",
            "Add an explicit oracle implementation before declaring it in the lock.",
        )
    record = run_command(command, cwd=probe_root, timeout=timeout, log_path=log_root / f"{invocation_id}.log")
    record["designIdentitySHA256"] = design_identity
    record["oracle"] = name
    record["cornerID"] = (
        selected_corner_id
        if name == "yosys-synthesis-equivalence"
        else corner_id
    )
    record["consumedInputs"] = consumed_inputs
    if name == "iverilog-simulation":
        record["compileInvocation"] = compile_record
    oracle_output = (log_root / f"{invocation_id}.log").read_text(encoding="utf-8", errors="replace")
    required_markers = {
        "magic-drc": "HOSTED_MAGIC_DRC_COMPLETE",
        "netgen-lvs": "Circuits match uniquely.",
        "openroad": "HOSTED_OPENROAD_COMPLETE",
        "openrcx": "HOSTED_OPENRCX_COMPLETE",
        "opensta": "HOSTED_OPENSTA_COMPLETE",
        "iverilog-simulation": "HOSTED_IVERILOG_SIMULATION_COMPLETE",
    }
    required_marker = required_markers.get(name)
    if required_marker is not None and required_marker not in oracle_output:
        raise MatrixFailure(
            "oracle_completion_unverified",
            f"Oracle {name} exited without its semantic completion marker.",
            "Inspect the retained oracle log and require a completed real-tool result.",
        )
    if name == "magic-drc":
        extracted_netlist = probe_root / "magic-extracted.spice"
        if not extracted_netlist.is_file() or extracted_netlist.stat().st_size == 0:
            raise MatrixFailure(
                "physical_netlist_output_missing",
                "Magic completed without producing the physical netlist projection.",
                "Inspect the retained Magic driver, layout input, and extraction log.",
            )
        record["outputArtifacts"] = [artifact_input("physicalExtractedNetlist", extracted_netlist)]
    if name == "openrcx":
        spef = probe_root / f"openrcx-{selected_corner_id}.spef"
        if not spef.is_file() or spef.stat().st_size == 0:
            raise MatrixFailure(
                "openrcx_output_missing",
                "OpenRCX completed without producing a non-empty SPEF artifact.",
                "Inspect the retained OpenRCX script and process assets.",
            )
        record["outputArtifact"] = artifact_input("parasiticNetlist", spef)
    if name == "yosys-synthesis-equivalence":
        synthesized_netlist = probe_root / "yosys-synthesized.v"
        mapped_netlist = probe_root / "yosys-mapped.v"
        if (
            not synthesized_netlist.is_file()
            or synthesized_netlist.stat().st_size == 0
            or not mapped_netlist.is_file()
            or mapped_netlist.stat().st_size == 0
        ):
            raise MatrixFailure(
                "yosys_output_missing",
                "Yosys completed without both synthesized and mapped netlists.",
                "Inspect the retained Yosys script and synthesis log.",
            )
        record["outputArtifacts"] = [
            artifact_input("synthesizedNetlist", synthesized_netlist),
            artifact_input("mappedNetlist", mapped_netlist),
        ]
    if name == "iverilog-simulation":
        simulation_image = probe_root / "hosted-probe.vvp"
        if not simulation_image.is_file() or simulation_image.stat().st_size == 0:
            raise MatrixFailure(
                "iverilog_image_missing",
                "Icarus completed compilation without a simulation image.",
                "Inspect the retained compiler log and input models.",
            )
        record["outputArtifact"] = artifact_input(
            "simulationImage",
            simulation_image,
        )
    if name == "ngspice-dc":
        native_log = log_root / f"ngspice-native-{selected_corner_id}.log"
        output = native_log.read_text(encoding="utf-8", errors="replace") if native_log.is_file() else ""
        match = re.search(r"v\(output\)\s*=\s*([0-9.eE+-]+)", output, re.IGNORECASE)
        supply_voltage = float(manifest_corner(manifest, selected_corner_id)["supplyVoltage"])
        if match is None or not 0 <= float(match.group(1)) < supply_voltage:
            raise MatrixFailure(
                "electrical_oracle_mismatch",
                f"ngspice did not produce a finite in-range operating point for {selected_corner_id}.",
                "Inspect the retained ngspice logs, corner model, and electrical oracle input.",
            )
        record["measuredOutputVoltage"] = float(match.group(1))
    return record


def ensure_remote_dependencies(package_root: Path, timeout: int, log_root: Path) -> dict[str, Any]:
    dump_log = log_root / "dump-package.log"
    record = run_command(
        ["swift", "package", "dump-package"],
        cwd=package_root,
        timeout=timeout,
        log_path=dump_log,
    )
    try:
        dump = json.loads(dump_log.read_text(encoding="utf-8"))
    except json.JSONDecodeError as error:
        raise MatrixFailure(
            "package_dump_invalid",
            f"swift package dump-package returned invalid JSON: {error}",
            "Correct the package manifest before running hosted qualification.",
        ) from error
    serialized = json.dumps(dump, sort_keys=True)
    if '"fileSystem"' in serialized:
        raise MatrixFailure(
            "local_package_dependency",
            "The hosted package resolved a local filesystem dependency.",
            "Use pinned remote package dependencies in the standalone repository.",
        )
    return record


def run_xcodebuild_lane(
    lane: dict[str, Any],
    package_root: Path,
    evidence_root: Path,
    environment: dict[str, str],
    timeouts: dict[str, int],
) -> list[dict[str, Any]]:
    derived_data = evidence_root / "derived-data"
    result_bundle = evidence_root / "test-results.xcresult"
    common = [
        "-scheme",
        lane["scheme"],
        "-destination",
        "platform=macOS",
        "-derivedDataPath",
        str(derived_data),
        "-parallel-testing-enabled",
        "NO",
        "-test-timeouts-enabled",
        "YES",
        "-maximum-test-execution-time-allowance",
        "120",
        "CODE_SIGNING_ALLOWED=NO",
    ]
    invocations = [
        run_command(
            ["xcodebuild", "-resolvePackageDependencies", *common[:4]],
            cwd=package_root,
            timeout=timeouts["dependencyResolutionSeconds"],
            log_path=evidence_root / "resolve-package-dependencies.log",
            environment=environment,
        ),
        run_command(
            ["xcodebuild", "build-for-testing", *common],
            cwd=package_root,
            timeout=timeouts["buildForTestingSeconds"],
            log_path=evidence_root / "build-for-testing.log",
            environment=environment,
        ),
    ]
    test_command = ["xcodebuild", "test-without-building", *common, "-resultBundlePath", str(result_bundle)]
    for test_filter in lane["tests"]:
        test_command.append(f"-only-testing:{test_filter}")
    invocations.append(
        run_command(
            test_command,
            cwd=package_root,
            timeout=timeouts["testWithoutBuildingSeconds"],
            log_path=evidence_root / "test-without-building.log",
            environment=environment,
        )
    )
    return invocations


def run_openroad_dft_oracle(
    lock: dict[str, Any],
    manifest: dict[str, Any],
    toolchain_root: Path,
    probe_root: Path,
    log_root: Path,
    design_identity: str,
) -> dict[str, Any]:
    design = load_json(probe_root / "design-contract.json")
    transformed_netlist = probe_root / "openroad-scan.v"
    transformed_def = probe_root / "openroad-scan.def"
    script = probe_root / "openroad-dft.tcl"
    timing_library = manifest_corner_asset(
        manifest,
        toolchain_root,
        manifest["process"]["corners"][0]["id"],
        "timingLibrary",
    )
    script.write_text(
        "\n".join([
            f"read_lef {manifest_asset(manifest, toolchain_root, 'technologyLEF')}",
            f"read_lef {manifest_asset(manifest, toolchain_root, 'libraryLEF')}",
            f"read_liberty {timing_library}",
            f"read_verilog {probe_root / 'source.v'}",
            f"link_design {design['logicalTop']}",
            "initialize_floorplan -die_area {0 0 100 100} -core_area {10 10 90 90} -site unithd",
            f"create_clock -name scan_clock -period 10 [get_ports {design['clockPort']}]",
            "set_dft_config -max_length 10 -max_chains 1",
            "scan_replace",
            "report_dft_plan -verbose",
            "execute_dft_plan",
            f"write_verilog {transformed_netlist}",
            f"write_def {transformed_def}",
            "puts HOSTED_OPENROAD_DFT_COMPLETE",
            "exit",
        ]) + "\n",
        encoding="utf-8",
    )
    log_path = log_root / "openroad-dft.log"
    record = run_command(
        [
            str(tool_path(lock, toolchain_root, "openroad")),
            "-no_init",
            "-exit",
            str(script),
        ],
        cwd=probe_root,
        timeout=lock["timeouts"]["oracleSeconds"],
        log_path=log_path,
    )
    output = log_path.read_text(encoding="utf-8", errors="replace")
    if "HOSTED_OPENROAD_DFT_COMPLETE" not in output:
        raise MatrixFailure(
            "openroad_dft_completion_unverified",
            "OpenROAD exited without the DFT completion marker.",
            "Inspect the retained scan insertion log and driver.",
        )
    if (
        not transformed_netlist.is_file()
        or transformed_netlist.stat().st_size == 0
        or not transformed_def.is_file()
        or transformed_def.stat().st_size == 0
        or "SCANCHAINS" not in transformed_def.read_text(
            encoding="utf-8",
            errors="replace",
        )
    ):
        raise MatrixFailure(
            "openroad_dft_outputs_incomplete",
            "OpenROAD did not retain both a scan netlist and DEF SCANCHAINS.",
            "Correct the DFT configuration before canonical import.",
        )
    record.update({
        "oracle": "openroad-dft",
        "cornerID": None,
        "designIdentitySHA256": design_identity,
        "consumedInputs": [
            artifact_input("driver", script),
            artifact_input("sourceNetlist", probe_root / "source.v"),
            artifact_input(
                "technologyLEF",
                manifest_asset(manifest, toolchain_root, "technologyLEF"),
            ),
            artifact_input(
                "libraryLEF",
                manifest_asset(manifest, toolchain_root, "libraryLEF"),
            ),
            artifact_input("timingLibrary", timing_library),
        ],
        "outputArtifacts": [
            artifact_input("transformedNetlist", transformed_netlist),
            artifact_input("scanDEF", transformed_def),
            artifact_input("executionEvidence", log_path),
        ],
    })
    return record


def run_yosys_dft_equivalence_oracle(
    lock: dict[str, Any],
    manifest: dict[str, Any],
    toolchain_root: Path,
    probe_root: Path,
    log_root: Path,
    design_identity: str,
) -> dict[str, Any]:
    design = load_json(probe_root / "design-contract.json")
    transformed_netlist = probe_root / "openroad-scan.v"
    wrapper = probe_root / "dft-functional-wrapper.v"
    wrapper.write_text(
        "\n".join([
            "module gate(",
            f"  input {design['clockPort']},",
            f"  input {design['dataInputPort']},",
            f"  input {design['setPort']},",
            f"  input {design['testModePort']},",
            f"  output {design['dataOutputPort']}",
            ");",
            f"  {design['logicalTop']}_scan scan_design(",
            f"    .{design['clockPort']}({design['clockPort']}),",
            f"    .{design['dataInputPort']}({design['dataInputPort']}),",
            f"    .{design['setPort']}({design['setPort']}),",
            f"    .{design['testModePort']}({design['testModePort']}),",
            f"    .{design['scanEnablePort']}(1'b0),",
            f"    .{design['scanInputPort']}(1'b0),",
            f"    .{design['dataOutputPort']}({design['dataOutputPort']})",
            "  );",
            "endmodule",
            "",
        ]),
        encoding="utf-8",
    )
    standard_cell_verilog = manifest_asset(
        manifest,
        toolchain_root,
        "standardCellVerilog",
    )
    standard_cell_primitives = manifest_asset(
        manifest,
        toolchain_root,
        "standardCellVerilogPrimitives",
    )
    definitions = process_verilog_definitions(manifest) + ["NO_PRIMITIVES=1"]
    definition_arguments = " ".join(f"-D {item}" for item in definitions)
    script = probe_root / "yosys-dft-equivalence.ys"
    script.write_text(
        "\n".join([
            f"read_verilog {definition_arguments} {standard_cell_primitives}",
            f"read_verilog {definition_arguments} {standard_cell_verilog}",
            f"read_verilog {probe_root / 'source.v'}",
            f"hierarchy -check -top {design['logicalTop']}",
            "proc",
            "flatten",
            "opt",
            f"rename {design['logicalTop']} gold",
            "design -save gold_design",
            "design -reset",
            f"read_verilog {definition_arguments} {standard_cell_primitives}",
            f"read_verilog {definition_arguments} {standard_cell_verilog}",
            f"read_verilog {transformed_netlist}",
            f"rename {design['logicalTop']} {design['logicalTop']}_scan",
            f"read_verilog {wrapper}",
            "hierarchy -check -top gate",
            "proc",
            "flatten",
            "opt",
            "design -copy-from gold_design -as gold gold",
            "equiv_make gold gate equivalence",
            "hierarchy -check -top equivalence",
            "equiv_simple",
            "equiv_induct -undef -seq 4",
            "equiv_status -assert",
            "log HOSTED_YOSYS_DFT_EQUIVALENCE_COMPLETE",
        ]) + "\n",
        encoding="utf-8",
    )
    log_path = log_root / "yosys-dft-equivalence.log"
    record = run_command(
        [
            str(tool_path(lock, toolchain_root, "yosys")),
            "-s",
            str(script),
        ],
        cwd=probe_root,
        timeout=lock["timeouts"]["oracleSeconds"],
        log_path=log_path,
    )
    output = log_path.read_text(encoding="utf-8", errors="replace")
    if (
        "HOSTED_YOSYS_DFT_EQUIVALENCE_COMPLETE" not in output
        or "Equivalence successfully proven" not in output
    ):
        raise MatrixFailure(
            "yosys_dft_equivalence_unverified",
            "Yosys did not prove functional-mode scan equivalence.",
            "Inspect the retained formal script, PDK models, and proof log.",
        )
    record.update({
        "oracle": "yosys-dft-equivalence",
        "cornerID": None,
        "designIdentitySHA256": design_identity,
        "consumedInputs": [
            artifact_input("driver", script),
            artifact_input("functionalWrapper", wrapper),
            artifact_input("sourceNetlist", probe_root / "source.v"),
            artifact_input("transformedNetlist", transformed_netlist),
            artifact_input("standardCellVerilog", standard_cell_verilog),
            artifact_input(
                "standardCellVerilogPrimitives",
                standard_cell_primitives,
            ),
        ],
        "outputArtifact": artifact_input("equivalenceLog", log_path),
    })
    return record


def find_dft_artifact(
    result: dict[str, Any],
    artifact_id: str,
) -> dict[str, Any]:
    matches = [
        item
        for item in result.get("artifacts", [])
        if isinstance(item, dict) and item.get("id") == artifact_id
    ]
    if len(matches) != 1:
        raise MatrixFailure(
            "dft_result_artifact_missing",
            f"DFTEngine result does not contain exactly one {artifact_id}.",
            "Retain the exact fault universe and scan execution plan.",
        )
    return matches[0]


def run_dft_cli_pipeline(
    lock: dict[str, Any],
    manifest: dict[str, Any],
    toolchain_root: Path,
    probe_root: Path,
    evidence_root: Path,
    design_identity: str,
) -> dict[str, Any]:
    workspace = evidence_root / "dft-workspace"
    inputs = workspace / "inputs"
    inputs.mkdir(parents=True, exist_ok=True)
    source_paths = {
        "source.v": probe_root / "source.v",
        "constraints.sdc": probe_root / "constraints.sdc",
        "pdk-identity.json": probe_root / "pdk-identity.json",
        "cell-library.json": probe_root / "cell-library.json",
        "openroad-scan.v": probe_root / "openroad-scan.v",
        "openroad-scan.def": probe_root / "openroad-scan.def",
        "openroad-dft.log": evidence_root / "oracle-logs" / "openroad-dft.log",
        "sky130-cell-models.v": manifest_asset(
            manifest,
            toolchain_root,
            "standardCellVerilog",
        ),
        "sky130-primitives.v": manifest_asset(
            manifest,
            toolchain_root,
            "standardCellVerilogPrimitives",
        ),
        "sky130-tt.lib": manifest_corner_asset(
            manifest,
            toolchain_root,
            manifest["process"]["corners"][0]["id"],
            "timingLibrary",
        ),
    }
    for name, source in source_paths.items():
        shutil.copyfile(source, inputs / name)

    executable = (
        evidence_root
        / "derived-data"
        / "Build"
        / "Products"
        / "Debug"
        / "dft-engine"
    )
    if not executable.is_file() or not os.access(executable, os.X_OK):
        raise MatrixFailure(
            "dft_cli_missing",
            f"The tested DFTEngine build did not produce {executable}.",
            "Build the executable product in the locked package scheme.",
        )
    design = load_json(probe_root / "design-contract.json")
    run_id = "hosted-sky130-dft"
    openroad_descriptor = dft_tool_descriptor(
        manifest,
        "openroad",
        engine_id="dft.scan-insertion",
        implementation_id="openroad-hosted-scan",
    )
    references = {
        "source": dft_artifact_reference(
            workspace,
            inputs / "source.v",
            artifact_id="hosted-dft-source",
            kind="netlist",
            artifact_format="verilog",
        ),
        "transformed": dft_artifact_reference(
            workspace,
            inputs / "openroad-scan.v",
            artifact_id="hosted-dft-transformed",
            kind="netlist",
            artifact_format="verilog",
        ),
        "scanDEF": dft_artifact_reference(
            workspace,
            inputs / "openroad-scan.def",
            artifact_id="hosted-dft-scandef",
            kind="layout",
            artifact_format="def",
        ),
        "cellLibrary": dft_artifact_reference(
            workspace,
            inputs / "cell-library.json",
            artifact_id="hosted-dft-cell-library",
            kind="model",
            artifact_format="json",
        ),
        "executionEvidence": dft_artifact_reference(
            workspace,
            inputs / "openroad-dft.log",
            artifact_id="hosted-dft-openroad-log",
            kind="log",
            artifact_format="text",
        ),
        "constraints": dft_artifact_reference(
            workspace,
            inputs / "constraints.sdc",
            artifact_id="hosted-dft-constraints",
            kind="constraint",
            artifact_format="sdc",
        ),
        "pdk": dft_artifact_reference(
            workspace,
            inputs / "pdk-identity.json",
            artifact_id="hosted-dft-pdk",
            kind="technology",
            artifact_format="json",
        ),
        "timingLibrary": dft_artifact_reference(
            workspace,
            inputs / "sky130-tt.lib",
            artifact_id="hosted-dft-timing-library",
            kind="timing-library",
            artifact_format="liberty",
        ),
    }
    request_path = workspace / "openroad-import-request.json"
    write_json(request_path, {
        "schemaVersion": 1,
        "runID": run_id,
        "architectureName": "hosted_sky130_scan",
        "topModule": design["logicalTop"],
        "scanEnableSignal": design["scanEnablePort"],
        "testModeSignal": design["testModePort"],
        "sourceNetlistArtifact": references["source"],
        "transformedNetlistArtifact": references["transformed"],
        "scanDEFArtifact": references["scanDEF"],
        "cellLibraryArtifact": references["cellLibrary"],
        "executionEvidenceArtifact": references["executionEvidence"],
        "producer": openroad_descriptor,
    })
    timeout = lock["timeouts"]["oracleSeconds"]
    pipeline_invocations = [
        run_command(
            [
                str(executable),
                "import-openroad-scan",
                "--request",
                str(request_path),
                "--output-dir",
                str(workspace),
                "--result",
                str(workspace / "openroad-import-result.json"),
            ],
            cwd=workspace,
            timeout=timeout,
            log_path=evidence_root / "oracle-logs" / "dft-import.log",
        )
    ]
    import_result = load_json(workspace / "openroad-import-result.json")
    if (
        import_result.get("processID") != "sky130A"
        or import_result.get("pdkDigest")
        != references["pdk"]["digest"]["hexadecimalValue"]
    ):
        raise MatrixFailure(
            "dft_import_process_mismatch",
            "The canonical scan import is detached from the locked PDK identity.",
            "Use one process-bound cell mapping and PDK reference.",
        )
    configuration_path = workspace / "atpg-configuration.json"
    write_json(configuration_path, {
        "schemaVersion": 1,
        "runID": run_id,
        "constraints": {
            "modes": [{
                "modeID": "scan",
                "artifact": references["constraints"],
            }],
        },
        "pdk": {
            "manifest": references["pdk"],
            "processID": "sky130A",
            "version": "sky130A-open-reference-v1",
            "digest": references["pdk"]["digest"]["hexadecimalValue"],
        },
        "cellLibrary": {
            "artifact": references["cellLibrary"],
            "processID": "sky130A",
            "version": "sky130A-open-reference-v1",
            "manifestDigest": canonical_json_digest(
                load_json(inputs / "cell-library.json")
            ),
            "timingLibraryArtifact": references["timingLibrary"],
        },
        "clocks": [{
            "id": "scan-clock",
            "signalName": design["clockPort"],
            "periodNanoseconds": 10,
            "dutyCycle": 0.5,
            "isGenerated": False,
        }],
        "domainClockIDs": {
            design["scanDomainID"]: "scan-clock",
        },
        "atpg": {
            "maximumPatternCount": 128,
            "patternLength": 16,
            "abortLimit": 0,
            "randomSeed": 1,
            "supportedProcessFamilies": [],
            "patternFormat": "json",
            "faultSource": "gateLevel",
            "maximumExhaustiveInputCount": 8,
            "maximumSequentialCycleCount": 4,
            "sequentialCellContracts": [],
        },
    })
    atpg_request_path = workspace / "atpg-request.json"
    pipeline_invocations.append(
        run_command(
            [
                str(executable),
                "compose-atpg-request",
                "--import-result",
                str(workspace / "openroad-import-result.json"),
                "--configuration",
                str(configuration_path),
                "--output-dir",
                str(workspace),
                "--result",
                str(atpg_request_path),
            ],
            cwd=workspace,
            timeout=timeout,
            log_path=evidence_root / "oracle-logs" / "dft-compose-atpg.log",
        )
    )
    atpg_result_path = workspace / "atpg-result.json"
    pipeline_invocations.append(
        run_command(
            [
                str(executable),
                "execute",
                "--request",
                str(atpg_request_path),
                "--output-dir",
                str(workspace),
                "--result",
                str(atpg_result_path),
            ],
            cwd=workspace,
            timeout=timeout,
            log_path=evidence_root / "oracle-logs" / "dft-atpg.log",
        )
    )
    atpg_result = load_json(atpg_result_path)
    if atpg_result.get("status") != "completed":
        raise MatrixFailure(
            "dft_atpg_not_completed",
            "DFTEngine ATPG did not complete over the realized scan design.",
            "Inspect retained typed diagnostics and correct the design or model.",
        )
    fault_universe = find_dft_artifact(atpg_result, "dft-fault-universe")
    execution_plan = find_dft_artifact(
        atpg_result,
        "dft-scan-pattern-execution-plan",
    )
    execution_plan_path = dft_artifact_path(
        workspace,
        execution_plan,
        "dft execution plan",
    )
    stil_path = workspace / "hosted-scan-patterns.stil"
    pipeline_invocations.append(
        run_command(
            [
                str(executable),
                "convert-scan-pattern",
                "--plan",
                str(execution_plan_path),
                "--name",
                "hosted_sky130_scan_patterns",
                "--format",
                "stil",
                "--result",
                str(stil_path),
            ],
            cwd=workspace,
            timeout=timeout,
            log_path=evidence_root / "oracle-logs" / "dft-stil.log",
        )
    )
    pattern_reference = dft_artifact_reference(
        workspace,
        stil_path,
        artifact_id="hosted-dft-stil",
        kind="test-pattern",
        artifact_format="stil",
    )
    model_references = [
        dft_artifact_reference(
            workspace,
            inputs / "sky130-cell-models.v",
            artifact_id="hosted-dft-cell-models",
            kind="model",
            artifact_format="verilog",
        ),
        dft_artifact_reference(
            workspace,
            inputs / "sky130-primitives.v",
            artifact_id="hosted-dft-primitives",
            kind="model",
            artifact_format="verilog",
        ),
    ]
    universe_path = dft_artifact_path(
        workspace,
        fault_universe,
        "dft fault universe",
    )
    universe = load_json(universe_path)
    fault_ids = [
        item["id"]
        for item in universe.get("faults", [])
        if isinstance(item, dict) and isinstance(item.get("id"), str)
    ]
    if not fault_ids:
        raise MatrixFailure(
            "dft_fault_universe_empty",
            "Realized scan ATPG retained no replayable faults.",
            "Correct gate-level fault extraction for the scan design.",
        )
    replay_request_path = workspace / "replay-request.json"
    write_json(replay_request_path, {
        "schemaVersion": 1,
        "runID": run_id,
        "topModule": design["logicalTop"],
        "patternArtifact": pattern_reference,
        "scanNetlistArtifact": references["transformed"],
        "scanImplementation": import_result["scanImplementation"],
        "faultUniverseArtifact": fault_universe,
        "cellModelArtifacts": model_references,
        "preprocessorDefines": ["FUNCTIONAL"],
        "faultIDs": fault_ids,
    })
    compiler_descriptor = dft_tool_descriptor(
        manifest,
        "iverilog",
        engine_id="dft.pattern-replay",
        implementation_id="iverilog-hosted-compiler",
    )
    simulator_descriptor = dft_tool_descriptor(
        manifest,
        "iverilog",
        engine_id="dft.pattern-replay",
        implementation_id="vvp-hosted-simulator",
        companion_name="vvp",
    )
    compiler_descriptor_path = workspace / "iverilog-descriptor.json"
    simulator_descriptor_path = workspace / "vvp-descriptor.json"
    write_json(compiler_descriptor_path, compiler_descriptor)
    write_json(simulator_descriptor_path, simulator_descriptor)
    replay_result_path = workspace / "replay-result.json"
    replay_invocation = run_command(
        [
            str(executable),
            "replay",
            "--request",
            str(replay_request_path),
            "--output-dir",
            str(workspace),
            "--compiler",
            str(tool_path(lock, toolchain_root, "iverilog")),
            "--compiler-descriptor",
            str(compiler_descriptor_path),
            "--simulator",
            str(tool_companion_path(
                lock,
                toolchain_root,
                "iverilog",
                "vvp",
            )),
            "--simulator-descriptor",
            str(simulator_descriptor_path),
            "--timeout-seconds",
            str(timeout),
            "--termination-grace-seconds",
            "2",
            "--result",
            str(replay_result_path),
        ],
        cwd=workspace,
        timeout=timeout * 2,
        log_path=evidence_root / "oracle-logs" / "dft-replay.log",
    )
    replay_result = load_json(replay_result_path)
    observations = replay_result.get("observations")
    outcomes = (
        atpg_result.get("payload", {})
        .get("coverageEvidence", {})
        .get("outcomes", [])
    )
    producer_detected = {
        item.get("faultID"): item.get("status") == "detected"
        for item in outcomes
        if isinstance(item, dict)
    }
    replay_detected = {
        item.get("faultID"): item.get("detected")
        for item in observations
        if isinstance(item, dict)
    } if isinstance(observations, list) else {}
    if (
        set(producer_detected) != set(fault_ids)
        or set(replay_detected) != set(fault_ids)
        or replay_detected != producer_detected
    ):
        raise MatrixFailure(
            "dft_replay_correlation_mismatch",
            "Icarus fault observations do not exactly match native ATPG outcomes.",
            "Inspect the retained STIL, harness, scan netlist, and fault evidence.",
        )
    replay_invocation.update({
        "oracle": "iverilog-dft-replay",
        "cornerID": None,
        "designIdentitySHA256": design_identity,
        "consumedInputs": [
            artifact_input("patternArtifact", stil_path),
            artifact_input("scanNetlistArtifact", inputs / "openroad-scan.v"),
            artifact_input(
                "scanImplementationArtifact",
                dft_artifact_path(
                    workspace,
                    import_result["scanImplementation"]["artifact"],
                    "scan implementation",
                ),
            ),
            artifact_input("faultUniverseArtifact", universe_path),
            artifact_input("standardCellVerilog", inputs / "sky130-cell-models.v"),
            artifact_input(
                "standardCellVerilogPrimitives",
                inputs / "sky130-primitives.v",
            ),
            artifact_input("compilerDescriptor", compiler_descriptor_path),
            artifact_input("simulatorDescriptor", simulator_descriptor_path),
        ],
        "outputArtifact": artifact_input("replayResult", replay_result_path),
        "pipelineInvocations": pipeline_invocations,
        "pipelineInputs": [
            artifact_input("sourceNetlist", inputs / "source.v"),
            artifact_input(
                "transformedNetlist",
                inputs / "openroad-scan.v",
            ),
            artifact_input("scanDEF", inputs / "openroad-scan.def"),
            artifact_input(
                "scanCellLibrary",
                inputs / "cell-library.json",
            ),
            artifact_input(
                "executionEvidence",
                inputs / "openroad-dft.log",
            ),
            artifact_input(
                "scanConstraints",
                inputs / "constraints.sdc",
            ),
            artifact_input("pdkIdentity", inputs / "pdk-identity.json"),
            artifact_input("timingLibrary", inputs / "sky130-tt.lib"),
        ],
        "correlation": {
            "faultCount": len(fault_ids),
            "detectedFaultCount": sum(producer_detected.values()),
            "status": "matched",
        },
    })
    return replay_invocation


def run_lane(args: argparse.Namespace) -> int:
    lane_name = args.lane
    evidence_root = Path(args.evidence_root).resolve()
    evidence_path = evidence_root / "lane-evidence.json"
    evidence_root.mkdir(parents=True, exist_ok=True)
    toolchain_root = Path(args.toolchain_root).resolve()
    diagnostics: list[dict[str, str]] = []
    evidence: dict[str, Any] = {
        "schemaVersion": SCHEMA_VERSION,
        "kind": "hosted-installed-tool-lane",
        "status": "blocked",
        "generatedAt": utc_now(),
        "lane": lane_name,
        "package": {"repository": None, "revision": None},
        "profileIdentitySHA256": None,
        "realizationIdentitySHA256": None,
        "toolchainManifestSHA256": None,
        "process": None,
        "tools": None,
        "designInputIdentity": None,
        "qualifiedCornerIDs": [],
        "releaseHandoffTestFilters": [],
        "releaseHandoffEvidence": None,
        "oracleInvocations": [],
        "xcodebuildInvocations": [],
        "diagnostics": diagnostics,
    }
    try:
        lock_path = Path(args.lock).resolve()
        lock = load_json(lock_path)
        validate_lock(lock)
        if lane_name not in lock["lanes"]:
            raise MatrixFailure("unknown_lane", f"Unknown lane {lane_name}.", "Select a lane from the lock.")
        lane = lock["lanes"][lane_name]
        evidence["package"]["repository"] = lane["repository"]
        archive = Path(args.archive).resolve()
        extract_archive(archive, toolchain_root)
        manifest, manifest_digest = verify_toolchain(lock, toolchain_root)
        evidence["profileIdentitySHA256"] = manifest["profileIdentitySHA256"]
        evidence["realizationIdentitySHA256"] = manifest[
            "realizationIdentitySHA256"
        ]
        evidence["toolchainManifestSHA256"] = manifest_digest
        evidence["process"] = manifest["process"]
        evidence["tools"] = manifest["tools"]
        package_root, package_revision = prepare_package(
            lane_name,
            lane,
            Path(args.host_checkout).resolve(),
            Path(args.work_root).resolve(),
            lock["timeouts"]["dependencyResolutionSeconds"],
            evidence_root,
        )
        evidence["package"]["revision"] = package_revision
        ensure_remote_dependencies(package_root, lock["timeouts"]["dependencyResolutionSeconds"], evidence_root)
        probe_root = evidence_root / "oracle-inputs"
        corpus_key = "dftCorpus" if lane_name == "dft" else "corpus"
        materialize_corpus(lock_path, lock, probe_root, corpus_key)
        design_input_identity = (
            dft_probe_input_identity(probe_root)
            if lane_name == "dft"
            else probe_input_identity(probe_root, manifest, toolchain_root)
        )
        evidence["designInputIdentity"] = design_input_identity
        executed_corner_ids: set[str] = set()
        if lane_name == "dft":
            evidence["oracleInvocations"].append(
                run_openroad_dft_oracle(
                    lock,
                    manifest,
                    toolchain_root,
                    probe_root,
                    evidence_root / "oracle-logs",
                    design_input_identity["sha256"],
                )
            )
            evidence["oracleInvocations"].append(
                run_yosys_dft_equivalence_oracle(
                    lock,
                    manifest,
                    toolchain_root,
                    probe_root,
                    evidence_root / "oracle-logs",
                    design_input_identity["sha256"],
                )
            )
        else:
            corner_sensitive_oracles = {"openrcx", "opensta", "ngspice-dc"}
            for oracle in lane["oracles"]:
                corner_ids = [corner["id"] for corner in manifest["process"]["corners"]] if oracle in corner_sensitive_oracles else [None]
                for corner_id in corner_ids:
                    evidence["oracleInvocations"].append(
                        run_oracle(
                            oracle,
                            lock,
                            manifest,
                            toolchain_root,
                            probe_root,
                            evidence_root / "oracle-logs",
                            design_input_identity["sha256"],
                            corner_id,
                        )
                    )
                    if corner_id is not None:
                        executed_corner_ids.add(corner_id)
        evidence["qualifiedCornerIDs"] = sorted(executed_corner_ids)
        if lane_name == "xcircuite":
            evidence["releaseHandoffTestFilters"] = [
                test_filter
                for test_filter in lane["tests"]
                if "EndToEndDesignFlowTests" in test_filter
                or "ReleaseFlowStageExecutorTests" in test_filter
                or "ReleaseSignoffRawEvidenceValidatorTests" in test_filter
            ]
        evidence["xcodebuildInvocations"] = run_xcodebuild_lane(
            lane,
            package_root,
            evidence_root,
            package_environment(lock, manifest, toolchain_root),
            lock["timeouts"],
        )
        for invocation in evidence["xcodebuildInvocations"]:
            invocation["designIdentitySHA256"] = design_input_identity["sha256"]
        if lane_name == "dft":
            evidence["oracleInvocations"].append(
                run_dft_cli_pipeline(
                    lock,
                    manifest,
                    toolchain_root,
                    probe_root,
                    evidence_root,
                    design_input_identity["sha256"],
                )
            )
        if lane_name == "xcircuite":
            evidence["releaseHandoffEvidence"] = {
                "designIdentitySHA256": design_input_identity["sha256"],
                "inputArtifacts": design_input_identity["artifacts"],
                "testFilters": evidence["releaseHandoffTestFilters"],
                "status": "passed",
            }
        evidence["status"] = "passed"
        evidence["generatedAt"] = utc_now()
        write_json(evidence_path, evidence)
        return 0
    except (MatrixFailure, OSError, tarfile.TarError) as error:
        failure = error if isinstance(error, MatrixFailure) else MatrixFailure(
            "lane_io_failure",
            str(error),
            "Inspect the retained lane workspace and retry after correcting the I/O failure.",
        )
        diagnostics.append(failure.diagnostic())
        evidence["generatedAt"] = utc_now()
        write_json(evidence_path, evidence)
        return 1


def validate_dft_consumed_input_contract(
    lane: dict[str, Any],
    evidence: dict[str, Any],
) -> None:
    identity = evidence.get("designInputIdentity")
    if not isinstance(identity, dict) or not isinstance(identity.get("artifacts"), list):
        raise MatrixFailure(
            "dft_corpus_missing",
            "The DFT lane has no immutable scan corpus identity.",
            "Retain the exact source, constraint, PDK, and scan-cell inputs.",
        )
    expected_design = {
        "schemaVersion": 1,
        "designID": "sky130-hd-scan-1",
        "logicalTop": "hosted_dft_probe",
        "clockPort": "clock",
        "dataInputPort": "data_in",
        "setPort": "set_b",
        "dataOutputPort": "data_out",
        "testModePort": "test_mode",
        "scanEnablePort": "scan_enable_0",
        "scanInputPort": "scan_in_0",
        "scanDomainID": "default",
        "functionalCell": "sky130_fd_sc_hd__dfstp_1",
        "scanCell": "sky130_fd_sc_hd__sdfsbp_1",
    }
    if identity.get("designDefinition") != expected_design:
        raise MatrixFailure(
            "dft_design_definition_mismatch",
            "The DFT lane does not identify the locked scan corpus.",
            "Use the exact hosted DFT design contract.",
        )
    corpus_artifacts = identity["artifacts"]
    corpus_by_role = {
        item.get("role"): item
        for item in corpus_artifacts
        if isinstance(item, dict)
    }
    required_corpus_roles = {
        "corpusManifest",
        "designContract",
        "sourceNetlist",
        "scanConstraints",
        "pdkIdentity",
        "scanCellLibrary",
    }
    if (
        set(corpus_by_role) != required_corpus_roles
        or len(corpus_by_role) != len(corpus_artifacts)
    ):
        raise MatrixFailure(
            "dft_corpus_incomplete",
            "The DFT lane does not retain the complete scan corpus.",
            "Restore every immutable DFT corpus artifact.",
        )
    for artifact in corpus_by_role.values():
        validate_input_digest(artifact, f"DFT corpus {artifact.get('role')}")
    computed_identity = hashlib.sha256(
        json.dumps(
            [
                {
                    "role": item["role"],
                    "sha256": item["sha256"],
                    "byteCount": item["byteCount"],
                }
                for item in corpus_artifacts
            ],
            separators=(",", ":"),
            sort_keys=True,
        ).encode("utf-8")
    ).hexdigest()
    if identity.get("sha256") != computed_identity:
        raise MatrixFailure(
            "dft_corpus_digest_mismatch",
            "The DFT design identity does not match its retained bytes.",
            "Regenerate the identity from the exact corpus artifact digests.",
        )
    process = evidence.get("process")
    if not isinstance(process, dict):
        raise MatrixFailure(
            "process_evidence_missing",
            "The DFT lane has no process evidence.",
            "Retain the locked process realization.",
        )
    process_assets = {
        item.get("role"): item
        for item in process.get("assets", [])
        if isinstance(item, dict)
    }
    corner_assets = {
        item.get("role"): item
        for item in process.get("corners", [{}])[0].get("assets", [])
        if isinstance(item, dict)
    }
    expected_roles = {
        "openroad-dft": {
            "driver",
            "sourceNetlist",
            "technologyLEF",
            "libraryLEF",
            "timingLibrary",
        },
        "yosys-dft-equivalence": {
            "driver",
            "functionalWrapper",
            "sourceNetlist",
            "transformedNetlist",
            "standardCellVerilog",
            "standardCellVerilogPrimitives",
        },
        "iverilog-dft-replay": {
            "patternArtifact",
            "scanNetlistArtifact",
            "scanImplementationArtifact",
            "faultUniverseArtifact",
            "standardCellVerilog",
            "standardCellVerilogPrimitives",
            "compilerDescriptor",
            "simulatorDescriptor",
        },
    }
    invocations = evidence.get("oracleInvocations")
    if not isinstance(invocations, list):
        raise MatrixFailure(
            "dft_oracle_evidence_missing",
            "The DFT lane has no oracle evidence.",
            "Execute the complete DFT oracle chain.",
        )
    by_oracle: dict[str, dict[str, Any]] = {}
    for invocation in invocations:
        if not isinstance(invocation, dict):
            raise MatrixFailure(
                "dft_oracle_evidence_invalid",
                "The DFT lane contains malformed oracle evidence.",
                "Rerun the DFT lane.",
            )
        oracle = invocation.get("oracle")
        if oracle not in expected_roles or oracle in by_oracle:
            raise MatrixFailure(
                "dft_oracle_inventory_mismatch",
                f"The DFT lane contains unexpected or duplicate oracle {oracle}.",
                "Execute each locked DFT oracle exactly once.",
            )
        consumed = invocation.get("consumedInputs")
        consumed_by_role = {
            item.get("role"): item
            for item in consumed
            if isinstance(item, dict)
        } if isinstance(consumed, list) else {}
        if (
            set(consumed_by_role) != expected_roles[oracle]
            or len(consumed_by_role) != len(consumed or [])
        ):
            raise MatrixFailure(
                "dft_consumed_input_roles_mismatch",
                f"Oracle {oracle} consumed roles do not match its contract.",
                "Record every and only the actual DFT tool inputs.",
            )
        for role, artifact in consumed_by_role.items():
            validate_input_digest(artifact, f"{oracle}/{role}")
            expected = (
                corpus_by_role.get(role)
                or process_assets.get(role)
                or corner_assets.get(role)
            )
            if expected is not None and (
                artifact.get("sha256") != expected.get("sha256")
                or artifact.get("byteCount") != expected.get("byteCount")
            ):
                raise MatrixFailure(
                    "dft_consumed_input_digest_mismatch",
                    f"Oracle {oracle} did not consume the retained {role} bytes.",
                    "Rerun the DFT tool from the locked corpus and process.",
                )
        invocation["_consumedByRole"] = consumed_by_role
        by_oracle[oracle] = invocation
    if set(by_oracle) != set(lane["oracles"]):
        raise MatrixFailure(
            "dft_oracle_execution_count_mismatch",
            "The DFT lane did not execute the complete locked oracle chain.",
            "Run OpenROAD, Yosys, and Icarus exactly once.",
        )
    openroad_outputs = {
        item.get("role"): item
        for item in by_oracle["openroad-dft"].get("outputArtifacts", [])
        if isinstance(item, dict)
    }
    if set(openroad_outputs) != {
        "transformedNetlist",
        "scanDEF",
        "executionEvidence",
    }:
        raise MatrixFailure(
            "dft_openroad_outputs_incomplete",
            "OpenROAD DFT output lineage is incomplete.",
            "Retain scan Verilog, DEF SCANCHAINS, and raw execution evidence.",
        )
    for artifact in openroad_outputs.values():
        validate_input_digest(artifact, f"openroad-dft/{artifact.get('role')}")
    transformed_identity = openroad_outputs["transformedNetlist"]
    for oracle, role in (
        ("yosys-dft-equivalence", "transformedNetlist"),
        ("iverilog-dft-replay", "scanNetlistArtifact"),
    ):
        consumed = by_oracle[oracle]["_consumedByRole"][role]
        if (
            consumed.get("sha256") != transformed_identity.get("sha256")
            or consumed.get("byteCount") != transformed_identity.get("byteCount")
        ):
            raise MatrixFailure(
                "dft_transformed_netlist_lineage_mismatch",
                f"Oracle {oracle} did not consume the OpenROAD scan netlist.",
                "Preserve byte-identical OpenROAD-to-oracle artifact lineage.",
            )
    pipeline_inputs = by_oracle["iverilog-dft-replay"].get("pipelineInputs")
    pipeline_by_role = {
        item.get("role"): item
        for item in pipeline_inputs
        if isinstance(item, dict)
    } if isinstance(pipeline_inputs, list) else {}
    expected_pipeline_roles = {
        "sourceNetlist",
        "transformedNetlist",
        "scanDEF",
        "scanCellLibrary",
        "executionEvidence",
        "scanConstraints",
        "pdkIdentity",
        "timingLibrary",
    }
    if (
        set(pipeline_by_role) != expected_pipeline_roles
        or len(pipeline_by_role) != len(pipeline_inputs or [])
    ):
        raise MatrixFailure(
            "dft_pipeline_input_roles_mismatch",
            "DFTEngine pipeline inputs do not match the realized-scan contract.",
            "Retain every and only the exact DFTEngine pipeline input.",
        )
    expected_pipeline_inputs = {
        "sourceNetlist": corpus_by_role["sourceNetlist"],
        "transformedNetlist": openroad_outputs["transformedNetlist"],
        "scanDEF": openroad_outputs["scanDEF"],
        "scanCellLibrary": corpus_by_role["scanCellLibrary"],
        "executionEvidence": openroad_outputs["executionEvidence"],
        "scanConstraints": corpus_by_role["scanConstraints"],
        "pdkIdentity": corpus_by_role["pdkIdentity"],
        "timingLibrary": corner_assets["timingLibrary"],
    }
    for role, artifact in pipeline_by_role.items():
        validate_input_digest(artifact, f"dft-pipeline/{role}")
        expected = expected_pipeline_inputs[role]
        if (
            artifact.get("sha256") != expected.get("sha256")
            or artifact.get("byteCount") != expected.get("byteCount")
        ):
            raise MatrixFailure(
                "dft_pipeline_input_lineage_mismatch",
                f"DFTEngine did not consume the retained {role} bytes.",
                "Rerun DFTEngine from the locked DFT corpus and process.",
            )
    correlation = by_oracle["iverilog-dft-replay"].get("correlation")
    if (
        not isinstance(correlation, dict)
        or correlation.get("status") != "matched"
        or not isinstance(correlation.get("faultCount"), int)
        or correlation["faultCount"] <= 0
    ):
        raise MatrixFailure(
            "dft_replay_correlation_missing",
            "Icarus replay lacks exact non-empty ATPG fault correlation.",
            "Retain raw replay observations and compare every active fault.",
        )
    for invocation in invocations:
        invocation.pop("_consumedByRole", None)


def validate_consumed_input_contract(lane_name: str, lane: dict[str, Any], evidence: dict[str, Any]) -> None:
    if lane_name == "dft":
        validate_dft_consumed_input_contract(lane, evidence)
        return
    identity = evidence.get("designInputIdentity")
    if not isinstance(identity, dict) or not isinstance(identity.get("artifacts"), list):
        raise MatrixFailure(
            "canonical_corpus_missing",
            f"Lane {lane_name} has no canonical design corpus.",
            "Retain the exact logical, physical, schematic, and electrical corpus inputs.",
        )
    corpus_artifacts = identity["artifacts"]
    if identity.get("designDefinition") != {
        "schemaVersion": 1,
        "designID": "sky130-hd-buffer-1",
        "logicalTop": "hosted_probe",
        "physicalTop": "sky130_fd_sc_hd__buf_1",
        "standardCell": "sky130_fd_sc_hd__buf_1",
        "pinMapping": {"a": "A", "y": "X"},
    }:
        raise MatrixFailure(
            "canonical_design_definition_mismatch",
            f"Lane {lane_name} does not identify the locked buffer design.",
            "Use the canonical logical top, physical top, standard cell, and pin mapping.",
        )
    corpus_by_role = {item.get("role"): item for item in corpus_artifacts if isinstance(item, dict)}
    required_corpus_roles = {
        "corpusManifest",
        "designContract",
        "logicalNetlist",
        "logicTestbench",
        "electricalTemplate",
        "physicalLayout",
        "schematicNetlist",
    }
    if set(corpus_by_role) != required_corpus_roles:
        raise MatrixFailure(
            "canonical_corpus_incomplete",
            f"Lane {lane_name} does not retain the complete canonical corpus.",
            "Materialize every canonical design projection before executing tools.",
        )
    for artifact in corpus_by_role.values():
        validate_input_digest(artifact, f"canonical corpus {artifact.get('role')}")
    canonical_bytes = json.dumps(
        [
            {
                "role": item["role"],
                "sha256": item["sha256"],
                "byteCount": item["byteCount"],
            }
            for item in corpus_artifacts
        ],
        separators=(",", ":"),
        sort_keys=True,
    ).encode("utf-8")
    computed_identity = hashlib.sha256(canonical_bytes).hexdigest()
    if identity.get("sha256") != computed_identity:
        raise MatrixFailure(
            "canonical_corpus_digest_mismatch",
            f"Lane {lane_name} canonical identity does not match its artifact bytes.",
            "Regenerate the corpus identity from the retained artifact digests.",
        )
    process = evidence.get("process")
    if not isinstance(process, dict):
        raise MatrixFailure("process_evidence_missing", f"Lane {lane_name} has no process evidence.", "Retain process inputs.")
    common_process = {
        item.get("role"): item
        for item in process.get("assets", [])
        if isinstance(item, dict)
    }
    grounding_pairs = (
        ("physicalLayout", "standardCellGDS"),
        ("schematicNetlist", "standardCellSPICE"),
    )
    for corpus_role, process_role in grounding_pairs:
        corpus_input = corpus_by_role[corpus_role]
        process_input = common_process.get(process_role)
        if not isinstance(process_input, dict) or (
            corpus_input.get("sha256") != process_input.get("sha256")
            or corpus_input.get("byteCount") != process_input.get("byteCount")
        ):
            raise MatrixFailure(
                "canonical_projection_grounding_mismatch",
                f"Lane {lane_name} {corpus_role} is not the locked {process_role} bytes.",
                "Materialize the canonical projection directly from the locked PDK artifact.",
            )
    corners = {
        item.get("id"): item
        for item in process.get("corners", [])
        if isinstance(item, dict)
    }
    expected_roles = {
        "magic-drc": {"driver", "physicalLayout", "magicStartup", "magicTechnology"},
        "netgen-lvs": {"physicalExtractedNetlist", "schematicNetlist", "netgenSetup"},
        "openroad": {"driver", "logicalNetlist", "technologyLEF", "libraryLEF", "timingLibrary"},
        "openrcx": {"driver", "logicalNetlist", "technologyLEF", "libraryLEF", "timingLibrary", "openRCXRules"},
        "opensta": {"driver", "logicalNetlist", "timingLibrary"},
        "ngspice-dc": {"electricalDeck", "schematicNetlist", "ngspiceModelLibrary"},
        "yosys-synthesis-equivalence": {
            "driver",
            "logicalNetlist",
            "standardCellVerilog",
            "standardCellVerilogPrimitives",
            "timingLibrary",
        },
        "iverilog-simulation": {
            "logicalNetlist",
            "logicTestbench",
            "standardCellVerilog",
            "standardCellVerilogPrimitives",
        },
        "verilator-lint": {
            "logicalNetlist",
            "standardCellVerilog",
            "standardCellVerilogPrimitives",
        },
    }
    invocations = evidence.get("oracleInvocations")
    if not isinstance(invocations, list):
        raise MatrixFailure("oracle_evidence_missing", f"Lane {lane_name} has no oracle evidence.", "Rerun the lane.")
    expected_counts = {
        oracle: len(corners) if oracle in {"openrcx", "opensta", "ngspice-dc"} else 1
        for oracle in lane["oracles"]
    }
    actual_counts: dict[str, int] = {}
    magic_physical_outputs: list[dict[str, Any]] = []
    netgen_physical_inputs: list[dict[str, Any]] = []
    for invocation in invocations:
        if not isinstance(invocation, dict):
            raise MatrixFailure("oracle_evidence_invalid", f"Lane {lane_name} has malformed oracle evidence.", "Rerun the lane.")
        oracle = invocation.get("oracle")
        if oracle not in expected_roles or oracle not in expected_counts:
            raise MatrixFailure("oracle_evidence_unexpected", f"Lane {lane_name} contains unexpected oracle {oracle}.", "Use the locked oracle inventory.")
        actual_counts[oracle] = actual_counts.get(oracle, 0) + 1
        consumed = invocation.get("consumedInputs")
        if not isinstance(consumed, list):
            raise MatrixFailure("consumed_inputs_missing", f"Oracle {oracle} has no consumed input evidence.", "Hash every file actually read by the tool.")
        consumed_by_role = {item.get("role"): item for item in consumed if isinstance(item, dict)}
        if set(consumed_by_role) != expected_roles[oracle] or len(consumed_by_role) != len(consumed):
            raise MatrixFailure(
                "consumed_input_roles_mismatch",
                f"Oracle {oracle} consumed roles do not match its contract.",
                "Record every and only the actual tool input files.",
            )
        corner_id = invocation.get("cornerID")
        corner_assets = {
            item.get("role"): item
            for item in corners.get(corner_id, {}).get("assets", [])
            if isinstance(item, dict)
        }
        for role, consumed_input in consumed_by_role.items():
            validate_input_digest(consumed_input, f"{oracle}/{role}")
            expected = corpus_by_role.get(role) or common_process.get(role) or corner_assets.get(role)
            if expected is not None and (
                consumed_input.get("sha256") != expected.get("sha256")
                or consumed_input.get("byteCount") != expected.get("byteCount")
            ):
                raise MatrixFailure(
                    "consumed_input_digest_mismatch",
                    f"Oracle {oracle} did not consume the retained {role} bytes.",
                    "Rerun the tool from the canonical corpus and locked process artifact.",
                )
        if oracle == "magic-drc":
            outputs = invocation.get("outputArtifacts")
            if not isinstance(outputs, list) or len(outputs) != 1:
                raise MatrixFailure("physical_projection_missing", "Magic physical netlist output is missing.", "Retain the extracted netlist.")
            validate_input_digest(outputs[0], "Magic physicalExtractedNetlist")
            magic_physical_outputs.append(outputs[0])
        elif oracle == "netgen-lvs":
            netgen_physical_inputs.append(consumed_by_role["physicalExtractedNetlist"])
    if actual_counts != expected_counts:
        raise MatrixFailure(
            "oracle_execution_count_mismatch",
            f"Lane {lane_name} did not execute the locked oracle/corner matrix.",
            "Execute each non-corner oracle once and every corner oracle at all locked corners.",
        )
    if netgen_physical_inputs:
        if len(magic_physical_outputs) != 1 or any(
            item.get("sha256") != magic_physical_outputs[0].get("sha256")
            or item.get("byteCount") != magic_physical_outputs[0].get("byteCount")
            for item in netgen_physical_inputs
        ):
            raise MatrixFailure(
                "lvs_projection_lineage_mismatch",
                "Netgen did not consume the exact physical netlist emitted by Magic.",
                "Preserve byte-identical Magic-to-Netgen artifact lineage.",
            )


def validate_input_digest(value: dict[str, Any], context: str) -> None:
    digest = value.get("sha256")
    byte_count = value.get("byteCount")
    path = value.get("path")
    if (
        not isinstance(path, str)
        or not path
        or not isinstance(digest, str)
        or re.fullmatch(r"[0-9a-f]{64}", digest) is None
        or not isinstance(byte_count, int)
        or isinstance(byte_count, bool)
        or byte_count <= 0
    ):
        raise MatrixFailure(
            "consumed_input_identity_invalid",
            f"{context} lacks a valid path, byte count, or SHA-256 digest.",
            "Hash the exact bytes consumed by the external tool.",
        )


def finalize(args: argparse.Namespace) -> int:
    lock = load_json(Path(args.lock).resolve())
    validate_lock(lock)
    input_root = Path(args.input_root).resolve()
    output = Path(args.output).resolve()
    lanes: list[dict[str, Any]] = []
    diagnostics: list[dict[str, str]] = []
    profile_digests: set[str] = set()
    realization_digests: set[str] = set()
    manifest_digests: set[str] = set()
    all_evidence_paths = list(input_root.glob("**/lane-evidence.json"))
    parsed_evidence: list[tuple[Path, dict[str, Any]]] = []
    for path in all_evidence_paths:
        try:
            parsed_evidence.append((path, load_json(path)))
        except MatrixFailure as error:
            diagnostics.append(error.diagnostic())
    for lane_name in sorted(lock["lanes"]):
        candidates = [
            (path, evidence)
            for path, evidence in parsed_evidence
            if evidence.get("lane") == lane_name
        ]
        if len(candidates) != 1:
            diagnostics.append(
                MatrixFailure(
                    "lane_evidence_missing" if not candidates else "lane_evidence_ambiguous",
                    f"Expected one evidence file for {lane_name}, found {len(candidates)}.",
                    "Rerun the missing or duplicated hosted lane.",
                ).diagnostic()
            )
            lanes.append({"lane": lane_name, "status": "blocked", "evidence": None})
            continue
        evidence_path, lane_evidence = candidates[0]
        raw_status = lane_evidence.get("status")
        status = "passed" if raw_status == "passed" else "blocked"
        profile_digest = lane_evidence.get("profileIdentitySHA256")
        realization_digest = lane_evidence.get("realizationIdentitySHA256")
        digest = lane_evidence.get("toolchainManifestSHA256")
        design_identity = lane_evidence.get("designInputIdentity")
        design_digest = design_identity.get("sha256") if isinstance(design_identity, dict) else None
        oracle_invocations = lane_evidence.get("oracleInvocations")
        if (
            not isinstance(design_digest, str)
            or re.fullmatch(r"[0-9a-f]{64}", design_digest) is None
            or not isinstance(oracle_invocations, list)
            or not oracle_invocations
            or any(
                not isinstance(invocation, dict)
                or invocation.get("designIdentitySHA256") != design_digest
                for invocation in oracle_invocations
            )
        ):
            status = "blocked"
            diagnostics.append(
                MatrixFailure(
                    "cross_oracle_design_identity_mismatch",
                    f"Hosted lane {lane_name} does not bind every oracle to one design identity.",
                    "Rerun every oracle from one immutable design input set.",
                ).diagnostic()
            )
        try:
            validate_consumed_input_contract(lane_name, lock["lanes"][lane_name], lane_evidence)
        except MatrixFailure as error:
            status = "blocked"
            diagnostics.append(error.diagnostic())
        if lane_name in {"pex", "timing", "electrical-signoff", "xcircuite"}:
            expected_corners = sorted(corner["id"] for corner in lock["process"]["corners"])
            if lane_evidence.get("qualifiedCornerIDs") != expected_corners:
                status = "blocked"
                diagnostics.append(
                    MatrixFailure(
                        "corner_coverage_incomplete",
                        f"Hosted lane {lane_name} does not cover every locked process corner.",
                        "Execute and retain TT, SS, and FF real-tool evidence.",
                    ).diagnostic()
                )
        if lane_name == "xcircuite":
            filters = lane_evidence.get("releaseHandoffTestFilters")
            handoff = lane_evidence.get("releaseHandoffEvidence")
            required_suites = {
                "EndToEndDesignFlowTests",
                "ReleaseFlowStageExecutorTests",
                "ReleaseSignoffRawEvidenceValidatorTests",
            }
            handoff_inputs = handoff.get("inputArtifacts") if isinstance(handoff, dict) else None
            corpus_inputs = design_identity.get("artifacts") if isinstance(design_identity, dict) else None
            handoff_by_role = {
                item.get("role"): item
                for item in handoff_inputs
                if isinstance(item, dict)
            } if isinstance(handoff_inputs, list) else {}
            corpus_by_role = {
                item.get("role"): item
                for item in corpus_inputs
                if isinstance(item, dict)
            } if isinstance(corpus_inputs, list) else {}
            handoff_inputs_match = set(handoff_by_role) == set(corpus_by_role) and all(
                handoff_by_role[role].get("sha256") == item.get("sha256")
                and handoff_by_role[role].get("byteCount") == item.get("byteCount")
                for role, item in corpus_by_role.items()
            )
            if (
                not isinstance(filters, list)
                or any(not any(suite in item for item in filters) for suite in required_suites)
                or not isinstance(handoff, dict)
                or handoff.get("status") != "passed"
                or handoff.get("designIdentitySHA256") != design_digest
                or not handoff_inputs_match
            ):
                status = "blocked"
                diagnostics.append(
                    MatrixFailure(
                        "release_handoff_evidence_missing",
                        "The Xcircuite lane lacks same-design flow and release handoff test evidence.",
                        "Run the required end-to-end, raw-evidence, and release handoff suites.",
                    ).diagnostic()
                )
        lane_record: dict[str, Any] = {
            "lane": lane_name,
            "status": status,
            "evidence": str(evidence_path.relative_to(input_root)),
            "profileIdentitySHA256": profile_digest if isinstance(profile_digest, str) else None,
            "realizationIdentitySHA256": (
                realization_digest
                if isinstance(realization_digest, str)
                else None
            ),
            "toolchainManifestSHA256": digest if isinstance(digest, str) else None,
        }
        if isinstance(lane_evidence.get("package"), dict):
            lane_record["package"] = lane_evidence["package"]
        lane_record["designInputSHA256"] = design_digest
        lane_record["qualifiedCornerIDs"] = lane_evidence.get("qualifiedCornerIDs", [])
        lanes.append(lane_record)
        if status != "passed":
            diagnostics.append(
                MatrixFailure(
                    "lane_not_passed",
                    f"Hosted lane {lane_name} is {raw_status or 'invalid'}.",
                    "Inspect its retained diagnostics and rerun after correction.",
                ).diagnostic()
            )
        if (
            isinstance(realization_digest, str)
            and re.fullmatch(r"[0-9a-f]{64}", realization_digest) is not None
        ):
            realization_digests.add(realization_digest)
        else:
            lane_record["status"] = "blocked"
            diagnostics.append(
                MatrixFailure(
                    "lane_realization_identity_invalid",
                    f"Hosted lane {lane_name} has no valid realization identity.",
                    "Rerun the lane from the exact acquired tool and process bytes.",
                ).diagnostic()
            )
        if isinstance(digest, str) and re.fullmatch(r"[0-9a-f]{64}", digest) is not None:
            manifest_digests.add(digest)
        else:
            lane_record["status"] = "blocked"
            diagnostics.append(
                MatrixFailure(
                    "lane_toolchain_digest_invalid",
                    f"Hosted lane {lane_name} has no valid toolchain manifest digest.",
                    "Rerun the lane from the acquired toolchain artifact.",
                ).diagnostic()
            )
        if (
            isinstance(profile_digest, str)
            and re.fullmatch(r"[0-9a-f]{64}", profile_digest) is not None
        ):
            profile_digests.add(profile_digest)
        else:
            lane_record["status"] = "blocked"
            diagnostics.append(
                MatrixFailure(
                    "lane_profile_digest_invalid",
                    f"Hosted lane {lane_name} has no valid profile identity.",
                    "Rerun the lane from the exact resolved production lock.",
                ).diagnostic()
            )
    if len(profile_digests) != 1:
        diagnostics.append(
            MatrixFailure(
                "profile_identity_not_uniform",
                f"Expected one profile identity across all lanes, found {len(profile_digests)}.",
                "Run every lane from the same resolved production profile.",
            ).diagnostic()
        )
    if len(manifest_digests) != 1:
        diagnostics.append(
            MatrixFailure(
                "toolchain_identity_not_uniform",
                f"Expected one toolchain identity across all lanes, found {len(manifest_digests)}.",
                "Run every lane from the same acquired toolchain artifact.",
            ).diagnostic()
        )
    if len(realization_digests) != 1:
        diagnostics.append(
            MatrixFailure(
                "realization_identity_not_uniform",
                "Expected one realization identity across all lanes, "
                f"found {len(realization_digests)}.",
                "Run every lane from the same acquired executable, dependency, and process bytes.",
            ).diagnostic()
        )
    report = {
        "schemaVersion": SCHEMA_VERSION,
        "kind": "hosted-installed-tool-publication-readiness",
        "status": "passed" if not diagnostics else "blocked",
        "generatedAt": utc_now(),
        "profileIdentitySHA256": next(iter(profile_digests)) if len(profile_digests) == 1 else None,
        "realizationIdentitySHA256": (
            next(iter(realization_digests))
            if len(realization_digests) == 1
            else None
        ),
        "toolchainManifestSHA256": next(iter(manifest_digests)) if len(manifest_digests) == 1 else None,
        "lanes": lanes,
        "diagnostics": diagnostics,
    }
    write_json(output, report)
    return 0


def gate(args: argparse.Namespace) -> int:
    evidence = load_json(Path(args.evidence).resolve())
    if evidence.get("status") == "passed":
        return 0
    print(json.dumps(evidence.get("diagnostics", []), indent=2), file=sys.stderr)
    return 1


def parser() -> argparse.ArgumentParser:
    root = argparse.ArgumentParser(description=__doc__)
    commands = root.add_subparsers(dest="command", required=True)
    acquire_parser = commands.add_parser("acquire")
    acquire_parser.add_argument("--lock", required=True)
    acquire_parser.add_argument("--toolchain-root", required=True)
    acquire_parser.add_argument("--evidence", required=True)
    acquire_parser.add_argument("--archive", required=True)
    acquire_parser.set_defaults(handler=acquire)

    lane_parser = commands.add_parser("run-lane")
    lane_parser.add_argument("--lock", required=True)
    lane_parser.add_argument("--lane", required=True)
    lane_parser.add_argument("--archive", required=True)
    lane_parser.add_argument("--toolchain-root", required=True)
    lane_parser.add_argument("--host-checkout", required=True)
    lane_parser.add_argument("--work-root", required=True)
    lane_parser.add_argument("--evidence-root", required=True)
    lane_parser.set_defaults(handler=run_lane)

    finalize_parser = commands.add_parser("finalize")
    finalize_parser.add_argument("--lock", required=True)
    finalize_parser.add_argument("--input-root", required=True)
    finalize_parser.add_argument("--output", required=True)
    finalize_parser.set_defaults(handler=finalize)

    gate_parser = commands.add_parser("gate")
    gate_parser.add_argument("--evidence", required=True)
    gate_parser.set_defaults(handler=gate)
    return root


def main() -> int:
    arguments = parser().parse_args()
    try:
        return arguments.handler(arguments)
    except MatrixFailure as error:
        print(json.dumps(error.diagnostic(), indent=2), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
