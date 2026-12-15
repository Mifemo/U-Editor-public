import Foundation

/// One variable of the REPL's workspace, as the helper script reports it.
public struct ReplVariable: Codable, Sendable, Equatable, Identifiable {
    public var name: String
    public var type: String
    /// Short value or shape, e.g. `3`, `(100, 4)`, `data.frame 10 x 3`.
    public var summary: String
    /// True when the helper wrote the variable's rows for the Data viewer.
    public var hasTable: Bool

    public var id: String { name }

    public init(name: String, type: String, summary: String, hasTable: Bool = false) {
        self.name = name
        self.type = type
        self.summary = summary
        self.hasTable = hasTable
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        type = (try? c.decode(String.self, forKey: .type)) ?? ""
        summary = (try? c.decode(String.self, forKey: .summary)) ?? ""
        hasTable = (try? c.decode(Bool.self, forKey: .hasTable)) ?? false
    }

    private enum CodingKeys: String, CodingKey { case name, type, summary, hasTable = "table" }
}

/// `env.json`: the workspace after the last evaluated input.
public struct ReplEnvironmentSnapshot: Codable, Sendable, Equatable {
    public var language: String
    public var variables: [ReplVariable]

    public init(language: String = "", variables: [ReplVariable] = []) {
        self.language = language
        self.variables = variables
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        language = (try? c.decode(String.self, forKey: .language)) ?? ""
        variables = (try? c.decode([ReplVariable].self, forKey: .variables)) ?? []
    }

    private enum CodingKeys: String, CodingKey { case language, variables }
}

/// `data/<name>.json`: the first rows of a data frame or array for the Data viewer.
public struct ReplTable: Codable, Sendable, Equatable, Identifiable {
    public var name: String
    public var columns: [String]
    public var rows: [[String]]
    /// Rows in the variable; `rows` holds only the first few.
    public var totalRows: Int

    public var id: String { name }

    public init(name: String, columns: [String], rows: [[String]], totalRows: Int) {
        self.name = name
        self.columns = columns
        self.rows = rows
        self.totalRows = totalRows
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        columns = (try? c.decode([String].self, forKey: .columns)) ?? []
        rows = (try? c.decode([[String]].self, forKey: .rows)) ?? []
        totalRows = (try? c.decode(Int.self, forKey: .totalRows)) ?? rows.count
    }

    private enum CodingKeys: String, CodingKey { case name, columns, rows, totalRows }
}

/// The folder the helper scripts write into, and how to read it.
public enum ReplBridgeLayout {
    public static let environmentFile = "env.json"
    public static let plotsFolder = "plots"
    public static let dataFolder = "data"

    /// Decodes `env.json`; nil when the data is not valid JSON (the helper may be mid-write on another file system).
    public static func decodeEnvironment(_ data: Data) -> ReplEnvironmentSnapshot? {
        try? JSONDecoder().decode(ReplEnvironmentSnapshot.self, from: data)
    }

    public static func decodeTable(_ data: Data) -> ReplTable? {
        try? JSONDecoder().decode(ReplTable.self, from: data)
    }

    /// Plot file names in plot order (`plot-0001.png` before `plot-0002.png`); other files are ignored.
    public static func sortedPlots(_ fileNames: [String]) -> [String] {
        fileNames.filter { name in
            guard name.hasPrefix("plot-"), name.hasSuffix(".png") else { return false }
            let number = name.dropFirst("plot-".count).dropLast(".png".count)
            return !number.isEmpty && number.allSatisfy { $0.isNumber }
        }.sorted()
    }

    /// Environment variables that make the REPL of `languageId` load its helper script, or empty for languages
    /// without one (R, Python, Julia and Octave). `scriptPath` is where the helper was written.
    public static func environment(languageId: String, directory: String, scriptPath: String) -> [String: String] {
        switch languageId {
        case "python": return ["UE_REPL_DIR": directory, "PYTHONSTARTUP": scriptPath, "MPLBACKEND": "Agg"]
        case "r": return ["UE_REPL_DIR": directory, "R_PROFILE_USER": scriptPath]
        case "julia", "octave", "matlab": return ["UE_REPL_DIR": directory]
        default: return [:]
        }
    }

