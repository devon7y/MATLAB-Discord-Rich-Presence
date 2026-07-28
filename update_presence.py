# This script updates Discord Rich Presence for MATLAB.
# It monitors a communication file for the currently active MATLAB file
# and updates the Discord status accordingly.
# Author: Devon Yanitski and Gemini CLI 0.1.13

import ctypes
import os
import sys
import time

from pypresence import Presence

CLIENT_ID = "1399483753474166916"
POLL_SECONDS = 2
RECONNECT_SECONDS = 15
# The communication file is removed by discordrpc.stop(). A few consecutive
# misses (rather than one) keeps a transient filesystem hiccup from ending the
# session early.
MISSING_COMM_LIMIT = 5

if os.name == "nt":
    _KERNEL32 = ctypes.WinDLL("kernel32", use_last_error=True)
    _PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
    _STILL_ACTIVE = 259
    _ERROR_ACCESS_DENIED = 5


def matlab_is_running(pid):
    """Report whether the MATLAB process that launched us is still alive.

    Without this the helper would outlive a MATLAB crash or a force quit,
    leaving a stale status on Discord forever.
    """
    if pid <= 0:
        return True

    if os.name == "nt":
        handle = _KERNEL32.OpenProcess(_PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
        if not handle:
            # Access denied means the process exists but is not queryable.
            return ctypes.get_last_error() == _ERROR_ACCESS_DENIED
        exit_code = ctypes.c_ulong()
        ok = _KERNEL32.GetExitCodeProcess(handle, ctypes.byref(exit_code))
        _KERNEL32.CloseHandle(handle)
        return bool(ok) and exit_code.value == _STILL_ACTIVE

    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError:
        return True
    return True


def disconnect(rpc):
    if rpc is None:
        return None
    try:
        rpc.clear()
    except Exception:
        pass
    try:
        rpc.close()
    except Exception:
        pass
    return None


def update_presence_loop(comm_file_path, matlab_pid):
    rpc = None
    # The communication file already holds the active file MATLAB saw at launch,
    # and the first poll below reads it because last_mtime starts unset.
    current_file = ""
    last_mtime = None
    last_payload = None
    missing_comm_count = 0
    next_connect_attempt = 0.0
    start_time = int(time.time())

    try:
        while True:
            if not matlab_is_running(matlab_pid):
                break

            # Read the active file, and treat a vanished communication file as
            # the signal that MATLAB asked us to shut down.
            if os.path.exists(comm_file_path):
                missing_comm_count = 0
                try:
                    new_mtime = os.path.getmtime(comm_file_path)
                    if new_mtime != last_mtime:
                        last_mtime = new_mtime
                        with open(comm_file_path, "r") as handle:
                            current_file = handle.read().strip()
                except OSError:
                    pass
            else:
                missing_comm_count += 1
                if missing_comm_count >= MISSING_COMM_LIMIT:
                    break

            if current_file:
                details_text = "Editing {}".format(os.path.basename(current_file))
            else:
                details_text = "Idle"
            state_text = "In MATLAB"

            # Connect lazily and keep retrying, so that starting Discord after
            # MATLAB still results in a status.
            now = time.time()
            if rpc is None and now >= next_connect_attempt:
                next_connect_attempt = now + RECONNECT_SECONDS
                candidate = None
                try:
                    candidate = Presence(CLIENT_ID)
                    candidate.connect()
                    rpc = candidate
                    last_payload = None
                except Exception:
                    disconnect(candidate)
                    rpc = None

            if rpc is not None:
                payload = (details_text, state_text)
                if payload != last_payload:
                    try:
                        rpc.update(
                            details=details_text,
                            state=state_text,
                            start=start_time,
                            large_image="matlab_logo",
                            large_text="MATLAB",
                        )
                        last_payload = payload
                    except Exception:
                        # Discord went away. Drop the connection and let the
                        # retry above pick it back up.
                        rpc = disconnect(rpc)
                        last_payload = None
                        next_connect_attempt = time.time() + RECONNECT_SECONDS

            time.sleep(POLL_SECONDS)
    finally:
        disconnect(rpc)


if __name__ == "__main__":
    # Usage: update_presence.py <comm file> <MATLAB pid> <pid file>
    comm_file_path = sys.argv[1] if len(sys.argv) > 1 else ""
    try:
        matlab_pid = int(sys.argv[2]) if len(sys.argv) > 2 else 0
    except ValueError:
        matlab_pid = 0
    pid_file_path = sys.argv[3] if len(sys.argv) > 3 else ""

    if not comm_file_path:
        sys.exit(1)

    # MATLAB waits for this file to confirm the helper actually launched, and
    # uses it to terminate the helper on platforms without pkill.
    if pid_file_path:
        try:
            with open(pid_file_path, "w") as handle:
                handle.write(str(os.getpid()))
        except OSError:
            pid_file_path = ""

    try:
        update_presence_loop(comm_file_path, matlab_pid)
    finally:
        if pid_file_path:
            try:
                os.remove(pid_file_path)
            except OSError:
                pass
