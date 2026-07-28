% This function stops the Discord Rich Presence integration.
% It stops and deletes the MATLAB timer, terminates the associated Python process,
% and cleans up the communication files.
% Author: Devon Yanitski and Gemini CLI 0.1.13

function stop()
    % STOP - Stops the Discord Rich Presence integration.
    %
    % This function finds the active Discord RPC timer, stops it, and removes it.
    % It also attempts to clear the Rich Presence status in Discord.
    %
    % Usage:
    %   discordrpc.stop()

    % --- Find and Stop the Timer ---
    timerName = 'discordRichPresenceTimer';
    existingTimers = timerfind('Name', timerName);

    if ~isempty(existingTimers)
        try
            stop(existingTimers);
            delete(existingTimers);
        catch e
            warning('An error occurred while trying to stop the timer.\n%s', e.message);
        end
    end

    if isappdata(0, 'discordRPCTimer')
        rmappdata(0, 'discordRPCTimer');
    end

    % --- Kill the Python Helper ---
    % The helper records its own PID, which works on every platform. Deleting
    % the communication file below is the backstop: the helper exits by itself
    % once that file disappears.
    pidFilePath = getStoredPath('discordRPCPidFile');
    if ~isempty(pidFilePath) && isfile(pidFilePath)
        killByPidFile(pidFilePath);
        try
            delete(pidFilePath);
        catch
            % The helper may have removed it already.
        end
    elseif isunix
        % Fall back to matching the command line for processes left over from a
        % previous session. Windows has no equivalent that is safe to run here.
        system('pkill -9 -f "update_presence.py"');
    end

    % --- Clean up Communication File ---
    commFilePath = getStoredPath('discordRPCCommFile');
    if ~isempty(commFilePath) && isfile(commFilePath)
        try
            delete(commFilePath);
        catch e
            warning('Failed to delete communication file: %s\n%s', commFilePath, e.message);
        end
    end

    if isappdata(0, 'discordRPCCommFile')
        rmappdata(0, 'discordRPCCommFile');
    end
    if isappdata(0, 'discordRPCPidFile')
        rmappdata(0, 'discordRPCPidFile');
    end
end

function value = getStoredPath(name)
    % Read a stored path, tolerating the base-workspace layout used by older
    % versions of this toolbox.
    value = '';
    if isappdata(0, name)
        value = getappdata(0, name);
    else
        try
            if evalin('base', sprintf('exist(''%s'', ''var'')', name))
                value = evalin('base', name);
                evalin('base', sprintf('clear %s', name));
            end
        catch
            value = '';
        end
    end
    if ~ischar(value) && ~isstring(value)
        value = '';
    else
        value = char(value);
    end
end

function killByPidFile(pidFilePath)
    try
        pid = str2double(strtrim(fileread(pidFilePath)));
    catch
        return; % The helper removed the file while we were reading it.
    end

    if ~isfinite(pid) || pid <= 0
        return;
    end

    if ispc
        command = sprintf('taskkill /PID %d /F', round(pid));
    else
        command = sprintf('kill -9 %d', round(pid));
    end

    % A non-zero status here just means the process had already exited, so the
    % result is deliberately ignored.
    [~, ~] = system(command);
end