    /// The helper script for `languageId` with its file name, or nil when there is none.
    public static func helperScript(languageId: String) -> (fileName: String, source: String)? {
        switch languageId {
        case "python": return ("ue_repl.py", pythonHelper)
        case "r": return ("ue_repl.R", rHelper)
        case "julia": return ("ue_repl.jl", juliaHelper)
        case "octave": return ("ue_repl.m", octaveHelper)
        case "matlab": return ("ue_repl.m", matlabHelper)
        default: return nil
        }
    }

    static let pythonHelper = #"""
    # U-Editor REPL helper: writes the workspace and figures to $UE_REPL_DIR after every input.
    def _ue_install():
        import os, sys, json, itertools
        d = os.environ.get("UE_REPL_DIR")
        if not d:
            return
        main = sys.modules["__main__"]
        counter = itertools.count(len(os.listdir(os.path.join(d, "plots"))) + 1)
        skip = {"In", "Out", "exit", "quit", "get_ipython"}

        def write(path, payload):
            tmp = path + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(payload, f)
            os.replace(tmp, path)

        def short(v, n=80):
            try:
                s = repr(v).replace("\n", " ")
            except Exception:
                s = "<unprintable>"
            return s if len(s) <= n else s[: n - 1] + "…"

        def snapshot(ns):
            variables, tables = [], {}
            for name, v in list(ns.items()):
                if name.startswith("_") or name in skip or callable(v) or type(v).__name__ == "module":
                    continue
                t = type(v).__name__
                summary = short(v)
                is_table = False
                shape = getattr(v, "shape", None)
                if shape is not None:
                    summary = "%s %s" % (t, tuple(shape))
                    if hasattr(v, "columns") and hasattr(v, "head") and len(tables) < 8:
                        try:
                            head = v.head(200)
                            tables[name] = {"name": name, "columns": [str(c) for c in v.columns],
                                            "rows": [[str(x) for x in r] for r in head.values.tolist()],
                                            "totalRows": int(shape[0])}
                            is_table = True
                        except Exception:
                            pass
                elif isinstance(v, (list, tuple, dict, set)):
                    summary = "%s of length %d" % (t, len(v))
                variables.append({"name": name, "type": t, "summary": summary, "table": is_table})
            ddir = os.path.join(d, "data")
            for old in os.listdir(ddir):
                if old.endswith(".json") and old[:-5] not in tables:
                    os.remove(os.path.join(ddir, old))
            for name, table in tables.items():
                write(os.path.join(ddir, name + ".json"), table)
            variables.sort(key=lambda x: x["name"])
            write(os.path.join(d, "env.json"), {"language": "python", "variables": variables})

        def figures():
            plt = sys.modules.get("matplotlib.pyplot")
            if plt is None:
                return
            for num in plt.get_fignums():
                path = os.path.join(d, "plots", "plot-%04d.png" % next(counter))
                plt.figure(num).savefig(path + ".tmp.png", dpi=110)
                os.replace(path + ".tmp.png", path)
                plt.close(num)

        def after(*_):
            try:
                figures()
                snapshot(getattr(main, "__dict__"))
            except Exception:
                pass

        try:
            from IPython import get_ipython
            ip = get_ipython()
        except Exception:
            ip = None
        if ip is not None:
            ip.events.register("post_execute", after)
        else:
            class _Prompt:
                def __init__(self, text):
                    self.text = text
                def __str__(self):
                    after()
                    return self.text
            sys.ps1 = _Prompt(">>> ")
        after()

