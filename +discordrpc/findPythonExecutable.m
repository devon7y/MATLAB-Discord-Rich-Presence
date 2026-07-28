% This function attempts to locate the Python executable on the system.
% It checks for the Python environment configured in MATLAB and then searches
% common system paths for 'python3' or 'python'.
% Author: Devon Yanitski and Gemini CLI 0.1.13

function [executable, isFound] = findPythonExecutable()
    % findPythonExecutable - Locates the Python executable using multiple methods.
    try
        env = pyenv;
        if ~isempty(env.Executable) && isfile(env.Executable) && isUsable(env.Executable)
            executable = char(env.Executable);
            isFound = true;
            return;
        end
    catch
    end

    if ispc
        commands = {'python.exe', 'python3.exe'};
        search_cmd = 'where';
    else
        commands = {'python3', 'python'};
        search_cmd = 'which';
    end

    for i = 1:length(commands)
        [status, result] = system([search_cmd ' ' commands{i}]);
        if status ~= 0
            continue;
        end

        % "where" can report several matches, one per line, using CRLF endings.
        candidates = regexp(result, '\r?\n', 'split');
        for j = 1:numel(candidates)
            candidate = strtrim(candidates{j});
            if isempty(candidate) || ~isfile(candidate)
                continue;
            end
            if isUsable(candidate)
                executable = candidate;
                isFound = true;
                return;
            end
        end
    end

    executable = '';
    isFound = false;
end

function usable = isUsable(candidate)
    % Reject the Microsoft Store's python.exe app execution alias. It is a
    % zero-byte reparse point that opens the Store instead of running Python,
    % and it is first on PATH on many stock Windows installs.
    usable = true;
    if ~ispc
        return;
    end

    info = dir(candidate);
    if ~isempty(info) && info(1).bytes == 0
        usable = false;
    end
end
