import Foundation

/// Helpers for producing LaTeX that survives arbitrary Unicode input
/// (emoji, CJK, RTL, combining marks, symbols outside Latin-1).
///
/// pdfLaTeX only understands a small subset of Unicode, so generated
/// documents target LuaLaTeX/XeLaTeX (`lualatex file.tex`) and use
/// `fontspec` with explicit font fallbacks.
public enum LaTeXUnicode {

    /// Preamble for Unicode-capable engines. Under pdfLaTeX it falls back
    /// to `inputenc`, so plain-Latin documents keep compiling.
    public static let preamble = """
    \\usepackage{iftex}
    \\ifPDFTeX
      \\usepackage[utf8]{inputenc}
      \\usepackage[T1]{fontenc}
    \\else
      \\usepackage{fontspec}
      \\ifLuaTeX
        % Per-glyph fallbacks: text → symbols/CJK → color emoji.
        \\directlua{
          luaotfload.add_fallback("uefallback", {
            "Apple Color Emoji:mode=harf;",
            "Noto Color Emoji:mode=harf;",
            "Apple Symbols:mode=harf;",
            "Noto Sans Symbols 2:mode=harf;",
            "Hiragino Sans:mode=harf;",
            "Noto Sans CJK JP:mode=harf;",
          })
        }
        \\defaultfontfeatures{RawFeature={fallback=uefallback}}
      \\fi
    \\fi
    """

    /// Escape LaTeX special characters in prose. Non-ASCII characters are
    /// passed through untouched, since Unicode engines handle them natively.
    public static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "\\": out += "\\textbackslash{}"
            case "{": out += "\\{"
            case "}": out += "\\}"
            case "$": out += "\\$"
            case "&": out += "\\&"
            case "#": out += "\\#"
            case "%": out += "\\%"
            case "_": out += "\\_"
            case "^": out += "\\textasciicircum{}"
            case "~": out += "\\textasciitilde{}"
            default: out.append(ch)
            }
        }
        return out
    }

    /// Wrap verbatim content in a Unicode-safe, line-breaking environment
    /// (`listings` mangles multi-byte characters; `fvextra` does not).
    public static func verbatimBlock(_ content: String) -> String {
        "\\begin{Verbatim}[breaklines=true,breakanywhere=true]\n\(content)\n\\end{Verbatim}"
    }
}
