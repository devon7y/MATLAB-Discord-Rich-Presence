% This function is called periodically by a MATLAB timer to update the Discord Rich Presence.
% It checks the currently active file in the MATLAB editor and writes its path
% to a communication file, which is then read by a Python script.
% Author: Devon Yanitski and Gemini CLI 0.1.13

function update(~, ~)
    % UPDATE - Checks the active editor file and updates Discord Rich Presence.
    %
    % This function is called periodically by the timer started with `discordrpc.start()`.
    % It gets the current file from the MATLAB editor and writes it to a communication file.
    % A background Python script reads this communication file to update Discord Rich Presence.
    %
    % This function is not intended to be called directly by the user.

    persistent lastFile;
    persistent lastCommFile;

    % --- Initialization ---
    if isempty(lastFile)
        lastFile = '';
    end

    % Get communication file path
    if ~isappdata(0, 'discordRPCCommFile')
        warning('Discord RPC: Communication file not found. Stopping integration.');
        discordrpc.stop();
        return;
    end
    commFilePath = getappdata(0, 'discordRPCCommFile');
    if isempty(commFilePath) || ~isfile(commFilePath)
        warning('Discord RPC: Communication file not found. Stopping integration.');
        discordrpc.stop();
        return;
    end

    % A restart creates a new communication file, so the cached value from the
    % previous run must not suppress the first write to it.
    if ~strcmp(commFilePath, lastCommFile)
        lastCommFile = commFilePath;
        lastFile = '';
    end

    % --- Get Active Editor File ---
    currentFile = '';
    try
        activeEditor = matlab.desktop.editor.getActive;
        if ~isempty(activeEditor)
            currentFile = activeEditor.Filename;
        end
    catch
        % Handle cases where the editor is not available (e.g., -nodisplay mode)
        currentFile = '';
    end

    % --- Check for File Change and Update Communication File ---
    if ~strcmp(currentFile, lastFile)

        % Write current file to communication file
        try
            fid = fopen(commFilePath, 'w');
            if fid < 0
                error('Could not open %s for writing.', commFilePath);
            end
            fprintf(fid, '%s', currentFile);
            fclose(fid);
            lastFile = currentFile;
        catch e
            warning('Discord RPC: Could not write to communication file: %s', e.message);
        end
    end
end
