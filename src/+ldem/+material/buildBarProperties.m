function [barProps, history] = buildBarProperties(mesh, params, options)
%BUILDBARPROPERTIES  Material properties and initial damage state of every bar.
%   Sandwich layers along y: bottom GFRP/epoxy (1 mm), PU foam core (6 mm),
%   and top GFRP/epoxy (1 mm), with directional stiffness weighting on faces.

arguments
    mesh (1,1) struct
    params (1,1) ldem.Parameters
    options.RandomField (:,1) double = []
end

nBars = numel(mesh.barLength);
[~, alpha] = ldem.material.latticeCoefficients(params.poissonRatio);

% --- 1. Camadas ao longo de y (1 mm inferior / núcleo / 1 mm superior) ---
if isfield(mesh, 'barCentres') && size(mesh.barCentres, 2) >= 2
    yBar = mesh.barCentres(:, 2);
else
    yBar = zeros(nBars, 1);
end
yMin = min(yBar);
yMax = max(yBar);

if isprop(params, 'faceThickness') && ~isempty(params.faceThickness) && params.faceThickness > 0
    tFace = params.faceThickness;
else
    tFace = 1e-3; % 1 mm padrão
end

isBottom = yBar <= (yMin + tFace);
isTop    = yBar >= (yMax - tFace);
isCore   = ~(isBottom | isTop);
isFace   = isBottom | isTop;

% --- 2. Módulos elásticos ---
if isprop(params, 'faceYoungModulus') && ~isempty(params.faceYoungModulus)
    E_faceBase = params.faceYoungModulus;
elseif params.youngModulus >= 1e9
    E_faceBase = params.youngModulus;
else
    E_faceBase = 32e9; % 32 GPa (GFRP/Epóxi)
end

if isprop(params, 'coreYoungModulus') && ~isempty(params.coreYoungModulus)
    E_core = params.coreYoungModulus;
else
    E_core = 50e6; % 50 MPa (Espuma PU)
end

% Peso direcional para ortotropia do compósito nas faces
dirWeight = ones(nBars, 1);
if isfield(mesh, 'bars') && isfield(mesh, 'nodes0') && size(mesh.bars, 2) >= 2
    p1 = mesh.nodes0(mesh.bars(:, 1), :);
    p2 = mesh.nodes0(mesh.bars(:, 2), :);
    v  = p2 - p1;
    len = max(vecnorm(v, 2, 2), eps);
    u = abs(v ./ len); % |dx/L|, |dy/L|, |dz/L|

    w = 0.85 * u(:, 1) + 0.75 * u(:, 2) + 1.00 * u(:, 3);
    if any(isFace)
        w = w / max(mean(w(isFace)), eps);
        dirWeight(isFace) = w(isFace);
    end
end

E_bar = E_faceBase * ones(nBars, 1);
E_bar(isFace) = E_faceBase .* dirWeight(isFace);
E_bar(isCore) = E_core;

% Energia de fratura por camada
Gf_face = params.fractureEnergy;
if isprop(params, 'coreFractureEnergy') && ~isempty(params.coreFractureEnergy)
    Gf_core = params.coreFractureEnergy;
else
    Gf_core = Gf_face;
end
Gf_bar = Gf_face * ones(nBars, 1);
Gf_bar(isCore) = Gf_core;

% --- 3. Rigidez axial escalada ---
stiffnessRef = ldem.material.computeBarStiffness(mesh, params);
stiffness    = stiffnessRef .* (E_bar ./ params.youngModulus);

% --- 4. Deformação crítica e ruptura ---
baseCriticalStrain = sqrt(Gf_bar ./ (E_bar .* params.criticalDistance));
criticalLength     = params.criticalDistance * 2.0 * params.failureAreaFactor / alpha;
ruptureRatio       = criticalLength ./ mesh.barLength;

if any(ruptureRatio < 1.01)
    error('ldem:material:criticalLengthTooShort', ...
        ['The critical length (%g m) is too short compared with the bar length ' ...
         '(%g m): rupture ratio KR = %g < 1.01. Increase criticalDistance or ' ...
         'reduce moduleLength.'], criticalLength, max(mesh.barLength), min(ruptureRatio));
end

% --- 5. Campo aleatório ---
if ~isempty(options.RandomField)
    field = options.RandomField;
    fieldInfo = struct('source', "given");
elseif strlength(params.randomFieldFile) > 0
    field = ldem.io.readRandomField(params.randomFieldFile, nBars);
    fieldInfo = struct('source', "file", 'file', params.randomFieldFile);
elseif params.randomFieldCv > 0
    [field, fieldInfo] = ldem.material.generateRandomField(mesh.barCentres, ...
        params.randomFieldCv, ...
        params.randomFieldCorrelationLength * params.moduleLength, ...
        params.randomFieldSeed);
else
    field = ones(nBars, 1);
    fieldInfo = struct('source', "none");
end
if numel(field) ~= nBars
    error('ldem:material:randomFieldSize', ...
        'The random field has %d values but the mesh has %d bars.', numel(field), nBars);
end
fieldInfo.fieldMean = mean(field);
fieldInfo.fieldCv   = std(field) / mean(field);
criticalStrain = field .* baseCriticalStrain;

% --- 6. Saídas ---
barProps = struct();
barProps.stiffness          = stiffness;
barProps.criticalStrain     = criticalStrain;
barProps.ruptureRatio       = ruptureRatio;
barProps.ruptureStrain      = ruptureRatio .* criticalStrain;
barProps.criticalStrainMean = mean(criticalStrain);
barProps.criticalStrainCv   = std(criticalStrain) / mean(criticalStrain);
barProps.randomField        = field;
barProps.randomFieldInfo    = fieldInfo;
barProps.layerMask          = struct('bottom', isBottom, 'core', isCore, 'top', isTop);
barProps.youngModulusBar    = E_bar;

history = struct();
history.tensionStiffness = stiffness;
history.maxStrain        = criticalStrain;
history.isUndamaged      = true(nBars, 1);
history.isUnbroken       = true(nBars, 1);
end