classdef SandwichTorsion < ldem.scenarios.Scenario
    %SANDWICHTORSION  Sandwich beam clamped at zMin with rigid-section torsion at zMax.
    %   Length along z, height along y. Clamped face has x, y, z fixed;
    %   loaded face rotates rigidly in (x, y) around z up to maxTwistDeg,
    %   with z either held fixed (allowAxialZ = false) or coupled as a rigid
    %   plane in z (allowAxialZ = true).

    properties (Constant)
        testId = 105
    end

    properties
        twistRate (1,1) double {mustBeFinite} = 1e-2
        maxTwistDeg (1,1) double {mustBeFinite, mustBeNonnegative} = 20
        twistCenter (1,2) double = [NaN, NaN]
        allowAxialZ (1,1) logical = false
    end

    methods
        function obj = SandwichTorsion(props)
            arguments
                props.?ldem.scenarios.SandwichTorsion
            end
            names = fieldnames(props);
            for k = 1:numel(names)
                obj.(names{k}) = props.(names{k});
            end
        end

        function fixed = fixedDofs(obj, nodes0, params)
            arguments
                obj (1,1) ldem.scenarios.SandwichTorsion
                nodes0 (:,3) double
                params (1,1) ldem.Parameters
            end
            [clamped, rigidEnd] = obj.selectFaces(nodes0, params);
            fixed = false(size(nodes0));
            fixed(clamped, 1:3)  = true;
            fixed(rigidEnd, 1:2) = true;
            fixed(rigidEnd, 3)   = ~obj.allowAxialZ;
        end

        function loaded = loadedNodes(obj, nodes0, params)
            arguments
                obj (1,1) ldem.scenarios.SandwichTorsion %#ok<INUSA>
                nodes0 (:,3) double
                params (1,1) ldem.Parameters
            end
            [~, loaded] = obj.selectFaces(nodes0, params);
        end

        function state = applyLoads(obj, state, mesh, params)
            arguments
                obj (1,1) ldem.scenarios.SandwichTorsion
                state (1,1) struct
                mesh (1,1) struct
                params (1,1) ldem.Parameters
            end
            loaded = obj.loadedNodes(mesh.nodes0, params);
            xy0 = mesh.nodes0(loaded, 1:2);

            if isempty(obj.twistCenter) || any(isnan(obj.twistCenter), 'all')
                center = mean(xy0, 1);
            else
                center = obj.twistCenter;
            end

            dx = xy0(:, 1) - center(1);
            dy = xy0(:, 2) - center(2);

            thetaMax = deg2rad(obj.maxTwistDeg);
            theta = min(obj.twistRate * max(state.time, 0), thetaMax);

            xRot = center(1) + dx * cos(theta) - dy * sin(theta);
            yRot = center(2) + dx * sin(theta) + dy * cos(theta);

            state.displacement(loaded, 1) = xRot;
            state.displacement(loaded, 2) = yRot;

            if ~obj.allowAxialZ
                state.displacement(loaded, 3) = mesh.nodes0(loaded, 3);
            else
                uzCommon = mean(state.displacement(loaded, 3) - mesh.nodes0(loaded, 3));
                state.displacement(loaded, 3) = mesh.nodes0(loaded, 3) + uzCommon;
            end
        end
    end

    methods (Access = private)
        function [clamped, rigidEnd] = selectFaces(~, nodes0, params)
            z = nodes0(:, 3);
            zMin = min(z);
            zMax = max(z);

            if isprop(params, 'moduleLength') && ~isempty(params.moduleLength) && params.moduleLength > 0
                tol = 0.05 * params.moduleLength;
            else
                tol = 1e-6 * max(1, zMax - zMin);
            end

            clamped  = abs(z - zMin) <= tol;
            rigidEnd = abs(z - zMax) <= tol;

            if ~any(clamped) || ~any(rigidEnd)
                error('ldem:scenarios:noNodesSelected', ...
                    'Could not select end faces along z for %d modules.', params.nModules(3));
            end
        end
    end
end