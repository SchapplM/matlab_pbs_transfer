% Submit the job to the job manager by submitting the batch file.
% 
% Input:
% ssh2_conn
%   Object for the SSH connection
% ps
%   personal settings
% startsettings_in [optional], struct. 
%   field/value pairs for dependencies of the job:
%     fields: .afterok, .afternotok, .... see `man qsub` on the cluster.
%     values: array with job IDs. May be empty (as a default structure)
%   Other fields (specific for this Matlab function):
%   .waittime_max: maximum waiting time in case of no success for job start
%   .retry_interval: interval for retry of job start in seconds

% Philipp Kortmann, 2018/04/17
% (C) Institut für Mechatronische Systeme, Leibniz Universität Hannover

function jobID = startJob(ssh2_conn, ps, bs, startsettings_in)
% Submission time per job id, for the age filter in dropForgottenJobs
persistent jobSubmitTime
if isempty(jobSubmitTime)
  jobSubmitTime = containers.Map('KeyType', 'double', ...
    'ValueType', 'double');
end
% Check validity of input (to protect against deprecated settings files)
if ~isfield(bs, 'scheduler')
  error('Field "scheduler" not defined for batch settings');
elseif ~strcmp(bs.scheduler, 'PBS') && ~strcmp(bs.scheduler, 'SLURM')
  error('Case %s not defined for batch setting "scheduler"', bs.scheduler);
end
if nargin < 3
  startsettings_in = struct();
end

%% Generate dependencies, split input settings struct
% See `man qsub` (PBS) or `man sbatch` (SLURM) on the cluster
dependstr = '';
startsettings_dep = struct(); % for dependencies of the job
startsettings_gen = struct('waittime_max', 3600*3, 'retry_interval', 60); % for general settings
for f = fields(startsettings_in)'
  if any(strcmp(f{1}, {'waittime_max', 'retry_interval'}))
    startsettings_gen.(f{1}) = startsettings_in.(f{1});
    continue;
  end
  startsettings_dep.(f{1}) = startsettings_in.(f{1});
end
% Example:
% -W depend=afterok:7546567 (PBS)
% --dependency=afternotok:207990 (SLURM)
if nargin >= 3 && ~isempty(fields((startsettings_in)))
  if strcmp(bs.scheduler, 'PBS')
    dependstr = '-W depend=';
  else % SLURM
    dependstr = '--dependency=';
  end
  dependstr_empty = dependstr;
  % Slurm forgets a job MinJobAge seconds after it ended (300 s on the
  % LUIS cluster) and then refuses any submission that depends on that
  % job id, with "Batch job submission failed: Job dependency problem".
  % A loop that starts many jobs therefore stops as soon as its first
  % prerequisite has aged out, which is a property of the scheduler and
  % not of the loop. Drop the ids it has forgotten, but only where the
  % condition they stand for is already decided.
  if strcmp(bs.scheduler, 'SLURM')
    [ssh2_conn, startsettings_in] = dropForgottenJobs( ...
      ssh2_conn, startsettings_in, jobSubmitTime);
  end
  for f = fields(startsettings_in)'
    if any(strcmp(f{1}, {'waittime_max', 'retry_interval'})), continue; end
    val = startsettings_in.(f{1}); % Values of fields like afterok, afternotok
    I_ok = ~isnan(val);
    if ~all(I_ok)
      warning('Values for field %s are non-integer. Ignore these', f{1});
    end
    val = val(I_ok);
    if isempty(val), continue; end % skip empty fields
    % Add comma for additional dependencies
    if dependstr(end)~='=', dependstr=[dependstr,',']; end %#ok<AGROW>
    % assemble arguments
    dependstr = [dependstr, f{1}]; %#ok<AGROW>
    % set values
    for i = 1:length(val)
      dependstr = [dependstr, sprintf(':%d', val(i))]; %#ok<AGROW>
    end
  end
  if strcmp(dependstr_empty, dependstr)
    dependstr = ''; % no dependencies. Remove argument
  end
