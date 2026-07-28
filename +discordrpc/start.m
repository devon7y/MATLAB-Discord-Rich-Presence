% This function initializes the Discord Rich Presence integration for MATLAB.
% It starts a Python script in the background to manage the Discord presence
% and sets up a MATLAB timer to periodically update the active file information.
% Author: Devon Yanitski and Gemini CLI 0.1.13

function start()
    % START - Initializes the Discord Rich Presence integration.
    %
    % This function sets up and starts a timer that periodically checks for the
    % currently active file in the MATLAB editor and updates Discord Rich Presence.
    %
    % It ensures that only one instance of the timer is running at any time.
    %
    % Usage:
    %   discordrpc.start()

    % --- Timer Configuration ---
    timerName = 'discordRichPresenceTimer';

    % Stop any existing timers with the same name to prevent duplicates
    existingTimers = timerfind('Name', timerName);
    if ~isempty(existingTimers)
        try
            stop(existingTimers);
            delete(existingTimers);
        catch e
            warning('An error occurred while trying to stop the timer.\n%s', e.message);
        end
    end

    % --- Python Process Management ---
    % Ensure any old Python process is killed before starting a new one
    discordrpc.stop(); % Call stop to clean up any previous runs

    % Define communication file paths (in temp directory). State is kept in the
    % root object's application data rather than the base workspace so that a
    % user running "clear" does not break the running integration.
    stamp = char(datetime('now', 'Format', 'yyyyMMddHHmmssSSS'));
    commFilePath = fullfile(tempdir, sprintf('matlab_discord_rpc_comm_%s.txt', stamp));
    pidFilePath = [commFilePath '.pid'];
    setappdata(0, 'discordRPCCommFile', commFilePath);
    setappdata(0, 'discordRPCPidFile', pidFilePath);

    % Get Python executable path
    [pythonExecutable, isFound] = discordrpc.findPythonExecutable();
    if ~isFound
        warning('Discord RPC: Python executable not found. Please run discordrpc.setup().');
        return;
    end

    % Get Python script path
    toolboxRoot = fileparts(fileparts(mfilename('fullpath')));
    pythonScriptPath = fullfile(toolboxRoot, 'update_presence.py');
    if ~isfile(pythonScriptPath)
        warning('Discord RPC: Python script not found at %s', pythonScriptPath);
        return;
    end

    % Get initial active file
    currentFile = '';
    try
        activeEditor = matlab.desktop.editor.getActive;
        if ~isempty(activeEditor)
            currentFile = activeEditor.Filename;
        end
    catch
        % Editor not available
    end

    % Write initial file to communication file
    try
        fid = fopen(commFilePath, 'w');
        if fid < 0
            error('Could not open %s for writing.', commFilePath);
        end
        fprintf(fid, '%s', currentFile);
        fclose(fid);
    catch e
        warning('Discord RPC: Could not write to communication file: %s', e.message);
        return;
    end

    % Launch the Python helper in the background. It reads the active file from
    % the communication file, watches this MATLAB process, and exits on its own
    % if MATLAB goes away.
    matlabPid = feature('getpid');
    helperArgs = {commFilePath, sprintf('%d', matlabPid), pidFilePath};

    if ~launchHelper(pythonExecutable, pythonScriptPath, helperArgs)
        warning('Discord RPC: Failed to launch the Python helper.');
        return;
    end

    % The helper writes its PID file as soon as it starts, so its appearance
    % confirms that Python actually ran the script.
    if ~waitForHelper(pidFilePath, 8)
        warning(['Discord RPC: The background helper did not start. ' ...
                 'Check that pypresence is installed for %s by running discordrpc.setup().'], ...
                 pythonExecutable);
        return;
    end

    % Create a new timer
    t = timer(...
        'Name', timerName, ...
        'Period', 2, ...  % Check every 2 seconds
        'ExecutionMode', 'fixedRate', ...
        'StartDelay', 2); % Wait 2 seconds before the first execution
    t.TimerFcn = {@discordrpc.update}; % This will now write to the comm file
    setappdata(0, 'discordRPCTimer', t); % Store the timer object

    % --- Start the Timer ---
    try
        start(t);
        fprintf('Discord Rich Presence integration started.\n');
    catch e
        warning('Failed to start the Discord Rich Presence timer.');
        disp(e.message);
        discordrpc.stop(); % Clean up if timer fails to start
    end
end

function launched = launchHelper(pythonExecutable, pythonScriptPath, extraArgs)
    % Spawn the helper detached from MATLAB.
    %
    % Java's ProcessBuilder takes an argument vector, so paths containing
    % spaces need no shell quoting and the same code works on every platform.
    % The previous shell command used nohup and /dev/null, which do not exist
    % on Windows: cmd.exe rejected the redirection with "The system cannot find
    % the path specified" and the helper never ran.

    % On Windows python.exe is a console application, so launching it pops up a
    % console window. pythonw.exe is the same interpreter without one.
    if ispc
        [pyDir, pyName, pyExt] = fileparts(pythonExecutable);
        if strcmpi(pyName, 'python')
            windowless = fullfile(pyDir, ['pythonw' pyExt]);
            if isfile(windowless)
                pythonExecutable = windowless;
            end
        end
    end

    if usejava('jvm')
        try
            argList = [{pythonExecutable, pythonScriptPath}, extraArgs];
            jArgs = javaArray('java.lang.String', numel(argList));
            for k = 1:numel(argList)
                jArgs(k) = java.lang.String(argList{k});
            end
            builder = java.lang.ProcessBuilder(jArgs);
            try
                if ispc
                    nullDevice = 'NUL';
                else
                    nullDevice = '/dev/null';
                end
                builder.redirectErrorStream(true);
                builder.redirectOutput(java.io.File(nullDevice));
            catch
                % Without redirection the helper still runs; it writes nothing
                % to its output streams.
            end
            builder.start();
            launched = true;
            return;
        catch
            % Fall through to the shell below.
        end
    end

    % Fallback for MATLAB started with -nojvm.
    quotedArgs = sprintf(' "%s"', extraArgs{:});
    if ispc
        % The empty "" is the window title, which start requires whenever the
        % executable path itself is quoted.
        command = sprintf('start "" /B "%s" "%s"%s', ...
            pythonExecutable, pythonScriptPath, quotedArgs);
    else
        command = sprintf('nohup "%s" "%s"%s > /dev/null 2>&1 &', ...
            pythonExecutable, pythonScriptPath, quotedArgs);
    end

    [status, ~] = system(command);
    launched = (status == 0);
end

function started = waitForHelper(pidFilePath, timeoutSeconds)
    % Poll for the helper's PID file, returning as soon as it appears.
    started = false;
    deadline = tic;
    while toc(deadline) < timeoutSeconds
        if isfile(pidFilePath)
            started = true;
            return;
        end
        pause(0.25);
    end
end