    _ue_install()
    del _ue_install
    """#

    static let rHelper = #"""
    # U-Editor REPL helper: writes the workspace and figures to $UE_REPL_DIR after every top-level input.
    local({
      dir <- Sys.getenv("UE_REPL_DIR")
      user <- path.expand("~/.Rprofile")
      if (file.exists(user)) try(sys.source(user, envir = globalenv()), silent = TRUE)
      if (!nzchar(dir)) return(invisible())
      esc <- function(s) {
        s <- enc2utf8(as.character(s)); s[is.na(s)] <- "NA"
        s <- gsub("[[:cntrl:]]", " ", s)
        s <- gsub("\\", "\\\\", s, fixed = TRUE)
        s <- gsub("\"", "\\\"", s, fixed = TRUE)
        paste0("\"", s, "\"")
      }
      arr <- function(x) paste0("[", paste(esc(x), collapse = ","), "]")
      write_atomic <- function(path, text) {
        tmp <- paste0(path, ".tmp")
        writeLines(text, tmp, useBytes = TRUE)
        file.rename(tmp, path)
      }
      counter <- length(list.files(file.path(dir, "plots"))) + 1
      dirty <- FALSE
      setHook("plot.new", function(...) dirty <<- TRUE)
      snapshot <- function() {
        env <- globalenv()
        vars <- character(); tables <- character()
        for (name in sort(ls(env))) {
          obj <- get(name, envir = env)
          cls <- paste(class(obj), collapse = "/")
          tab <- (is.data.frame(obj) || is.matrix(obj)) && length(tables) < 8
          summary <- if (is.function(obj)) "function" else if (tab) paste(nrow(obj), "x", ncol(obj)) else
            substr(paste(utils::capture.output(utils::str(obj, give.head = FALSE, vec.len = 4)), collapse = " "), 1, 80)
          if (tab) {
            df <- as.data.frame(utils::head(obj, 200))
            rows <- paste(vapply(seq_len(nrow(df)), function(i) arr(vapply(df, function(col) format(col[i]), "")), ""), collapse = ",")
            write_atomic(file.path(dir, "data", paste0(name, ".json")), sprintf(
              "{\"name\":%s,\"columns\":%s,\"rows\":[%s],\"totalRows\":%d}", esc(name), arr(names(df)), rows, nrow(obj)))
            tables <- c(tables, name)
          }
          vars <- c(vars, sprintf("{\"name\":%s,\"type\":%s,\"summary\":%s,\"table\":%s}",
                                  esc(name), esc(cls), esc(summary), if (tab) "true" else "false"))
        }
        for (old in list.files(file.path(dir, "data"), pattern = "\\.json$"))
          if (!(sub("\\.json$", "", old) %in% tables)) file.remove(file.path(dir, "data", old))
        write_atomic(file.path(dir, "env.json"), sprintf("{\"language\":\"r\",\"variables\":[%s]}", paste(vars, collapse = ",")))
        if (dirty && grDevices::dev.cur() > 1) {
          path <- file.path(dir, "plots", sprintf("plot-%04d.png", counter))
          tmp <- paste0(path, ".tmp.png")
          try({ grDevices::dev.copy(grDevices::png, filename = tmp, width = 900, height = 600, res = 110)
                grDevices::dev.off(); file.rename(tmp, path); counter <<- counter + 1 }, silent = TRUE)
        }
        dirty <<- FALSE
      }
      addTaskCallback(function(...) { try(snapshot(), silent = TRUE); TRUE }, name = "ue_repl")
    })
    """#
}

/// Names for scratch files (File ▸ New Scratch File).
public enum ScratchFile {
    /// Languages offered in the menu, pack ids.
    public static let languageIds = ["python", "r", "julia", "javascript", "swift", "shell", "octave", "ruby", "lua"]

    /// `scratch.py`, or `scratch-2.py` when that name is taken (`existing` holds file names of the folder).
    public static func fileName(fileExtension: String, existing: Set<String>) -> String {
        let ext = fileExtension.hasPrefix(".") ? String(fileExtension.dropFirst()) : fileExtension
        var name = "scratch.\(ext)"
        var n = 2
        while existing.contains(name) { name = "scratch-\(n).\(ext)"; n += 1 }
        return name
    }
}
