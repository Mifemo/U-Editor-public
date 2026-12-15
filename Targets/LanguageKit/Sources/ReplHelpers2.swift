import Foundation

/// Helper scripts for Julia and Octave REPLs. Same files as the Python and R helpers: `env.json` and `data/*.json`
/// in `$UE_REPL_DIR` (Julia and Octave have no plot capture yet).
extension ReplBridgeLayout {
    /// Command-line arguments that make the REPL of `languageId` load its helper (Julia `-L`, Octave `--persist`),
    /// empty for languages that load it through an environment variable.
    public static func startupArguments(languageId: String, scriptPath: String) -> [String] {
        switch languageId {
        case "julia": return ["--banner=no", "-L", scriptPath]
        case "octave": return ["--persist", scriptPath]
        case "matlab":
            // MATLAB stays interactive after `-r` with `-nodesktop`; the helper is a function file on the path.
            let directory = (scriptPath as NSString).deletingLastPathComponent.replacingOccurrences(of: "'", with: "''")
            return ["-r", "addpath('\(directory)'); ue_repl('start')"]
        default: return []
        }
    }

    static let juliaHelper = #"""
    # U-Editor REPL helper: writes the workspace to $UE_REPL_DIR after every input.
    let dir = get(ENV, "UE_REPL_DIR", "")
        if !isempty(dir)
            esc(s) = "\"" * replace(replace(replace(string(s), "\\" => "\\\\"), "\"" => "\\\""), r"[\x00-\x1f]" => " ") * "\""
            function write_atomic(path, text)
                tmp = path * ".tmp"
                write(tmp, text)
                mv(tmp, path; force = true)
            end
            function ue_snapshot()
                try
                    vars = String[]
                    tables = String[]
                    for name in sort!(names(Main; all = false, imported = false))
                        v = try getfield(Main, name) catch; continue end
                        (v isa Function || v isa Module || v isa Type) && continue
                        s = String(name)
                        startswith(s, "ue_") && continue
                        summary = first(replace(sprint(show, v; context = :limit => true), '\n' => ' '), 80)
                        isa_table = v isa AbstractMatrix && length(tables) < 8
                        if isa_table
                            rows = join((string("[", join((esc(v[i, j]) for j in 1:size(v, 2)), ","), "]") for i in 1:min(size(v, 1), 200)), ",")
                            cols = join((esc("x$j") for j in 1:size(v, 2)), ",")
                            write_atomic(joinpath(dir, "data", s * ".json"),
                                "{\"name\":$(esc(s)),\"columns\":[$cols],\"rows\":[$rows],\"totalRows\":$(size(v, 1))}")
                            push!(tables, s)
                            summary = "$(size(v, 1)) x $(size(v, 2)) $(eltype(v))"
                        elseif v isa AbstractArray || v isa AbstractDict
                            summary = "$(typeof(v)) of length $(length(v))"
                        end
                        push!(vars, "{\"name\":$(esc(s)),\"type\":$(esc(typeof(v))),\"summary\":$(esc(summary)),\"table\":$(isa_table)}")
                    end
                    for old in readdir(joinpath(dir, "data"))
                        endswith(old, ".json") && !(old[1:end-5] in tables) && rm(joinpath(dir, "data", old); force = true)
                    end
                    write_atomic(joinpath(dir, "env.json"), "{\"language\":\"julia\",\"variables\":[" * join(vars, ",") * "]}")
                catch
                end
            end
            Core.eval(Main, :(ue_snapshot = $ue_snapshot))
            ue_snapshot()
            function ue_hook()
                @async begin
                    for _ in 1:200
                        isdefined(Base, :active_repl_backend) && Base.active_repl_backend !== nothing && break
                        sleep(0.05)
                    end
                    try
                        push!(Base.active_repl_backend.ast_transforms, ex -> begin
                            @async (sleep(0.25); Main.ue_snapshot())
                            ex
                        end)
                    catch
                    end
                end
            end
            atreplinit(repl -> ue_hook())
        end
    end
    """#

    static let octaveHelper = #"""
    1;
    % U-Editor REPL helper: ue_sync() writes the workspace to $UE_REPL_DIR (also runs once at start).
    function ue_sync()
      d = getenv("UE_REPL_DIR");
      if isempty(d), return; end
      names = evalin("base", "who");
      vars = {};
      tables = {};
      for i = 1:numel(names)
        n = names{i};
        v = evalin("base", n);
        cls = class(v);
        summary = strtrim(strrep(disp(size(v)), "\n", " "));
        summary = [cls " " summary];
        is_table = isnumeric(v) && ismatrix(v) && ndims(v) == 2 && numel(v) > 1 && numel(tables) < 8;
        if is_table
          rows = {};
          for r = 1:min(rows_count(v), 200)
            cells = arrayfun(@(x) ["\"" num2str(x) "\""], v(r, :), "UniformOutput", false);
            rows{end+1} = ["[" strjoin(cells, ",") "]"];
          end
          cols = arrayfun(@(j) sprintf("\"x%d\"", j), 1:columns(v), "UniformOutput", false);
          fid = fopen(fullfile(d, "data", [n ".json.tmp"]), "w");
          fprintf(fid, "{\"name\":\"%s\",\"columns\":[%s],\"rows\":[%s],\"totalRows\":%d}", n, strjoin(cols, ","), strjoin(rows, ","), rows_count(v));
          fclose(fid);
          movefile(fullfile(d, "data", [n ".json.tmp"]), fullfile(d, "data", [n ".json"]), "f");
          tables{end+1} = n;
        end
        if is_table, flag = "true"; else flag = "false"; end
        vars{end+1} = sprintf("{\"name\":\"%s\",\"type\":\"%s\",\"summary\":\"%s\",\"table\":%s}", n, cls, strrep(summary, "\"", "'"), flag);
      end
      old = dir(fullfile(d, "data", "*.json"));
      for i = 1:numel(old)
        if !any(strcmp(old(i).name(1:end-5), tables)), delete(fullfile(d, "data", old(i).name)); end
      end
      fid = fopen(fullfile(d, "env.json.tmp"), "w");
      fprintf(fid, "{\"language\":\"octave\",\"variables\":[%s]}", strjoin(vars, ","));
      fclose(fid);
      movefile(fullfile(d, "env.json.tmp"), fullfile(d, "env.json"), "f");
    end
    function n = rows_count(v)
      n = rows(v);
    end
    ue_sync();
    """#

    /// MATLAB variant: a function file (`ue_repl.m`). MATLAB has no prompt hook, so `ue_repl('start')` syncs once and
    /// starts a 2 s timer that keeps `env.json` current; `ue_repl` alone syncs on demand.
    static let matlabHelper = #"""
    function ue_repl(mode)
    % U-Editor REPL helper: writes the base workspace to $UE_REPL_DIR (env.json, data/*.json).
    if nargin > 0 && strcmp(mode, 'start')
      ue_sync();
      old = timerfind('Tag', 'ue_repl');
      if ~isempty(old), stop(old); delete(old); end
      t = timer('Tag', 'ue_repl', 'ExecutionMode', 'fixedSpacing', 'Period', 2, 'TimerFcn', @(~,~) ue_sync());
      start(t);
    else
      ue_sync();
    end
    end

    function ue_sync()
    d = getenv('UE_REPL_DIR');
    if isempty(d), return; end
    try
      names = evalin('base', 'who');
      vars = {};
      tables = {};
      for i = 1:numel(names)
        n = names{i};
        v = evalin('base', n);
        cls = class(v);
        summary = [cls ' ' strjoin(arrayfun(@num2str, size(v), 'UniformOutput', false), 'x')];
        isTable = isnumeric(v) && ismatrix(v) && numel(v) > 1 && numel(tables) < 8;
        if isTable
          rows = {};
          for r = 1:min(size(v, 1), 200)
            cells = arrayfun(@(x) ['"' num2str(x) '"'], v(r, :), 'UniformOutput', false);
            rows{end+1} = ['[' strjoin(cells, ',') ']'];
          end
          cols = arrayfun(@(j) sprintf('"x%d"', j), 1:size(v, 2), 'UniformOutput', false);
          tmp = fullfile(d, 'data', [n '.json.tmp']);
          fid = fopen(tmp, 'w');
          fprintf(fid, '{"name":"%s","columns":[%s],"rows":[%s],"totalRows":%d}', n, strjoin(cols, ','), strjoin(rows, ','), size(v, 1));
          fclose(fid);
          movefile(tmp, fullfile(d, 'data', [n '.json']), 'f');
          tables{end+1} = n;
        end
        flag = 'false';
        if isTable, flag = 'true'; end
        vars{end+1} = sprintf('{"name":"%s","type":"%s","summary":"%s","table":%s}', n, cls, strrep(summary, '"', char(39)), flag);
      end
      old = dir(fullfile(d, 'data', '*.json'));
      for i = 1:numel(old)
        if ~any(strcmp(old(i).name(1:end-5), tables)), delete(fullfile(d, 'data', old(i).name)); end
      end
      tmp = fullfile(d, 'env.json.tmp');
      fid = fopen(tmp, 'w');
      fprintf(fid, '{"language":"matlab","variables":[%s]}', strjoin(vars, ','));
      fclose(fid);
      movefile(tmp, fullfile(d, 'env.json'), 'f');
    catch
    end
    end
    """#
}