end
%% start batch job
t0 = tic();
while true
  if strcmp(bs.scheduler, 'PBS')
    cmdline_qsub = 'qsub ';
  else % SLURM
    cmdline_qsub = 'sbatch ';
  end
  cmdline_qsub = [cmdline_qsub, dependstr, ' ', ps.extUploadFolder, ...
    '/upload', ps.dateString, '/', bs.batFileName]; %#ok<AGROW> 
  pause(0.050 + rand()*0.100);
  try
    [ssh2_conn, cmdResponse] = ssh2_command(ssh2_conn, cmdline_qsub);
    if ssh2_conn.command_status
      disp(ssh2_conn.command_result);
      error('Start command for job failed');
    end
  catch err
    warning('startJob:SSH_error', 'Error running the job via ssh: %s', err.message);
    cmdResponse = {''};
  end
  % read jobID from command response
  jobID = 0;
  for i = 1:length(cmdResponse)
    if strcmp(bs.scheduler, 'PBS')
      % Expected form of output: "8264679.batch.css.lan"
      tokens = regexp(cmdResponse{i,1}, '(\d+)\..*?', 'tokens');
    else % SLURM
      tokens = regexp(cmdResponse{i,1}, 'Submitted batch job (\d+)', 'tokens');
    end
    if ~isempty(tokens)
      jobID = str2double(tokens{1});
      break;
    end
  end
  if jobID == 0
    warning('Unexpected output. Job ID not found:');
    disp(cmdResponse);
    disp('ERROR: Job did not start well (no job ID)');
    disp(['Command to start the job (on the server): "', cmdline_qsub, '"']);
    if toc(t0) > startsettings_gen.waittime_max
      break;
    end
    fprintf('Retry job upload in %1.1fs for the next %1.1f min.\n', ...
      startsettings_gen.retry_interval, (startsettings_gen.waittime_max-toc(t0))/60);
    pause(startsettings_gen.retry_interval);
  else % Job has started successfully
    jobSubmitTime(jobID) = now;
    break
  end
end

% Remove job ids that Slurm no longer knows from the dependency fields.
% afternotok is left untouched on purpose: a job that exists only to
% clean up after a failure must not become unconditional just because
% the scheduler has forgotten what it was waiting for. On any doubt --
% a failed query, an unparsable answer, a prerequisite that did not
% succeed -- the settings are returned unchanged, so the behaviour is
% the one this function had before.
function [ssh2_conn, ss] = dropForgottenJobs(ssh2_conn, ss, submittime)
fn = setdiff(fields(ss)', ...
  {'waittime_max', 'retry_interval', 'afternotok'});
ids = [];
for f = fn
  v = ss.(f{1})(:)';
  ids = [ids, v(~isnan(v))]; %#ok<AGROW>
end
ids = unique(ids(ids>0));
if isempty(ids), return; end
% A job younger than MinJobAge cannot have been forgotten yet. Ask only
% about the older ones: that keeps the squeue load off the cluster, and
% in a chain the job just submitted is exactly the young one. 240 s
% leaves a minute of margin below the 300 s of MinJobAge. An id of
% unknown age is asked about, because it may come from another session.
I_old = true(size(ids));
for i = 1:length(ids)
  if isKey(submittime, ids(i))
    I_old(i) = (now - submittime(ids(i)))*86400 > 240;
  end
end
ids = ids(I_old);
if isempty(ids), return; end
idlist = regexprep(num2str(ids), '\s+', ',');
% One query for the ids the scheduler still has in its queue
try
  [ssh2_conn, resp] = ssh2_command(ssh2_conn, sprintf( ...
    'squeue -h -o %%i -j %s 2>/dev/null; echo SQEND', idlist));
catch
  return % leave the dependencies alone if the query itself fails
end
resp = resp(:)';
if ~any(strcmp(resp, 'SQEND')), return; end % answer incomplete
known = [];
for i = 1:length(resp)
  t = regexp(resp{i}, '^\s*(\d+)\s*$', 'tokens', 'once');
  if ~isempty(t), known = [known, str2double(t{1})]; end %#ok<AGROW>
end
gone = setdiff(ids, known);
if isempty(gone), return; end
% For the forgotten ones the accounting database still has the state,
% which decides whether the dependency is satisfied or was never met
try
  [ssh2_conn, resp2] = ssh2_command(ssh2_conn, sprintf( ...
    'sacct -n -X -P -j %s -o JobID,State; echo SAEND', ...
    regexprep(num2str(gone), '\s+', ',')));
catch
  return
end
resp2 = resp2(:)';
if ~any(strcmp(resp2, 'SAEND')), return; end
state = containers.Map('KeyType', 'double', 'ValueType', 'char');
for i = 1:length(resp2)
  t = regexp(resp2{i}, '^(\d+)\|(\S+)', 'tokens', 'once');
  if ~isempty(t), state(str2double(t{1})) = t{2}; end
end
for f = fn
  v = ss.(f{1})(:)';
  keep = true(size(v));
  for i = 1:length(v)
    if ~any(v(i) == gone), continue; end
    if ~isKey(state, v(i))
      return % no state for a forgotten job: do not guess, change nothing
    end
    st = state(v(i));
    switch f{1}
      case 'afterany' % any end state satisfies this
        keep(i) = false;
      case 'afterok'
        if strcmp(st, 'COMPLETED')
          keep(i) = false; % condition met, the id is only in the way
        else
          return % prerequisite failed: keep it, Slurm refuses
        end
      otherwise
        return % unknown dependency type: do not touch it
    end
  end
  if ~all(keep)
    fprintf(['Dependency %s: %d of %d job ids are older than the ', ...
      'scheduler remembers and are already satisfied. Dropped.\n'], ...
      f{1}, sum(~keep), length(v));
    ss.(f{1}) = unique(v(keep));
  else
    ss.(f{1}) = unique(v); % deduplicate in any case
  end
end
