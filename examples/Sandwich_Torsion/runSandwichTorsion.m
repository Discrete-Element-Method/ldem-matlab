%% runSandwichTorsion.m
% Runner para SandwichTorsion (TEST 105)
% Giro gradual até 20 deg ao final da simulação, com camadas sanduíche
% (GFRP/Epóxi nas faces + Espuma PU no núcleo), esbeltez ajustável em z,
% taxa de torção desacelerável via nStepsDemo e opção allowAxialZ.

clear classes
rehash

here = fileparts(mfilename('fullpath'));
addpath(fullfile(fileparts(fileparts(here)), 'src'));

if ~exist('outputFolder', 'var')
    outputFolder = fullfile(here, 'output');
end

% --- 1. Geometria e velocidade da torção ---
nx = 4;
ny = 8;
nz = 80;             % aumente (ex.: 24) para maior esbeltez ao longo de z
nStepsDemo = 5000;   % aumente para deixar a torção mais lenta e gradual
allowAxialZ = true; % true = libera movimento em z da placa rígida; false = trava z

% --- 2. Camadas e propriedades dos materiais ---
tFace_mm   = 1.0;    % [mm] espessura de cada face (inferior e superior)
E_face_GPa = 30;     % [GPa] GFRP/Epóxi nas faces
E_core_MPa = 1e6;     % [MPa] Espuma PU no núcleo

% --- 3. Ler case.ldem e aplicar configurações ---
c = ldem.io.readCase(fullfile(here, 'case.ldem'));
params = c.params;
scenario = c.scenario;

params.nModules         = [nx, ny, nz];
params.youngModulus     = E_face_GPa * 1e9;
params.faceYoungModulus = E_face_GPa * 1e9;
params.coreYoungModulus = E_core_MPa * 1e6;
params.faceThickness    = tFace_mm * 1e-3;

params.totalTime = nStepsDemo * params.dt;
params.output.snapshotEvery     = max(1, round(nStepsDemo / 10));
params.output.controlNodesEvery = max(1, round(nStepsDemo / 100));
params.output.energyEvery       = max(1, round(nStepsDemo / 100));

params.validate();

if isa(scenario, "ldem.scenarios.SandwichTorsion")
    scenario.maxTwistDeg = 20;
    scenario.twistRate   = deg2rad(scenario.maxTwistDeg) / params.totalTime;
    scenario.twistCenter = [NaN, NaN];
    scenario.allowAxialZ = allowAxialZ;
end

fprintf(['Beam: %d nodes, nModules=[%d %d %d], %d steps (%.4e s), ' ...
         'E_face=%.2f GPa, E_core=%.2f MPa, tFace=%.2f mm, ' ...
         'twistRate=%.4e rad/s, allowAxialZ=%d.\n'], ...
    params.nNodes, nx, ny, nz, params.nSteps, params.totalTime, ...
    params.faceYoungModulus / 1e9, params.coreYoungModulus / 1e6, ...
    params.faceThickness * 1e3, scenario.twistRate, allowAxialZ);

% --- 4. Executar simulação ---
results = ldem.runSimulation(params, ...
    Scenario     = scenario, ...
    OutputFolder = outputFolder, ...
    Formats      = ["mat" "ansys" "vtk"], ...
    Verbose      = true);