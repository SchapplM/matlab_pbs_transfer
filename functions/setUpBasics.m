% This function downloads and unzips external ssh2 functions

% Moritz Schappler, moritz.schappler@imes.uni-hannover.de, 2020-09
% (C) Institut für Mechatronische Systeme, Leibniz Universität Hannover

function setUpBasics()

tbpath = fileparts(which('cluster_transfer_toolbox_path_init.m'));
% Test for the directory, not for README.md: the repository ships
% README.MD, so on a case-sensitive file system the check failed
% and the library was downloaded again on every call.
if exist(fullfile(tbpath,'functions','matlab-ssh'), 'dir')
  return % files already existing
end
fprintf('ssh2 library does not exist locally. Download from github.\n');
websave(fullfile(tempdir(), 'matlab-ssh.zip'), ...
  'https://github.com/SchapplM/matlab-ssh-via-system/archive/master.zip');
tmpdir_zip = tempname();
unzip(fullfile(tempdir(), 'matlab-ssh.zip'), tmpdir_zip);
movefile(fullfile(tmpdir_zip, 'matlab-ssh-via-system-master'), ...
  fullfile(tbpath,'functions', 'matlab-ssh'));
ssh2path = fullfile(tbpath,'functions','matlab-ssh');
addpath(ssh2path);

